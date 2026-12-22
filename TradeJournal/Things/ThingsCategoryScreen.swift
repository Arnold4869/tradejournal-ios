import SwiftUI

// MARK: - 二级：某一类下面的具体条目
//
// 3.4.0 的改动集中在这里：
//   1. 每一行都能**长按**（`contextMenu`），菜单项对应 APIClient 里已有的
//      删除 / 归档 / 复位方法；菜单本身用 `ThingsActionSheet` 画，不是系统 alert。
//   2. 所有删除都要经过 `ThingsConfirmSheet` 二次确认；需要写原因的
//      （归档、复制命名）走 `ThingsPromptSheet`。
//   3. 空态、错误、加载态补齐；策略分类有自己的新建入口。

struct ThingsCategoryScreen: View {
    let category: ThingsCategory
    @ObservedObject var store: ThingsStore

    @State private var createMode: ThingsCreateSheet.Mode?
    /// 正在长按的那一行。nil = 没有菜单。
    @State private var menuTarget: ThingsListItem?
    /// 悬浮菜单里的动作。和 `menuTarget` 一起设置，一起清空。
    @State private var menuActions: [ThingsActionSheet.Item] = []
    /// 被按那一行在列表坐标系里的顶部偏移，用来把悬浮框放到行旁边。
    @State private var rowTops: [String: CGFloat] = [:]
    /// 3.6.0（P1-3）：本次按压是否已经由长按触发过触感。
    /// 长按到 0.45s 时 `onChanged` 先把触感发掉并置位，抬起时
    /// 点击手势读到 `true` 就只复位、不再震——一按只震一次。
    @State private var longPressFired = false
    @State private var menuTop: CGFloat = 0
    /// 关注编辑 sheet 的目标（3.5.0：老板「没有编辑的选项」）。
    /// 用 `ThingsRecordEditTarget` 而不是裸 `Int?`：`sheet(item:)` 要求
    /// `Identifiable`，`Int` 不满足。
    @State private var watchEdit: ThingsRecordEditTarget?
    /// 计划编辑 sheet 的目标。
    @State private var planEdit: ThingsRecordEditTarget?
    /// 菜单之后要呈现的第二层。用「规格 + 动作」而不是存 View 实例，
    /// 这样每次呈现都是新的一份，不会把上一次的输入带过来。
    @State private var confirmSpec: ThingsConfirmSpec?
    @State private var promptSpec: ThingsPromptSpec?
    /// 策略编辑：nil = 不编辑；`new` = 新建。
    @State private var strategyEdit: ThingsStrategyEditTarget?

