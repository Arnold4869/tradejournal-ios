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
final class OrientationLock {
    static let shared = OrientationLock()

    /// AppDelegate 每次问方向都读这个值，必须与界面状态同步。
    private(set) var mask: UIInterfaceOrientationMask = .portrait

    private init() {}

    /// 进入全屏 K 线：允许横竖屏，并主动要求转横屏。
    ///
    /// 设备开着方向锁时 `requestGeometryUpdate` 会失败，这里刻意吞掉错误：
    /// 全屏仍然要能看，只是没转过去。宁可少一个特效，不能让界面卡死。
    func enterLandscape() {
        mask = .allButUpsideDown
        // 跟随当前设备方向：用户本来就是横着拿的，就别硬转到另一边。
        // 手动 toggle 才用固定方向——那时用户的意图是明确的。
        let target: UIInterfaceOrientationMask
        switch UIDevice.current.orientation {
        case .landscapeLeft:
            target = .landscapeLeft
        case .landscapeRight:
            target = .landscapeRight
        default:
            target = .landscapeRight
        }
        request(target)
    }

    /// 退出全屏：收回竖屏并转回去。其它页面从这一刻起重新锁死。
    func exitLandscape() {
        mask = .portrait
        request(.portrait)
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
    /// 两种情况第一次点击都发对了请求，「点两次才生效」修复。
    ///
    /// 返回值的语义要谨慎：这里返回的是**我们请求的方向**，不是系统
    /// 真的转过去的结果。设备开着方向锁时 `requestGeometryUpdate` 会失败，
    /// 系统仍停在原方向，而 `mask` 已经改了——所以按钮图标可能和实际
    /// 方向短暂不一致，直到用户下一次手动旋转。
    ///
    /// 这是刻意选的：回调是异步的，按钮点击必须立刻有反馈；让图标
    /// 转圈等系统回话，在方向锁场景下会一直转下去，正是任务书禁止的。
    /// 不崩、不卡、有反馈，优先于「图标与实际像素级一致」。
    @discardableResult
    func toggle() -> Bool {
        let goingPortrait = actualIsLandscape
        mask = goingPortrait ? .portrait : .allButUpsideDown
        let target: UIInterfaceOrientationMask = goingPortrait ? .portrait : .landscapeRight
        request(target)
        // 呈现/转场动画期间 `requestGeometryUpdate` 会被 iOS 静默丢弃
        // （`enterLandscape` 的 0.35s 延迟就是这个原因），`toggle()` 之前
        // 没有这层保护。0.35s 后补发一次同一方向；补发前复查实际朝向，
        // 已经到位就不补发（幂等——补发一次同一方向本身也无害）。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            // 已经到位就不补发：`actualIsLandscape` 等于目标才算转成功。
            if Self.shared.actualIsLandscape != !goingPortrait {
                Self.shared.request(target)
            }
        }
        return !goingPortrait
    }

    // 1.17.0：删掉了 `var isLandscape { mask != .portrait }`。
    // 它就是「点两次」的病根本身——把「允许哪些方向」当成「现在是哪个方向」。
    // 改完之后它一个调用点都没有了，留着只会让下一个人再踩一次。
    // 要读方向一律用 `actualIsLandscape`。

    /// 真正向系统发转屏请求。失败一律吞掉：方向锁是用户的显式选择，
    /// 转不过去时界面必须照常可用。
    private func request(_ orientation: UIInterfaceOrientationMask) {
        guard let scene = Self.activeScene() else { return }
        Self.notifyTopController(in: scene)
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: orientation)) { _ in }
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

        // 再一路走到最顶层：`fullScreenCover` 是模态呈现，UIKit 决定能不能
        // 转时问的是**最顶层的 presentedViewController**，只通知 root
        // 管不到上面盖着的那层——这正是「点全屏不转」的第二层根因。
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
