import SwiftUI

// MARK: - 新根视图
//
// H 是单页 + 层级导航，不是 5 Tab。登录页保持原样，登录逻辑沿用 SessionStore。
// 设置、档案柜从档案屏进入，不另起 Tab。

struct DossierRoot: View {
    @EnvironmentObject private var session: SessionStore

    var body: some View {
        Group {
            switch session.state {
            case .checking:
                ProgressView("连接档案…")
                    .foregroundColor(DossierTheme.ink2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(DossierTheme.paper)
            case .signedIn:
                NavigationStack {
                    DossierScreen(api: session.api)
                        .background(DossierTheme.paper)
                }
            case .signedOut:
                LoginView()
            }
        }
    }
}
