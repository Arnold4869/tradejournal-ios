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
        guard let scene = Self.activeScene() else { return }
        Self.notifyTopController(in: scene)
        // 跟随当前设备方向：用户本来就是横着拿的，就别硬转到另一边。
        let target: UIInterfaceOrientationMask
        switch UIDevice.current.orientation {
        case .landscapeLeft:
            target = .landscapeLeft
        case .landscapeRight:
            target = .landscapeRight
        default:
            target = .landscapeRight
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { _ in }
    }

    /// 退出全屏：收回竖屏并转回去。其它页面从这一刻起重新锁死。
    func exitLandscape() {
        mask = .portrait
        guard let scene = Self.activeScene() else { return }
        Self.notifyTopController(in: scene)
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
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
        window?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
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
