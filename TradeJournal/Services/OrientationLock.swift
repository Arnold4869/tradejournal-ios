import SwiftUI
import UIKit

/// 全局方向闸门。
///
/// `project.yml` 里放开横屏，只是告诉系统「这个 App 允许被问要不要横」；
/// 真正决定某个界面能不能转的是 AppDelegate 的
/// `supportedInterfaceOrientationsFor`，它读这里的 `mask`。
///
/// 所以规则很硬：默认永远是 `.portrait`，只有全屏 K 线在它存活的这段时间
/// 把闸门抬到横屏，退出时立刻收回。其它页面因此不会跟着转——
/// 它们连「允许横屏」这一步都走不到。
///
/// ## 3.5.0 为什么重写了 `request`
///
/// 老板实测「全屏 K 线还是竖屏」。1.x 的写法是**同步**三连：
///
/// ```
/// mask = .allButUpsideDown
/// root.setNeedsUpdateOfSupportedInterfaceOrientations()   // 只是「标记待更新」
/// scene.requestGeometryUpdate(.iOS(...))                  // 同一轮立刻发
/// ```
///
/// `setNeedsUpdateOfSupportedInterfaceOrientations()` 并不立即改
/// `supportedInterfaceOrientations`，它只是把控制器标脏，UIKit 在**下一轮
/// runloop** 才重新问。而 `requestGeometryUpdate` 是在**当前**这一轮按
/// 当前的 `supportedInterfaceOrientations` 判定能不能转的——此刻读到的还是
/// 旧的 `.portrait`，于是请求被判为「不支持」：`errorHandler` 被调用、
/// 错误被 `{ _ in }` 吞掉，界面纹丝不动，看起来就是「调了但没转」。
///
/// 现在改成：
///   1. 先改 `mask` 并通知根/顶层控制器重新询问（`notifyTopController`）；
///   2. **下一轮 runloop** 才发几何更新请求；
///   3. 请求发出后按 0.25s 复查「实际朝向」是否到位，没到位再补发，
///      最多 4 次；一旦用户退出全屏（generation 变了）立刻停手。
///
/// 第 3 步是必要的：全屏 cover 的呈现动画期间请求仍可能被丢弃，
/// 只发一次就是「有时候能转有时候不能」。
final class OrientationLock {
    static let shared = OrientationLock()

    /// AppDelegate 每次问方向都读这个值，必须与界面状态同步。
    private(set) var mask: UIInterfaceOrientationMask = .portrait

    /// 最近一次转屏失败的原因（nil = 没失败过）。
    /// 只在**没有**任何重试机会剩下时写入，供界面决定要不要提示。
    private(set) var lastError: String?

    /// 每次进入/退出全屏自增。迟到的重试闭包发现代数变了就直接放弃，
    /// 否则「进去马上退出」会把已经收回去的闸门又抬起来。
    private var generation = 0

    /// 重试上限与间隔。4 次 × 0.25s ≈ 1s，足够覆盖 cover 的呈现动画
    /// （约 0.35s），又不会在方向锁拦下时一直转下去。
    private static let retryLimit = 4
    private static let retryInterval: TimeInterval = 0.25

    private init() {}

    // MARK: 对外入口

    /// 进入全屏 K 线：允许横竖屏，并主动要求转横屏。
    func enterLandscape() {
        // `UIDevice.current.orientation` 只有在开始监听设备方向后才有意义；
        // 不开启时它恒为 `.unknown`，`currentLandscapeTarget` 就永远走默认分支。
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        apply(currentLandscapeTarget(), landscape: true)
    }

    /// 退出全屏：收回竖屏并转回去。其它页面从这一刻起重新锁死。
    func exitLandscape() {
        apply(.portrait, landscape: false)
    }

    /// 系统此刻真实的朝向。读 `windowScene.interfaceOrientation` 而不是
    /// `mask`——`mask` 是「允许哪些方向」的闸门，不是「现在是哪个方向」，
    /// 用它判断会得出反向结论（1.17.0 之前 `toggle()` 就踩过：竖屏全屏下
    /// `mask` 已经是 `.allButUpsideDown`，第一次点击被误判成「该切竖屏」）。
    var actualIsLandscape: Bool {
        if let scene = Self.activeScene() {
            switch scene.interfaceOrientation {
            case .landscapeLeft, .landscapeRight: return true
            case .portrait, .portraitUpsideDown: return false
            default: break
            }
        }
        // 退路：拿不到 scene 时按窗口尺寸比（比 mask 可靠）。
        // `default: break` 落在这里——scene 存在但朝向未知（转场动画中
        // 偶发 `.unknown`），用宽高比判断。
        if let scene = Self.activeScene() {
            return scene.screen.bounds.width > scene.screen.bounds.height
        }
        return false
    }

