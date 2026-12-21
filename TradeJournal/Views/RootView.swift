import SwiftUI

/// 2.0.0 信息架构：5 个主 Tab = 概览 / 计划 / 关注 / 持仓 / 统计。
/// 设置收进概览页右上角的齿轮——它是低频入口，不该占一个常驻 Tab；
/// 统计是交易复盘的主线，从旧版的「设置里再点一层」提回主 Tab。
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
        VStack(spacing: TJSpace.lg) {
            Text("交易日志")
                .font(TJType.title())
                .foregroundColor(theme.ink)
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: theme.ink2))
            Text("正在校验登录状态…")
                .font(TJType.caption())
                .foregroundColor(theme.ink3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.ground.ignoresSafeArea())
    }
}

/// Which tab is visible. Home shortcuts use it to jump to the right list.
final class TabRouter: ObservableObject {
    enum Tab: Int {
        case home = 0
        case plans = 1
        case watches = 2
        case account = 3
        case stats = 4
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
                    Label("概览", systemImage: "square.grid.2x2")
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

            AccountView()
                .tabItem {
                    Label("持仓", systemImage: "briefcase")
                }
                .tag(TabRouter.Tab.account)

            StatsView()
                .tabItem {
                    Label("统计", systemImage: "chart.bar.xaxis")
                }
                .tag(TabRouter.Tab.stats)
        }
        .accentColor(theme.accent)
        .background(theme.ground.ignoresSafeArea())
        .environmentObject(router)
    }
}
