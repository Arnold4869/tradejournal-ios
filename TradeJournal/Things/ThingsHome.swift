import SwiftUI

// MARK: - 一级：分类列表

struct ThingsHome: View {
    @StateObject private var store: ThingsStore
    @State private var path = NavigationPath()
    @State private var search = ""
    @State private var showCreateMenu = false
    @State private var createMode: ThingsCreateSheet.Mode?
    /// 7.1：每组折叠时最多显示的条数。超过这个数才出现「展开其余 N 个」。
    private static let collapsedLimit = 5
    /// 7.1：已展开的分组 key。**不持久化**——每次进 App 都回到折叠态，
    /// 否则主页会越用越长，和「给每组一个上限」的初衷相反。
    @State private var expandedGroups: Set<String> = []
    /// 7.4：分组顺序与分组开关。两个都是本地偏好，不进服务端。
    /// 脏数据由 `ThingsHomeGroupConfig.normalizedOrder/normalizedHidden` 兜底，
    /// 主页和编辑 sheet 读的是同一份 key、同一个解析函数。
    @AppStorage(ThingsHomeGroupConfig.orderKey)
    private var groupOrderText: String = ThingsHomeGroupConfig.defaultOrderText
    @AppStorage(ThingsHomeGroupConfig.hiddenKey)
    private var groupHiddenText: String = ""
    /// 7.4：编辑主页 sheet。
    @State private var showHomeEdit = false

