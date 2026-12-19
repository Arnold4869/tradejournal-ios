import SwiftUI

@main
struct TradeJournalApp: App {
    @StateObject private var session = SessionStore()
    @StateObject private var themeStore = ThemeStore()
    @StateObject private var updates = UpdateChecker()

    var body: some Scene {
        WindowGroup {
            RootView()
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
