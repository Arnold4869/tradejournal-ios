import SwiftUI

// MARK: - 新根视图（Things 三级结构）
//
// 登录页保持原样，登录逻辑沿用 SessionStore；登录后进入 ThingsHome。
// 整个 App 固定纯白 + 蓝色 accent，不再跟随旧的纸本主题切换。

struct ThingsRoot: View {
    @EnvironmentObject private var session: SessionStore

    var body: some View {
        Group {
            switch session.state {
            case .checking:
                ProgressView("连接中…")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ThingsTheme.background.ignoresSafeArea())
            case .signedIn:
                ThingsHome(api: session.api)
            case .signedOut:
                LoginView()
            }
        }
        .tint(ThingsTheme.accent)
        .preferredColorScheme(.light)
    }
}