    var body: some View {
        ZStack {
            ThingsTheme.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    let items = store.items(for: category)
                    if store.loading && !store.hasLoaded {
                        ProgressView()
                            .padding(.top, 40)
                    } else if items.isEmpty {
                        emptyState
                    } else {
                        ForEach(items) { item in
                            row(item)
                        }
                    }

                    if let error = store.errorMessage {
                        Text(error)
                            .font(ThingsTheme.tinyFont())
                            .foregroundColor(ThingsTheme.up)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, ThingsMetric.hPad)
                            .padding(.top, 12)
                    }
                }
                .padding(.top, 8)
                // 3.6.0：同主页——行高 52 后 100pt 不够，FAB 会压住最后一行。
                .padding(.bottom, 120)
            }

            if category == .watch || category == .plan || category == .strategy {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        ThingsFAB { openCreate() }
                    }
                }
                .padding(.trailing, ThingsMetric.hPad)
                .padding(.bottom, 24)
            }

            // 3.5.0：长按直接浮出的动作面板（不再经过「更多操作」）。
            if let item = menuTarget, !menuActions.isEmpty {
                ThingsFloatingMenu(title: item.title, items: menuActions) {
                    closeMenu()
                }
                .padding(.top, menuTop)
            }
        }
        .coordinateSpace(name: "thingsList")
        .onPreferenceChange(ThingsRowAnchorKey.self) { value in
            rowTops = value
        }
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .tint(ThingsTheme.accent)
        .sheet(item: $createMode) { mode in
            ThingsCreateSheet(mode: mode, api: store.api) {
                Task { await store.load() }
            }
        }
        .sheet(item: $watchEdit) { target in
            Group {
                if let watch = store.watches.first(where: { $0.id == target.id }) {
                    ThingsWatchEditSheet(api: store.api, watch: watch) {
                        Task { await store.load() }
                    }
                }
            }
        }
        .sheet(item: $planEdit) { target in
            Group {
                if let plan = store.plans.first(where: { $0.id == target.id }) {
                    ThingsPlanEditSheet(api: store.api, plan: plan) {
                        Task { await store.load() }
                    }
                }
            }
        }
        .sheet(item: $confirmSpec) { spec in
            ThingsConfirmSheet(title: spec.title,
                               message: spec.message,
                               confirmTitle: spec.confirmTitle,
                               destructive: spec.destructive,
                               onConfirm: spec.action)
        }
        .sheet(item: $promptSpec) { spec in
            ThingsPromptSheet(title: spec.title,
                              message: spec.message,
                              placeholder: spec.placeholder,
                              confirmTitle: spec.confirmTitle,
                              destructive: spec.destructive,
                              required: spec.required,
                              onConfirm: spec.action)
        }
        .sheet(item: $strategyEdit) { target in
            ThingsStrategyEditSheet(api: store.api,
                                    strategyID: target.id,
                                    existing: strategy(for: target.id)) {
                Task { await store.load() }
            }
        }
        .task {
            if !store.hasLoaded {
                await store.load()
            }
        }
    }

    private func closeMenu() {
        menuTarget = nil
        menuActions = []
    }

    private func openCreate() {
        switch category {
        case .watch: createMode = .watch
        case .plan: createMode = .plan
        case .strategy: strategyEdit = ThingsStrategyEditTarget(id: nil)
        case .position, .review: break
        }
    }

    private func strategy(for id: Int?) -> StrategyTemplate? {
        guard let id = id else { return nil }
        return store.strategies.first(where: { $0.id == id })
    }

    // MARK: 行

    /// 一行 = 导航 + 长按浮出小面板。
    ///
    /// 3.5.0：去掉了「更多操作」这一跳（老板：中间这个更多操作没必要）。
    /// 长按直接弹 `ThingsFloatingMenu`——一张贴着行的小卡片，动作都在里面。
    ///
    /// 为什么不用 `contextMenu`：系统菜单画不出 Things 样式，而且它只能装
    /// 系统按钮；老板要的是「小的悬浮框」。所以用 `LongPressGesture` 自己接，
    /// 悬浮框按被按那一行的位置定位（`rowTops`）。
    private func row(_ item: ThingsListItem) -> some View {
        NavigationLink(value: item.route) {
            ThingsDotRow(title: item.title, detail: item.detail, dayTrade: item.dayTrade)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: ThingsRowAnchorKey.self,
                            value: [item.id: geo.frame(in: .named("thingsList")).minY])
                    }
                )
        }
        .buttonStyle(.plain)
        // 3.6.0（P1-3）：点行进详情页要有轻触。
        //
        // 原来这里是 `.hapticTap()`（`simultaneousGesture(TapGesture())`），
        // 和下面那个 `highPriorityGesture(LongPressGesture)` 并存时，
        // 长按抬起可能让两个手势都 `onEnded` → 一次「咚」+ 一次轻触，双震。
        //
        // 修法：仍然用 `simultaneousGesture(TapGesture())` 挂点击（这是
        // `NavigationLink` 唯一不会抢走导航的挂法），但把「只震一次」交给
        // `longPressFired` 这个互斥位，而不是交给手势优先级：
        //   - 长按到 0.45s 时 `onChanged` 先响 `select()` 并置位；
        //   - 抬起时点击手势读到已置位，就只复位、不再震。
        // 两个手势的先后不再影响结果：长按路径一定在阈值处先响，
        // 点击路径一定在抬起时读位，所以同一按最多一记。
        // 置位另有 0.5s 自愈，防止点击手势某次没被触发时把下一次点击吞掉。
        // 长按的语义同时从 `commit()` 改成 `select()`：弹出动作面板是
        // 「选中这一行」，不是提交，和点击的 `tap()` 在手上也分得开。
        //
        // 真机判断口径：长按 0.45s 抬起只应有一记「选中」感、不应出现
        // 「咚」；连续点 5 行应各响一记轻触；长按弹出菜单时不应同时导航。
        .simultaneousGesture(TapGesture().onEnded {
            if longPressFired {
                // 这一次按压已经由长按响过，抬起时只复位。
                longPressFired = false
            } else {
                Haptics.tap()
            }
        })
        // 长按优先：`highPriorityGesture` 抢在 NavigationLink 的点击之前，
        // 长按成功后不会再触发导航。`simultaneousGesture` 做不到这一点——
        // 那样长按会同时跳进详情页，老板看到的会是「按着按着页面跳走了」。
        .highPriorityGesture(
            LongPressGesture(minimumDuration: 0.45)
                .onChanged { _ in
                    // 到阈值即响，不等抬起——抬起那一刻两个手势都会收尾。
                    guard !longPressFired else { return }
                    longPressFired = true
                    Haptics.select()
                }
                .onEnded { _ in
                    openMenu(item)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        longPressFired = false
                    }
                }
        )
    }

    private func openMenu(_ item: ThingsListItem) {
        let actions = menuItems(for: item)
        guard !actions.isEmpty else {
            // 3.6.0（N-5 现象 2）：这一行没有任何动作，菜单不会出现——
            // 那这次按压就只剩长按的那一记「选中」了。互斥位必须**立刻**复位，
            // 不能等 `onEnded` 那个 0.5s 自愈：空窗期内用户点同一行/其它行
            // 会读到 `longPressFired == true`，只复位不震，等于吞一次点击。
            longPressFired = false
            return
        }
        menuTarget = item
        menuActions = actions
        // 行位置：拿不到（第一次布局前）就贴顶部。
        menuTop = rowTops[item.id] ?? 0
    }

    // MARK: 长按菜单内容

    private func menuItems(for item: ThingsListItem) -> [ThingsActionSheet.Item] {
        switch item.route {
        case .watchDetail(let id):
            return watchMenu(id: id)
        case .planDetail(let id):
            return planMenu(id: id)
        case .strategyDetail(let id):
            return strategyMenu(id: id)
        case .dossierDetail, .category, .settings, .overview, .strategyList, .strategyEdit:
            return []
        }
    }

    /// 关注：编辑 / 转成计划 / 归档 / 删除。
    ///
    /// 3.5.0：加了「编辑」——老板「进去之后没有编辑的选项，没法编辑」。
    /// 悬浮框里不放说明文字（老板嫌啰嗦），危险动作靠红字区分。
    private func watchMenu(id: Int) -> [ThingsActionSheet.Item] {
        let watch = store.watches.first(where: { $0.id == id })
        var items: [ThingsActionSheet.Item] = []

        items.append(ThingsActionSheet.Item(
            id: "edit",
            title: "编辑",
            icon: "square.and.pencil",
            action: { watchEdit = ThingsRecordEditTarget(id: id) }))

        if let watch = watch {
            items.append(ThingsActionSheet.Item(
                id: "convert",
                title: "转为计划",
                icon: "arrow.turn.down.right",
                action: { convert(watch) }))
        }

        items.append(ThingsActionSheet.Item(
            id: "drop",
            title: "归档关注",
            icon: "archivebox",
            action: { dropWatch(id: id) }))

        items.append(ThingsActionSheet.Item(
            id: "delete",
            title: "删除关注",
            icon: "trash",
            destructive: true,
            action: { askDeleteWatch(id: id) }))
        return items
    }

    /// 计划 / 持仓 / 复盘：删除 + 改状态。
    ///
    /// 单笔成交的删除不在这里：它需要 planID + tradeID 两个 ID，而这一行
    /// 只有 planID。成交的删除在计划详情的六栏面板里（每一笔都有自己的删除）。
    private func planMenu(id: Int) -> [ThingsActionSheet.Item] {
        var items: [ThingsActionSheet.Item] = []

        // 3.5.0：编辑排在第一位。计划/持仓/复盘都走同一个 `ThingsPlanEditSheet`
        // （改立项理由、失效条件、最坏情况），底层是 `PATCH /plans/{id}`。
        items.append(ThingsActionSheet.Item(
            id: "edit",
            title: "编辑",
            icon: "square.and.pencil",
            action: { planEdit = ThingsRecordEditTarget(id: id) }))

        switch category {
        case .position:
            items.append(ThingsActionSheet.Item(
                id: "close",
                title: "平仓",
                icon: "checkmark.circle",
                action: { askClose(id: id) }))
        case .review:
            items.append(ThingsActionSheet.Item(
                id: "reopen",
                title: "改回持仓",
                icon: "arrow.uturn.left",
                action: { setStatus(id: id, status: "entered") }))
        case .plan:
            items.append(ThingsActionSheet.Item(
                id: "drop",
                title: "作废计划",
                icon: "xmark.circle",
                action: { setStatus(id: id, status: "closed") }))
        case .watch, .strategy:
            break
        }

        items.append(ThingsActionSheet.Item(
            id: "delete",
            title: "删除计划",
            icon: "trash",
            destructive: true,
            action: { askDeletePlan(id: id) }))
        return items
    }

    private func strategyMenu(id: Int) -> [ThingsActionSheet.Item] {
        let current = strategy(for: id)
        var items: [ThingsActionSheet.Item] = []

        items.append(ThingsActionSheet.Item(
            id: "edit",
            title: "编辑策略",
            detail: "改名称、类别、条件与规则",
            icon: "square.and.pencil",
            action: { strategyEdit = ThingsStrategyEditTarget(id: id) }))

        items.append(ThingsActionSheet.Item(
            id: "duplicate",
            title: "复制一份",
            detail: "以当前内容为底新建，原策略不变",
            icon: "doc.on.doc",
            action: { askDuplicate(id: id, name: current?.name ?? "策略") }))

        if let current = current, current.hasDefault {
            items.append(ThingsActionSheet.Item(
                id: "reset",
                title: "恢复默认",
                detail: "把内置内容复位，自己加的条件会丢",
                icon: "arrow.counterclockwise",
                action: { askReset(id: id) }))
        }

        items.append(ThingsActionSheet.Item(
            id: "delete",
            title: "删除策略",
            detail: "删掉之后引用它的计划会失去策略名",
            icon: "trash",
            destructive: true,
            action: { askDeleteStrategy(id: id) }))
        return items
    }

    // MARK: 动作（全部走真实接口）

    private func askDeleteWatch(id: Int) {
        confirmSpec = ThingsConfirmSpec(
            title: "删除关注？",
            message: "删除后不可恢复。",
            confirmTitle: "删除",
            destructive: true,
            action: {
                Task {
                    do {
                        try await store.api.deleteWatch(id: id)
                        await store.load()
                        Haptics.success()
                    } catch {
                        store.errorMessage = thingsErrorText(error)
                        Haptics.error()
                    }
                }
            })
    }

    private func dropWatch(id: Int) {
        promptSpec = ThingsPromptSpec(
            title: "归档关注",
            message: "写下放弃原因，记录会保留。",
            placeholder: "例如：逻辑不再成立",
            confirmTitle: "归档",
            destructive: false,
            required: true,
            action: { reason in
                Task {
                    do {
                        _ = try await store.api.dropWatch(id: id, reason: reason)
                        await store.load()
                        Haptics.success()
                    } catch {
                        store.errorMessage = thingsErrorText(error)
                        Haptics.error()
                    }
                }
            })
    }

    private func askDeletePlan(id: Int) {
        confirmSpec = ThingsConfirmSpec(
            title: "删除计划？",
            message: "删除后不可恢复。",
            confirmTitle: "删除",
            destructive: true,
            action: {
                Task {
                    do {
                        try await store.api.deletePlan(id: id)
                        await store.load()
                        Haptics.success()
                    } catch {
                        store.errorMessage = thingsErrorText(error)
                        Haptics.error()
                    }
                }
            })
    }

    private func askDeleteStrategy(id: Int) {
        confirmSpec = ThingsConfirmSpec(
            title: "删除策略？",
            message: "引用它的计划会失去策略名。",
            confirmTitle: "删除",
            destructive: true,
            action: {
                Task {
                    do {
                        try await store.api.deleteTemplate(id: id)
                        await store.load()
                        Haptics.success()
                    } catch {
                        store.errorMessage = thingsErrorText(error)
                        Haptics.error()
                    }
                }
            })
    }

    private func askClose(id: Int) {
        confirmSpec = ThingsConfirmSpec(
            title: "平仓？",
            message: "标记为已平仓，转入「复盘」。",
            confirmTitle: "平仓",
            destructive: false,
            action: { setStatus(id: id, status: "closed") })
    }

    private func askReset(id: Int) {
        confirmSpec = ThingsConfirmSpec(
            title: "恢复默认？",
            message: "恢复为内置内容，自定义条件会被覆盖。",
            confirmTitle: "恢复默认",
            destructive: true,
            action: {
                Task {
                    do {
                        _ = try await store.api.resetTemplate(id: id)
                        await store.load()
                        Haptics.success()
                    } catch {
                        store.errorMessage = thingsErrorText(error)
                        Haptics.error()
                    }
                }
            })
    }

    private func askDuplicate(id: Int, name: String) {
        promptSpec = ThingsPromptSpec(
            title: "复制策略",
            message: "为副本命名，内容照抄当前这份。",
            placeholder: name + " 副本",
            confirmTitle: "复制",
            destructive: false,
            required: true,
            action: { newName in
                Task {
                    do {
                        _ = try await store.api.duplicateTemplate(id: id, name: newName)
                        await store.load()
                        Haptics.success()
                    } catch {
                        store.errorMessage = thingsErrorText(error)
                        Haptics.error()
                    }
                }
            })
    }

    private func setStatus(id: Int, status: String) {
        Task {
            do {
                _ = try await store.api.setPlanStatus(id: id, status: status)
                await store.load()
                Haptics.success()
            } catch {
                store.errorMessage = thingsErrorText(error)
                Haptics.error()
            }
        }
    }

    /// 转计划：用关注里的立项理由起一个计划。
    ///
    /// 顺序是「先建计划」——`convertWatch` 一次调用里由服务端同时建计划并把
    /// 关注标成 converted，所以不存在「建失败但关注已改状态」的中间态。
    private func convert(_ watch: Watch) {
        Task {
            do {
                let body = PlanBody(
                    symbol: watch.symbol, name: watch.name, market: watch.market,
                    direction: watch.direction, strategyID: watch.strategyID,
                    timeframe: "1D", planEntry: "", planStop: watch.watchStop,
                    planTargets: [], planSize: "",
                    riskPct: watch.riskPct ?? ThingsRules.riskPct,
                    accountSize: watch.accountSize, planBatches: [],
                    dayTrade: watch.dayTrade,
                    thesis: watch.thesis, invalidation: "", worstCase: "",
                    psychScore: nil, mood: [], psychAnswers: [:], checklistAnswers: [:])
                _ = try await store.api.convertWatch(id: watch.id, body: body)
                await store.load()
                Haptics.success()
            } catch {
                store.errorMessage = thingsErrorText(error)
                Haptics.error()
            }
        }
    }

    // MARK: 空态

    @ViewBuilder
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("暂无\(category.title)")
                .font(ThingsTheme.titleFont())
                .foregroundColor(ThingsTheme.title)

            switch category {
            case .watch:
                Text("把要跟踪的标的放进关注。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                Button("新建关注") {
                    Haptics.tap()
                    createMode = .watch
                }
                .font(ThingsTheme.actionFont())
                .foregroundColor(ThingsTheme.accent)
            case .plan:
                Text("计划是还没建仓的想法，写清理由和止损。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                Button("新建计划") {
                    Haptics.tap()
                    createMode = .plan
                }
                .font(ThingsTheme.actionFont())
                .foregroundColor(ThingsTheme.accent)
            case .position:
                Text("建仓后进入持仓，在计划详情记成交。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
            case .review:
                Text("平仓后进入复盘，在计划详情写结案。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
            case .strategy:
                Text("写清入场、离场与止损规则。\n计划可引用策略，复盘后按策略统计胜率。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                Button("新建策略") {
                    Haptics.tap()
                    strategyEdit = ThingsStrategyEditTarget(id: nil)
                }
                .font(ThingsTheme.actionFont())
                .foregroundColor(ThingsTheme.accent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, ThingsMetric.hPad)
        .padding(.top, 28)
    }
}

// MARK: - 弹层规格
//
// 存「要显示什么 + 确认后做什么」，而不是存一个已经构造好的 View：
// View 实例在 `@State` 里跨呈现复用会让上一次的 `@State`（输入框内容）
// 留下来，用户会看到上次的草稿。

struct ThingsConfirmSpec: Identifiable {
    let id = UUID()
    var title: String
    var message: String
    var confirmTitle: String
    var destructive: Bool
    var action: () -> Void
}

struct ThingsPromptSpec: Identifiable {
    let id = UUID()
    var title: String
    var message: String
    var placeholder: String
    var confirmTitle: String
    var destructive: Bool
    var required: Bool
    var action: (String) -> Void
}

/// 按 id 打开编辑 sheet 的最小目标类型。
/// `sheet(item:)` 要求 `Identifiable`，`Int?` 不满足。
struct ThingsRecordEditTarget: Identifiable {
    let id: Int
}

/// 策略编辑目标：`id == nil` 表示新建。
/// `Int?` 本身满足 `Hashable`，直接做 `Identifiable` 的 ID 即可。
struct ThingsStrategyEditTarget: Identifiable {
    let id: Int?
}
