import SwiftUI

@main
struct TradeJournalApp: App {
    @StateObject private var session = SessionStore()
    @StateObject private var themeStore = ThemeStore()
    @StateObject private var updates = UpdateChecker()

    @State private var updatePrompt: UpdateInfo?
    @State private var didRunLaunchCheck = false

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
                    await runLaunchUpdateCheck()
                }
                .onChange(of: updates.status) { _ in
                    // Re-evaluated both when a check finishes and when the
                    // session becomes signed in, so a discovery made during the
                    // silent launch check is shown once the user is inside.
                    maybePresentUpdate()
                }
                .onChange(of: session.state) { _ in
                    maybePresentUpdate()
                }
                .sheet(item: $updatePrompt) { info in
                    UpdatePromptView(info: info) {
                        updatePrompt = nil
                        updates.markUpdateSeen()
                    }
                }
        }
    }

    /// Shows the update sheet only for an available release, only when signed
    /// in, and only once (dismissing marks it seen).
    private func maybePresentUpdate() {
        guard session.state == .signedIn, updatePrompt == nil else { return }
        if case .available(let info) = updates.status {
            updatePrompt = info
        }
    }

    private func runLaunchUpdateCheck() async {
        guard !didRunLaunchCheck else { return }
        didRunLaunchCheck = true
        // Silent: a failure must never bother the user at launch.
        await updates.checkSilently()
    }
}
