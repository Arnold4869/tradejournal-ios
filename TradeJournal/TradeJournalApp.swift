import SwiftUI
import UIKit

/// 方向回调要由 AppDelegate 提供：SwiftUI 的 App 生命周期没有这个钩子，
/// 用 `@UIApplicationDelegateAdaptor` 挂一个最小实现，只回答「现在允许哪些方向」。
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        // 默认竖屏；只有全屏 K 线存活期间 OrientationLock 会临时放开横屏。
        return OrientationLock.shared.mask
    }
}

@main
struct TradeJournalApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @StateObject private var session = SessionStore()
    @StateObject private var themeStore = ThemeStore()
    @StateObject private var updates = UpdateChecker()

    var body: some Scene {
        WindowGroup {
            DossierRoot()
                .environmentObject(session)
                .environmentObject(themeStore)
                .environmentObject(updates)
                .environment(\.theme, themeStore.theme)
                .preferredColorScheme(themeStore.theme.isDark ? .dark : .light)
                .tint(themeStore.theme.accent)
                .task {
                    await session.bootstrap()
                    // Launch check is silent by design: it only lights the red
                    // dot in Settings. It must never present a sheet, because a
                    // sheet attached here fires before the user is signed in and
                    // used to trap the app in a crash loop on every cold start.
                    await runLaunchUpdateCheck()
                }
        }
    }

    private func runLaunchUpdateCheck() async {
        guard session.state == .signedIn else { return }
        // Silent: a failure must never bother the user at launch.
        await updates.checkSilently()
    }
}
