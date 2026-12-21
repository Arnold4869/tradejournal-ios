import SwiftUI

/// Tab container. The whole app is gated on the session state: a stored token
/// is validated at launch before any tab is shown.
struct RootView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var themeStore: ThemeStore
    /// 离线命中缓存是全局事实（服务器连不上），所以提示条挂在根上：
    /// 任何页面翻到缓存都会同时看到同一句话和同一个时间。
    @ObservedObject private var offline = OfflineStatus.shared

    var body: some View {
        VStack(spacing: 0) {
            OfflineBanner(status: offline)
            Group {
                switch session.state {
                case .checking:
                    LaunchView()
                case .signedOut:
                    LoginView()
                case .signedIn:
                    MainTabs()
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: offline.message)
        .background(themeStore.theme.ground.ignoresSafeArea())
    }
}

private struct LaunchView: View {
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 16) {
            Text("交易日志")
                .font(.system(size: 25, weight: .semibold))
                .foregroundColor(theme.ink)
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: theme.ink2))
            Text("正在校验登录状态…")
                .font(.system(size: 11))
                .foregroundColor(theme.ink3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.ground.ignoresSafeArea())
    }
}

/// Which tab is visible. Home-screen shortcuts use it to jump to the right
/// list instead of duplicating that list inside the home screen.
final class TabRouter: ObservableObject {
    enum Tab: Int {
        case home = 0
        case plans = 1
        case watches = 2
        // 1.20.0：持仓顶替统计，常驻主导航。iPhone 的 TabView 只放得下 5 个，
        // 6 个时第 5、6 个会被 iOS 折叠进「更多」——持仓排第 5 就得多点一层，
        // 这就是老板说的「持仓不应该隐藏起来，可以把统计收纳起来」。
        // 1.19.0 的原始出处：老板「除了首页、计划、关注、统计、设置之外，
        // 再单独做一个实仓的功能」——2026-12-21 老板纠正：名字叫「持仓」，
        // 此前那个称呼作废；代码标识符（`Account*`）沿用不变，只改展示文案。
        // rawValue 决定 TabView 里的顺序：持仓接统计的位子（3），设置保持最后。
        case account = 3
        // 统计不再是主导航的一项（5 个位子不够，老板要持仓常驻）。
        // 从「设置」页进入，见 SettingsView 的「统计」入口。
        case settings = 4
    }

    @Published var selected: Tab = .home
}

private struct MainTabs: View {
    @Environment(\.theme) private var theme
    @StateObject private var router = TabRouter()

    var body: some View {
        TabView(selection: Binding(
            get: { router.selected },
            set: { newValue in
                if newValue != router.selected { Haptics.select() }
                router.selected = newValue
            })) {
            HomeView()
                .tabItem {
                    Label("首页", systemImage: "house")
                }
                .tag(TabRouter.Tab.home)

            PlanListView()
                .tabItem {
                    Label("计划", systemImage: "list.bullet.rectangle")
                }
                .tag(TabRouter.Tab.plans)

            WatchListView()
                .tabItem {
                    Label("关注", systemImage: "eye")
                }
                .tag(TabRouter.Tab.watches)

            // 1.20.0：持仓常驻主导航（统计的位子），统计改从设置页进入。
            // `briefcase` = 公文包（账户），不要用 `chart.pie`（那是统计的语义）。
            AccountView()
                .tabItem {
                    Label("持仓", systemImage: "briefcase")
                }
                .tag(TabRouter.Tab.account)

            SettingsView()
                .tabItem {
                    Label("设置", systemImage: "gearshape")
                }
                .tag(TabRouter.Tab.settings)
        }
        .accentColor(theme.accent)
        .background(theme.ground.ignoresSafeArea())
        .environmentObject(router)
    }
}