    init(api: APIClient) {
        _store = StateObject(wrappedValue: ThingsStore(api: api))
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottomTrailing) {
                ThingsTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 0) {
                        ThingsSearchField(text: $search)
                            .padding(.top, 8)
                            .padding(.bottom, 8)

                        if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            categories
                        } else {
                            searchResults
                        }
                    }
                    // 3.6.0：FAB 40pt + 底边 24pt = 64pt，行高 48→52 之后
                    // 原来 100pt 的留白不够，最后一行会被 FAB 压住。
                    // 52 + 64 = 116，取 120 留 4pt 余量。
                    .padding(.bottom, 120)
                }

                ThingsFAB {
                    showCreateMenu = true
                }
                .padding(.trailing, ThingsMetric.hPad)
                .padding(.bottom, 24)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ThingsRoute.self) { route in
                destination(route)
            }
        }
        .environmentObject(store)
        .tint(ThingsTheme.accent)
        .preferredColorScheme(.light)
        .task {
            await store.load()
        }
        .sheet(item: $createMode) { mode in
            ThingsCreateSheet(mode: mode, api: store.api) {
                Task { await store.load() }
            }
        }
        .sheet(isPresented: $showHomeEdit) {
            ThingsHomeEditSheet()
        }
        .confirmationDialog("新建", isPresented: $showCreateMenu, titleVisibility: .visible) {
            // 3.6.0：确认框里三项都要有反馈——新建两项是「打开面板」，
            // 用 tap；取消是关闭确认框，也是 tap 语义（不是提交、不是换选项）。
            Button("新建关注") {
                Haptics.tap()
                createMode = .watch
            }
            Button("新建计划") {
                Haptics.tap()
                createMode = .plan
            }
            Button("取消", role: .cancel) {
                Haptics.tap()
            }
        }
    }

    // MARK: 分类

    private var categories: some View {
        VStack(spacing: 0) {
            ForEach(ThingsCategory.allCases) { category in
                NavigationLink(value: ThingsRoute.category(category)) {
                    ThingsCategoryRow(icon: category.icon,
                                      title: category.title,
                                      count: store.count(for: category))
                }
                .buttonStyle(.plain)
                // 3.6.0：老板「点击最上面那些关注列、计划这些没有触感反馈」。
                // `NavigationLink` 没有 action 闭包，用 `.hapticTap()`
                // （`Haptics.swift` 里那个 simultaneousGesture 扩展）并挂。
                .hapticTap()
            }

            ThingsDivider()
                .padding(.vertical, 8)

            // 3.5.0：原来这里是「档案」直铺，老板看不懂那三个标的是干嘛的。
            // 改成按「已关注 / 已计划 / 已关闭计划」分组，每组标题加粗。
            //
            // 3.6.0 第 7.2 条：三个分组都关掉时整个区块消失（连标题和两条
            // 分隔线一起），主页只剩搜索 + 分类 + 概览 + 设置。
            // 第 7.4 条：这时候入口挪到「设置」行上方（见 `homeEditRow`），
            // 保证全关状态下仍然进得去。
            // 3.6.0（N-5 现象 1）：入口只在「**有组但全被关掉**」时出现。
            // 原来只判 `visibleSymbolGroups.isEmpty`，于是「还没有标的」「加载中」
            // 「加载失败」也会渲染 `homeEditRow`——首页空态凭空多出一条整行入口，
            // 而 7.4 的兜底语义只是「三组全关时入口仍可达」。
            if visibleSymbolGroups.isEmpty {
                if store.mySymbolGroups.isEmpty {
                    Text(store.loading ? "加载中" : "还没有标的")
                        .font(ThingsTheme.smallFont())
                        .foregroundColor(ThingsTheme.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, ThingsMetric.hPad)
                        .padding(.vertical, 12)
                }
                // 判据抽到 `ThingsHomeGroupConfig.showsFallbackEditEntry`：
                // 有组 + 全关 → 入口出现；空态/加载中/加载失败 → 不出现。
                if ThingsHomeGroupConfig.showsFallbackEditEntry(
                    allGroupsEmpty: store.mySymbolGroups.isEmpty,
                    visibleEmpty: visibleSymbolGroups.isEmpty) {
                    homeEditRow
                }
            } else {
                mySymbols(visibleSymbolGroups)

                ThingsDivider()
                    .padding(.vertical, 8)
            }

            // 3.4.0：概览页承载 3.3.0 界面上没有的那些服务端功能
            // （仪表盘 / 账户 / 净值 / 统计 / 待复盘 / 复盘流 / 成交 / 密钥）。
            NavigationLink(value: ThingsRoute.overview) {
                HStack(spacing: ThingsMetric.gap) {
                    Image(systemName: "square.grid.2x2")
                        .font(ThingsTheme.iconFont(16, weight: .semibold))
                        .foregroundColor(ThingsTheme.accent)
                        .frame(width: ThingsMetric.icon, height: ThingsMetric.icon)
                    Text("概览")
                        .font(ThingsTheme.itemFont())
                        .foregroundColor(ThingsTheme.text)
                    Spacer(minLength: 8)
                }
                .frame(minHeight: ThingsMetric.rowHeight)
                .padding(.horizontal, ThingsMetric.hPad)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hapticTap()

            NavigationLink(value: ThingsRoute.settings) {
                HStack(spacing: ThingsMetric.gap) {
                    Image(systemName: "gearshape")
                        .font(ThingsTheme.iconFont(16, weight: .semibold))
                        .foregroundColor(ThingsTheme.secondary)
                        .frame(width: ThingsMetric.icon, height: ThingsMetric.icon)
                    Text("设置")
                        .font(ThingsTheme.itemFont())
                        .foregroundColor(ThingsTheme.text)
                    Spacer(minLength: 8)
                }
                .frame(minHeight: ThingsMetric.rowHeight)
                .padding(.horizontal, ThingsMetric.hPad)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hapticTap()

            if let error = store.errorMessage {
                Text(error)
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.up)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 8)
            }
        }
    }

    // MARK: 我的标的（3.5.0 分组）

    /// 7.2 / 7.3：按 `tj.home.groupOrder` 排序、按 `tj.home.groupHidden` 过滤后的
    /// 分组。**只影响主页的「我的标的」区块**，搜索结果不受影响（7.6）。
    ///
    /// 3.6.0（N-2）：过滤/排序逻辑抽到
    /// `ThingsHomeGroupConfig.visible(groups:order:hidden:)`——它是纯函数，
    /// 用真实 Swift 单测覆盖「全 hidden → 空」「未知 key 回落」「重复 key 去重」，
    /// 不再是「grep 到 `hidden.contains(` 就判绿」。
    private var visibleSymbolGroups: [ThingsSymbolGroup] {
        return ThingsHomeGroupConfig.visible(
            groups: store.mySymbolGroups,
            order: ThingsHomeGroupConfig.normalizedOrder(groupOrderText),
            hidden: ThingsHomeGroupConfig.normalizedHidden(groupHiddenText))
    }

    /// 分组标题加粗（老板明确要求「已关闭计划这种标题记得加粗」），
    /// 行右侧是「代码 · 状态」，标的后面跟一个小的 T+0 标记。
    ///
    /// 3.6.0 第 7.1 条：每组折叠时最多 `collapsedLimit` 条，超出时组内最后
    /// 加一行「展开其余 N 个」；点开后变「收起」。展开状态只活在本页的
    /// `@State` 里，**不持久化**；每组独立。条目数不超过上限时不出这一行。
    /// 第 7.4 条：入口挂在**第一个分组标题行右侧**，所以分组全关时它会跟着
    /// 区块一起消失，改由「设置」行上方的 `homeEditRow` 兜底。
    private func mySymbols(_ groups: [ThingsSymbolGroup]) -> some View {
        return ForEach(Array(groups.enumerated()), id: \.element.id) { pair in
            groupTitleRow(pair.element, showsEdit: pair.offset == 0)
            symbolGroup(pair.element)
        }
    }

    /// 分组标题行：标题 + 右侧「编辑」文字按钮（12pt secondary，命中区 ≥32×32）。
    private func groupTitleRow(_ group: ThingsSymbolGroup, showsEdit: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(group.title)
                .font(ThingsTheme.sectionFont(true))
                .foregroundColor(ThingsTheme.title)
                .frame(maxWidth: .infinity, alignment: .leading)
            if showsEdit {
                Button {
                    // 打开面板是 tap 语义。
                    Haptics.tap()
                    showHomeEdit = true
                } label: {
                    Text("编辑")
                        .font(ThingsTheme.captionFont())
                        .foregroundColor(ThingsTheme.secondary)
                        .frame(width: 44, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("编辑主页")
            }
        }
        .padding(.horizontal, ThingsMetric.hPad)
        .padding(.top, 16)
        .padding(.bottom, 6)
    }

    /// 7.4 兜底入口：三个分组全关时，主页区块连标题一起消失，
    /// 这个「编辑主页」行顶在「设置」行上方，保证仍然进得去。
    private var homeEditRow: some View {
        Button {
            Haptics.tap()
            showHomeEdit = true
        } label: {
            HStack(spacing: ThingsMetric.gap) {
                Image(systemName: "square.grid.2x2")
                    .font(ThingsTheme.iconFont(15))
                    .foregroundColor(ThingsTheme.secondary)
                    .frame(width: ThingsMetric.icon, height: ThingsMetric.icon)
                Text("编辑主页")
                    .font(ThingsTheme.itemFont())
                    .foregroundColor(ThingsTheme.text)
                Spacer(minLength: 8)
                Text("分组显示与顺序")
                    .font(ThingsTheme.captionFont())
                    .foregroundColor(ThingsTheme.secondary)
            }
            .frame(minHeight: ThingsMetric.rowHeight)
            .padding(.horizontal, ThingsMetric.hPad)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 一组标的：前 `collapsedLimit` 条 + 可选的「展开其余 / 收起」行。
    @ViewBuilder
    private func symbolGroup(_ group: ThingsSymbolGroup) -> some View {
        let expanded = expandedGroups.contains(group.key)
        let total = group.items.count
        let hidden = total - Self.collapsedLimit
        let visible = expanded ? group.items : Array(group.items.prefix(Self.collapsedLimit))

        ForEach(visible) { row in
            NavigationLink(value: row.route) {
                ThingsDotRow(title: row.title,
                             detail: "\(row.symbol) · \(row.state)",
                             dayTrade: row.dayTrade)
            }
            .buttonStyle(.plain)
            .hapticTap()
        }

        if hidden > 0 {
            Button {
                // 展开/收起是「改状态」，用轻触。
                Haptics.tap()
                if expanded {
                    expandedGroups.remove(group.key)
                } else {
                    expandedGroups.insert(group.key)
                }
            } label: {
                Text(expanded ? "收起" : "展开其余 \(hidden) 个")
                    .font(ThingsTheme.captionFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // 缩进对齐行标题：行内左内边距 + 圆点列 + 间距。
                    .padding(.leading, ThingsMetric.hPad + ThingsMetric.icon + ThingsMetric.gap)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 搜索结果

    private var searchResults: some View {
        let results = store.search(search)
        return VStack(spacing: 0) {
            if results.isEmpty {
                Text("没有匹配的条目")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 24)
            } else {
                ForEach(results) { item in
                    NavigationLink(value: item.route) {
                        ThingsDotRow(title: item.title, detail: item.detail,
                                     dayTrade: item.dayTrade)
                    }
                    .buttonStyle(.plain)
                    .hapticTap()
                }
            }
        }
    }

    // MARK: 路由

    @ViewBuilder
    private func destination(_ route: ThingsRoute) -> some View {
        switch route {
        case .category(let category):
            ThingsCategoryScreen(category: category, store: store)
        case .watchDetail(let id):
            ThingsWatchDetail(watchID: id, store: store)
        case .planDetail(let id):
            ThingsPlanDetail(planID: id, store: store)
        case .dossierDetail(let symbol):
            ThingsDossierDetail(symbol: symbol, store: store)
        case .settings:
            ThingsSettingsView(api: store.api)
        case .overview:
            ThingsOverview(store: store)
        case .strategyList:
            ThingsCategoryScreen(category: .strategy, store: store)
        case .strategyDetail(let id):
            ThingsStrategyDetail(strategyID: id, store: store)
        case .strategyEdit(let id):
            // 路由式编辑：`id` nil = 新建。长按菜单里走的是 sheet，不占路由。
            ThingsStrategyEditSheet(api: store.api, strategyID: id,
                                    existing: store.strategies.first(where: { $0.id == id })) {
                Task { await store.load() }
            }
        }
    }
}
