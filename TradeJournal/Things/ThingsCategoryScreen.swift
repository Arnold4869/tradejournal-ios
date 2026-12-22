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
                .padding(.bottom, 100)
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
        .sheet(item: $menuTarget) { item in
            // 菜单项自己的 `action` 会在面板收起后再跑（`ThingsActionSheet`
            // 里那 0.3s 延迟就是为此）。所以这里不需要把第二层再往上抛：
            // 直接改本页的 `confirmSpec` / `promptSpec` 即可，UIKit 会先收
            // 起菜单、再呈现确认层。
            ThingsActionSheet(title: item.title,
                              subtitle: item.detail,
                              items: menuItems(for: item))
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

    /// 一行 = 导航 + 长按菜单。`contextMenu` 里只放一个「更多操作」：
    /// 系统菜单画不出 Things 样式，真正的动作面板由 `ThingsActionSheet` 呈现。
    private func row(_ item: ThingsListItem) -> some View {
        NavigationLink(value: item.route) {
            ThingsDotRow(title: item.title, detail: item.detail)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                Haptics.tap()
                menuTarget = item
            } label: {
                Label("更多操作", systemImage: "ellipsis.circle")
            }
        }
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

    private func watchMenu(id: Int) -> [ThingsActionSheet.Item] {
        let watch = store.watches.first(where: { $0.id == id })
        var items: [ThingsActionSheet.Item] = []

        items.append(ThingsActionSheet.Item(
            id: "drop",
            title: "归档关注",
            detail: "记录放弃原因，之后仍可在服务端查到",
            icon: "archivebox",
            action: { dropWatch(id: id) }))

        if let watch = watch {
            items.append(ThingsActionSheet.Item(
                id: "convert",
                title: "转成计划",
                detail: "按这条关注立项，进入「计划」",
                icon: "arrow.turn.down.right",
                action: { convert(watch) }))
        }

        items.append(ThingsActionSheet.Item(
            id: "delete",
            title: "删除关注",
            detail: "连同它的观察记录一起删除，不可恢复",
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

        switch category {
        case .position:
            items.append(ThingsActionSheet.Item(
                id: "close",
                title: "平仓",
                detail: "把这一轮标成已平仓，进入「复盘」",
                icon: "checkmark.circle",
                action: { askClose(id: id) }))
        case .review:
            items.append(ThingsActionSheet.Item(
                id: "reopen",
                title: "改回持仓",
                detail: "这一轮还没走完，放回「持仓」继续记",
                icon: "arrow.uturn.left",
                action: { setStatus(id: id, status: "entered") }))
        case .plan:
            items.append(ThingsActionSheet.Item(
                id: "drop",
                title: "作废计划",
                detail: "不再执行这个计划",
                icon: "xmark.circle",
                action: { setStatus(id: id, status: "closed") }))
        case .watch, .strategy:
            break
        }

        items.append(ThingsActionSheet.Item(
            id: "delete",
            title: "删除计划",
            detail: "连同成交与复盘一起删除，不可恢复",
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
            message: "这条关注和它的观察记录会一起从服务端删除，删掉之后找不回来。",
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
            message: "写一句为什么放弃。服务端会保留这条记录和原因，之后仍能查到。",
            placeholder: "例如：逻辑已经不成立 / 已有更好的标的",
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
            message: "这个计划、它下面的成交和复盘会一起从服务端删除，删掉之后找不回来。",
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
            message: "这个策略会从服务端删除。已经引用它的计划不会丢，但会显示不出策略名。",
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
            message: "把这一轮标成已平仓，之后它会出现在「复盘」里等你写结案。",
            confirmTitle: "平仓",
            destructive: false,
            action: { setStatus(id: id, status: "closed") })
    }

    private func askReset(id: Int) {
        confirmSpec = ThingsConfirmSpec(
            title: "恢复默认？",
            message: "这份策略会变回服务端内置的原始内容，你自己加的条件和规则会被覆盖。",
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
            message: "给新的一份起个名字，内容按当前这份抄过去。",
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
            Text("还没有\(category.title)")
                .font(ThingsTheme.titleFont())
                .foregroundColor(ThingsTheme.title)

            switch category {
            case .watch:
                Text("把想跟踪的标的放进关注，之后可以持续记观察。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                Button("新建关注") { createMode = .watch }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(ThingsTheme.accent)
            case .plan:
                Text("计划是还没建仓的想法，写清立项理由和止损。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                Button("新建计划") { createMode = .plan }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(ThingsTheme.accent)
            case .position:
                Text("计划建仓后会进入持仓；在计划详情里点「记成交」即可开始。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
            case .review:
                Text("计划平仓后进入复盘；在计划详情里点「复盘」写结案。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
            case .strategy:
                Text("策略是你反复用的那套做法：什么条件下进、什么时候走、错了怎么处理。\n计划可以引用策略，复盘之后就能按策略看胜率。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                Button("新建策略") { strategyEdit = ThingsStrategyEditTarget(id: nil) }
                    .font(.system(size: 15, weight: .medium))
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

/// 策略编辑目标：`id == nil` 表示新建。
/// `Int?` 本身满足 `Hashable`，直接做 `Identifiable` 的 ID 即可。
struct ThingsStrategyEditTarget: Identifiable {
    let id: Int?
}