    /// 全屏里手动切横竖。返回切换后的「是否横屏」，供按钮图标立即更新。
    ///
    /// 1.17.0 起以 `actualIsLandscape`（实际朝向）决定目标，而不是
    /// `mask != .portrait`（允许方向）。两种状态：
    /// - 实际竖屏（mask 可能已经是 `.allButUpsideDown`）→ 放开 mask + 请求横屏；
    /// - 实际横屏（mask 可能是 `.portrait`，比如方向锁拦过一次）→ 收回 mask + 请求竖屏。
    ///
    /// 返回值的语义要谨慎：这里返回的是**我们请求的方向**，不是系统
    /// 真的转过去的结果。重试在后台继续，转不过去时 `lastError` 会有值。
    /// 这是刻意选的：回调是异步的，按钮点击必须立刻有反馈。
    @discardableResult
    func toggle() -> Bool {
        let goingPortrait = actualIsLandscape
        let target: UIInterfaceOrientationMask = goingPortrait ? .portrait : currentLandscapeTarget()
        apply(target, landscape: !goingPortrait)
        return !goingPortrait
    }

    // MARK: 转屏

    /// 改闸门 + 通知 + 下一轮再请求。
    private func apply(_ target: UIInterfaceOrientationMask, landscape: Bool) {
        mask = landscape ? .allButUpsideDown : .portrait
        lastError = nil
        generation += 1
        let gen = generation

        // 第一步：让 UIKit 重新询问 `supportedInterfaceOrientationsFor`。
        // 这一步只把控制器标脏，真正的重新询问发生在下一轮 runloop。
        Self.notifyAllControllers()

        // 第二步：**下一轮**才发几何更新。同一轮里发必然读到旧的支持列表
        // （见类型注释里的解释）。
        DispatchQueue.main.async {
            self.retry(target, landscape: landscape, attempt: 0, gen: gen)
        }
    }

    private func retry(_ target: UIInterfaceOrientationMask, landscape: Bool,
                       attempt: Int, gen: Int) {
        // 用户已经退出全屏 / 又切了方向：这一代的重试作废。
        guard gen == generation else { return }
        // 已经到位就不发：`actualIsLandscape` 等于目标才算转成功。
        if actualIsLandscape == landscape { return }

        request(target)

        guard attempt < Self.retryLimit else {
            // 所有重试都用完还没转过去。最常见的原因是系统方向锁被打开，
            // 或者当前控制器明确拒绝了该方向。把原因留给界面显示。
            if gen == generation && actualIsLandscape != landscape {
                lastError = "系统拒绝了方向切换，请检查控制中心的方向锁定"
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.retryInterval) {
            self.retry(target, landscape: landscape, attempt: attempt + 1, gen: gen)
        }
    }

    /// 横屏目标方向。跟随当前设备方向：用户本来就是横着拿的，就别硬转到
    /// 另一边；拿不到（竖着拿 / 平放 / 未开启监听）时默认向右横。
    private func currentLandscapeTarget() -> UIInterfaceOrientationMask {
        switch UIDevice.current.orientation {
        case .landscapeLeft: return .landscapeLeft
        case .landscapeRight: return .landscapeRight
        default: return .landscapeRight
        }
    }

    /// 真正向系统发转屏请求。失败不再静默：记下原因，重试层会再发一次。
    private func request(_ orientation: UIInterfaceOrientationMask) {
        guard let scene = Self.activeScene() else {
            lastError = "找不到当前窗口"
            return
        }
        // 发请求前再通知一次：第一次的「标脏」可能已经被 UIKit 消费掉了，
        // 而重试间隔里用户可能又开了个弹层（新的 presentedViewController）。
        Self.notifyTopController(in: scene)
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientation)) { error in
            // 这个回调在重试期间会被调用多次；只记最后一次的原因。
            OrientationLock.shared.lastError = error.localizedDescription
        }
    }

    // MARK: 控制器通知

    /// 对根控制器与最顶层控制器各通知一次。
    ///
    /// 为什么两层都要：`fullScreenCover` 是模态呈现，UIKit 决定能不能转时
    /// 问的是**最顶层的 presentedViewController**，只通知 root 管不到上面
    /// 盖着的那层——这正是「点全屏不转」的第二层根因。
    private static func notifyAllControllers() {
        guard let scene = activeScene() else { return }
        notifyTopController(in: scene)
    }

    /// 让 UIKit 重新问一遍 `supportedInterfaceOrientationsFor`。
    ///
    /// 不用 `keyWindow`：iOS 15+ 把它挪到了 UIWindowScene 上，而在多窗口
    /// 场景里「当前那个」未必是 key。这里直接按 isKeyWindow 找，找不到就
    /// 退到第一个有 rootViewController 的窗口——少一个 API 依赖，少一处
    /// 版本差异。
    private static func notifyTopController(in scene: UIWindowScene) {
        let windows = scene.windows
        let window = windows.first(where: { $0.isKeyWindow }) ?? windows.first
        guard let root = window?.rootViewController else { return }

        // 先对 root 调一次：覆盖「没有模态、就是根界面在转」这条路径。
        root.setNeedsUpdateOfSupportedInterfaceOrientations()

        // 再一路走到最顶层。
        var top = root
        while let presented = top.presentedViewController {
            top = presented
        }
        if top !== root {
            top.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }

    /// 前台正在用的那个 scene。多窗口场景下优先拿 active 的那个，
    /// 拿不到再退回第一个，避免在 iPad 分屏里完全不生效。
    private static func activeScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes where scene.activationState == .foregroundActive {
            return scene
        }
        return scenes.first
    }
}
