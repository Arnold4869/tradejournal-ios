import SwiftUI

/// The most important screen. Three numbered stages, exactly as specified:
///   ① 立项时写的  — the frozen snapshot + the plan grid
///   ② 实际执行    — fills + add-fill entry
///   ③ 复盘        — result, notes, deviation tags, followed-the-plan
/// The snapshot is rendered read-only; nothing on this page can edit it.
struct PlanDetailView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var planID: Int

    @State private var plan: Plan?
    @State private var templates: [StrategyTemplate] = []
    @State private var state: LoadState = .loading
    @State private var notice: Notice?
    /// One presentation slot for every sheet on this screen (see WatchDetailView
    /// for why several `.sheet` modifiers on one view cannot be relied on).
    @State private var sheet: PlanSheet?
    @State private var pendingAlert: PlanAlert?
    @State private var busy = false
    /// 「关注期间的记录」区块是否展开。默认收起：它是一段历史，
    /// 不该抢「立项时写的 / 实际执行 / 复盘」这三段的注意力。
    @State private var showSourceLogs = false
    /// 1.18.0：点小笔时「编辑页开在哪一块」。nil = 从头开始。
    ///
    /// 和 `sheet` 一起用：`sheet = .editPlan` 之前先把它设好，
    /// `PlanEditView(scrollTo:)` 读它决定滚到哪。`onDismiss` 里清回 nil，
    /// 否则下一次从右上角「编辑」进来会莫名其妙又滚一次。
    @State private var editTarget: PlanField?
    /// 1.18.0：本金 PATCH 失败时的那一句提示。
    ///
    /// 单独立一个 `@State` 而不是塞进 `notice`：`notice` 那一块在页面上
    /// 位于 K 线下方，本金格在更下面的「计划参数」卡里，写进 `notice`
    /// 用户可能根本滚不到。这里在参数卡内部原地显示（见 `accountSizeTile`），
    /// 保证「点了保存却失败」一定有可见的出口。
    @State private var accountSizeError: String?

    /// Shared 2-up grid geometry for the plan parameter / position tables.
    private let twoColumns = [GridItem(.flexible(), spacing: 12),
                              GridItem(.flexible(), spacing: 12)]

    var body: some View {
        PageScroll {
            switch state {
            case .loading:
                LoadingCards(count: 3, height: 120)
            case .failed(let message):
                ErrorBanner(message: message, retry: {
                    reload()
                })
            case .loaded:
                if let plan = plan {
                    loadedBody(plan)
                }
            }
        }
        .navigationBarTitle(plan?.symbol ?? "计划", displayMode: .inline)
        .navigationBarItems(trailing: menu)
        .background(theme.ground.ignoresSafeArea())
        .refreshable {
            await load()
        }
        .onAppear {
            if plan == nil {
                reload()
            }
        }
        .sheet(item: $sheet, onDismiss: {
            // 1.18.0：`editTarget` 只在「这一次打开编辑页」有效，关掉就清。
            // 不清的话，下一次从右上角「编辑」进来会沿用上次的小笔目标，
            // 页面莫名其妙又滚到别处。
            editTarget = nil
            reload()
        }) { which in
            if let plan = plan {
                switch which {
                case .addTrade:
                    TradeEntryView(planID: plan.id, defaultSide: suggestedSide(plan))
                        .environmentObject(session)
                case .editTrade(let trade):
                    TradeEntryView(planID: plan.id, defaultSide: suggestedSide(plan), editing: trade)
                        .environmentObject(session)
                case .review:
                    ReviewEditView(plan: plan)
                        .environmentObject(session)
                case .editPlan:
                    // 1.18.0：`editTarget` 为 nil 时 = 从头开始（右上角「编辑」
                    // 和底部「编辑计划」都走这条），非 nil 时滚到那一块。
                    PlanEditView(mode: .edit(plan), scrollTo: editTarget)
                        .environmentObject(session)
                case .accountSize:
                    // 1.18.0：本金输入框。保存后直接 PATCH，**不进编辑页**——
                    // 这是老板「本金在哪填」的正解。
                    //
                    // 闭包等请求结束才返回：成功返回 nil（输入框自己关掉），
                    // 失败返回原因（输入框留在原地显示，用户改完可重试）。
                    // 这样 sheet 的 onDismiss→reload 一定发生在 PATCH 之后。
                    AccountSizeSheet(current: plan.accountSize, onSave: { value in
                        await saveAccountSize(value, plan: plan)
                    })
                }
            }
        }
        // One alert slot for the whole screen: iOS 16 only honours the last
        // `.alert` modifier on a view, so every confirmation goes through this
        // single enum-driven presentation.
        .alert(item: $pendingAlert) { alert in
            alert.build(plan: plan,
                        onDelete: { deletePlan() },
                        onClose: { setStatus("closed") },
                        onEnter: { setStatus("entered") },
                        onDeleteTrade: { trade in deleteTrade(trade) })
        }
    }

    // MARK: Body

    @ViewBuilder
    private func loadedBody(_ plan: Plan) -> some View {
        TJSectionGroup {
            headerCard(plan)
        }

        // Live price sits right under the header: it is the number the user
        // looks at every time they open a plan, and it must never be confused
        // with the hand-typed 当前价 below.
        TJSectionGroup {
            QuotePanel(quote: plan.quote)
        }

        // K 线紧跟行情：现价是「现在」，K 线是「怎么走到现在」，
        // 止损/买点/目标价直接画在线上，比表格里三个数字直观得多。
        TJSectionGroup {
            KLineCard(symbol: plan.symbol, name: plan.name, market: plan.market,
                      overlays: KOverlays.forPlan(plan))
        }

        if let notice = notice {
            TJSectionGroup {
                InlineNotice(notice.message, isError: notice.isError)
                    .padding(.horizontal, 4)
            }
        }

        if plan.isLocked {
            TJSectionGroup {
                lockedBanner
            }
        }

        // 只在真的有关注期间记录时出现。不是从关注转来的计划、
        // 以及老服务端（不返回 source_watch_logs）都是空数组，整块不画。
        if !plan.sourceWatchLogs.isEmpty {
            TJSectionGroup {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 0) {
                        Button(action: {
                            showSourceLogs.toggle()
                            Haptics.select()
                        }) {
                            HStack(spacing: 6) {
                                Text("关注期间的记录（\(plan.sourceWatchLogs.count) 条）")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(theme.ink2)
                                Spacer(minLength: 0)
                                Image(systemName: showSourceLogs ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(theme.ink3)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PlainButtonStyle())

                        if showSourceLogs {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(plan.sourceWatchLogs) { log in
                                    sourceLogRow(log)
                                }
                            }
                            .padding(.top, 10)
                        }
                    }
                }
            }
        }

        TJSection(SectionHeader(1, "立项时写的",
                              subtitle: plan.snapshotAt == nil ? "快照" : "锁定于 \(TJFormat.dateTime(plan.snapshotAt))")) {
            SnapshotCard(plan: plan)
            planGridCard(plan)
            if plan.snapshot != nil {
                SnapshotDiffCard(plan: plan)
            }
        }

        TJSection(SectionHeader(2, "实际执行", subtitle: "\(plan.trades.count) 笔成交")) {
            tradesCard(plan)
            positionCard(plan)
        }

        TJSection(SectionHeader(3, "复盘", subtitle: plan.review == nil ? "未复盘" : plan.review?.resultLabel)) {
            if let review = plan.review {
                reviewCard(plan, review)
            } else {
                EmptyStateView(icon: "square.and.pencil",
                               title: "还没有复盘",
                               message: plan.isLocked ? "已经平仓，趁记忆还清楚写下执行偏差和教训。" : "平仓后再复盘；也可以先记下未结束的想法。",
                               actionTitle: "写复盘",
                               action: {
                                   sheet = .review
                                   Haptics.tap()
                               })
            }
            actionsCard(plan)
        }
    }

    private func headerCard(_ plan: Plan) -> some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // 1.15.0：与列表行同一套层次——名称 24 bold 是主信息，
                    // 代码 17 semibold 等宽退回次要。
                    // 1.19.0：顺序改成「名在前、码在后」（老板要求，样式不动），
                    // 代码加 `fixedSize` 保证它总被完整显示。
                    Text(plan.name)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(2)
                    Text(plan.symbol)
                        .font(.system(size: 17, weight: .semibold, design: .monospaced))
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    StatusPill(status: plan.status)
                }

                HStack(spacing: 6) {
                    // 1.19.0：老板「详情页显示它代码，下边有几个标签，因为默认
                    // 都是做多的，没必要把做多给它标上」——只有做空才渲染这个
                    // pill。做空仍用 `theme.down`（跌绿），与「涨红跌绿」同一套。
                    if plan.direction == "short" {
                        Pill(plan.directionLabel, tint: theme.down)
                    }
                    // 1.19.0：老板「然后是长期基金，也不用标，因为现在关注都是
                    // 长期基金」——`market == "fund"` 时不显示「场内基金」。
                    // **只隐藏 fund**，不是隐藏所有市场标签：将来加了期货/港股，
                    // 那些标签仍然有意义。`Market.label` 一个字没动（列表页/
                    // 网页端还在用）。
                    if plan.market != "fund" {
                        Pill(plan.marketLabel, tint: theme.ink2)
                    }
                    // 1.19.0：T+0（当天可平）。只在 true 时出现，false 不占位。
                    // 1.21.0：改读 isDayTrade —— 服务端字段缺失时用本地兜底。
                    if plan.isDayTrade {
                        Pill("T+0", tint: theme.accent)
                    }
                    if !plan.timeframe.isEmpty {
                        Pill(plan.timeframe, tint: theme.ink2)
                    }
                    if !plan.strategyName.isEmpty {
                        Pill(plan.strategyName, tint: theme.accent)
                    }
                    Spacer(minLength: 0)
                }

                // 1.21.0（P1-5）：详情页是决策页，T+0 影响的是「能不能当天
                // 止损」，光有一个标签没有「所以呢」；补一句解释。
                // T+1 标的不显示——详情页不提醒 T+1，避免噪音。
                if plan.isDayTrade {
                    Text("T+0 · 可当天平仓，不受隔夜限制")
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink3)
                }

                Hairline()

                HStack(alignment: .top, spacing: 8) {
                    MetricCell("加权成本",
                               plan.pnl.hasTrades ? TJFormat.price(plan.pnl.avgCost) : "—",
                               color: plan.pnl.hasTrades ? theme.ink : theme.ink3)
                    MetricCell("已实现",
                               plan.pnl.hasTrades ? TJFormat.signedMoney(plan.pnl.realized) : "—",
                               color: plan.pnl.hasTrades ? theme.pnlColor(plan.pnl.realized) : theme.ink3)
                    MetricCell("R 倍数",
                               plan.pnl.hasR ? TJFormat.r(plan.pnl.rMultiple) : "—",
                               color: plan.pnl.hasR ? theme.pnlColor(plan.pnl.rMultiple) : theme.ink3)
                }

                if let current = plan.currentPrice {
                    KeyValueRow("当前价", TJFormat.price(current), mono: true, color: theme.ink2)
                }
            }
        }
    }

    private var lockedBanner: some View {
        FloatingCard {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 13))
                    .foregroundColor(theme.ink2)
                VStack(alignment: .leading, spacing: 3) {
                    Text("交易逻辑已锁定")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(theme.ink)
                    Text("已平仓：买点、止损、止盈、仓位不能再改；理由、失效条件、最坏情况和复盘仍可编辑。")
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func planGridCard(_ plan: Plan) -> some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 12) {
                // 1.18.0：小笔 → 编辑页「价位与仓位」那一块
                // （买点 / 止损 / 仓位 / 风险 / 本金都在那里）。
                CardTitle("计划参数", onEdit: {
                    openEditor(.levels)
                })
                LazyVGrid(columns: twoColumns, alignment: .leading, spacing: 12) {
                    ValueTile("买点", plan.planEntry.isEmpty ? "—" : plan.planEntry, mono: false)
                    ValueTile("止损", TJFormat.price(plan.planStop))
                    ValueTile("仓位", plan.planSize.isEmpty ? "—" : plan.planSize, mono: false)
                    ValueTile("单笔风险", plan.riskPct == nil ? "—" : TJFormat.pct(plan.riskPct))
                    // 1.18.0：本金这一格改成「点一下就能填」。
                    // 老板原话「现在你必须输入全部本金，本金我在哪里输入？
                    // 你也没说，也不知道在哪输入现在」——原来这里是纯展示，
                    // 未填时只显示「未填」，没有任何入口。
                    accountSizeTile(plan)
                    ValueTile("信心", plan.psychScore == nil ? "—" : "\(plan.psychScore ?? 0) / 5")
                    ValueTile("情绪", plan.mood.isEmpty ? "—" : plan.mood.joined(separator: "、"), mono: false)
                }

                // 本金 PATCH 失败的出口：贴着参数卡内部显示，不丢到页面下方。
                // 文案带「重试」语义靠用户再点一次那一格，所以这里只报原因。
                if let accountSizeError = accountSizeError {
                    Text(accountSizeError)
                        .font(.system(size: 11))
                        .foregroundColor(theme.up)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // The size block: what the capital and stop price actually
                // allow, plus how it splits across staged entries. Rendered
                // even when it cannot be computed — the reason is the answer.
                //
                // 1.18.0：这里**不传** `onEditAccountSize`。本金入口就在这张卡
                // 上方三行的 `accountSizeTile` 里，同一个屏幕里再出现一个
                // 「填本金」按钮会让「到底点哪个」变成新问题。入口的唯一性
                // 在这里比「到处都能点」重要。
                if plan.size.ok || !plan.size.reason.isEmpty {
                    Hairline()
                    PositionCard(size: PositionMath.from(plan.size),
                                 batches: plan.size.batches,
                                 accountSize: plan.accountSize,
                                 riskPct: plan.riskPct)
                } else if plan.planBatches.count > 0 {
                    Hairline()
                    Text("分批建仓")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(theme.ink3)
                    ForEach(Array(plan.planBatches.enumerated()), id: \.offset) { pair in
                        KeyValueRow("第 \(pair.offset + 1) 批 · \(TJFormat.pct(pair.element.ratio))",
                                    TJFormat.price(pair.element.price)
                                    + (pair.element.note.isEmpty ? "" : " · \(pair.element.note)"),
                                    mono: true)
                    }
                }

                if !plan.planTargets.isEmpty {
                    Hairline()
                    Text("止盈档位")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(theme.ink3)
                    ForEach(Array(plan.planTargets.enumerated()), id: \.offset) { pair in
                        KeyValueRow("第 \(pair.offset + 1) 档 · \(TJFormat.pct(pair.element.ratio))",
                                    TJFormat.price(pair.element.price)
                                    + (pair.element.note.isEmpty ? "" : " · \(pair.element.note)"),
                                    mono: true)
                    }
                }

                Hairline()

                VStack(alignment: .leading, spacing: 8) {
                    // 1.18.0：理由这一块加小笔 → 编辑页「交易逻辑」。
                    // 原来只有一个 11pt 的灰标题，没有任何编辑入口；
                    // 老板要「每个需要编辑的东西旁边有个小笔」。
                    HStack(spacing: 0) {
                        Text("当时写的理由")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(theme.ink3)
                        Spacer(minLength: 0)
                        Button(action: {
                            openEditor(.thesis)
                        }) {
                            Image(systemName: "pencil")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(theme.ink3)
                                .frame(width: 30, height: 30)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PlainButtonStyle())
                        .accessibilityLabel("编辑立项理由")
                    }
                    Text(plan.thesis.isEmpty ? "未填写" : plan.thesis)
                        .font(.system(size: 13, design: .serif))
                        .foregroundColor(plan.thesis.isEmpty ? theme.ink3 : theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !plan.invalidation.isEmpty {
                        Text("什么证明我错了：\(plan.invalidation)")
                            .font(.system(size: 12, design: .serif))
                            .foregroundColor(theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !plan.worstCase.isEmpty {
                        Text("最坏情况：\(plan.worstCase)")
                            .font(.system(size: 12, design: .serif))
                            .foregroundColor(theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !plan.psychAnswers.isEmpty || !plan.checklistAnswers.isEmpty {
                    Hairline()
                    AnswersReadOnly(answers: plan.psychAnswers,
                                    checklist: plan.checklistAnswers,
                                    labels: labelMap())
                }
            }
        }
    }

    /// 一条「关注期间的记录」。布局与 `WatchDetailView.logRow` 一致：
    /// 左侧固定 86pt 放日期/价格，右侧放备注。只读——这里展示的是历史，
    /// 改动要到关注详情页去做（那边有编辑和删除）。
    private func sourceLogRow(_ log: WatchLog) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(log.date)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundColor(theme.ink)
                if let price = log.price {
                    Text(TJFormat.price(price))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(theme.ink2)
                }
            }
            .frame(width: 86, alignment: .leading)

            Text(log.note.isEmpty ? "（无备注）" : log.note)
                .font(.system(size: 12, design: .serif))
                .foregroundColor(log.note.isEmpty ? theme.ink3 : theme.ink)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
    }

    private func tradesCard(_ plan: Plan) -> some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle("成交流水", trailing: plan.trades.isEmpty ? nil : "\(plan.trades.count) 笔")

                if plan.trades.isEmpty {
                    Text("还没有成交。标记进场后在这里记录每一笔买卖。")
                        .font(.system(size: 12))
                        .foregroundColor(theme.ink3)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        // Keyed by fill id: rows can now be edited and deleted,
                        // and an offset-based id renumbers every later row.
                        ForEach(Array(plan.trades.enumerated()), id: \.element.id) { pair in
                            if pair.offset > 0 {
                                Hairline()
                            }
                            tradeRow(pair.element, locked: plan.isLocked)
                        }
                    }
                }

                Button(action: {
                    sheet = .addTrade
                    Haptics.tap()
                }) {
                    Text("＋ 加成交")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    /// `locked` mirrors the server rule (store.tradeGuard): once a plan is closed
    /// the fills it was scored on cannot be rewritten, so the edit entry would
    /// only produce a 400 after the user retyped everything.
    private func tradeRow(_ trade: Trade, locked: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(trade.sideLabel)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(trade.side == "buy" ? theme.up : theme.down)
                .frame(width: 34, alignment: .leading)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    NumText(TJFormat.price(trade.price), size: 14, weight: .medium)
                    Text("×")
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink3)
                    NumText(TJFormat.qty(trade.qty), size: 13, color: theme.ink2)
                }
                HStack(spacing: 8) {
                    Text(TJFormat.dateTime(trade.tradedAt))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(theme.ink3)
                    if trade.fee > 0 {
                        Text("费 \(TJFormat.money(trade.fee))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(theme.ink3)
                    }
                }
                if !trade.note.isEmpty {
                    Text(trade.note)
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink2)
                }
            }

            Spacer(minLength: 0)

            // Fills were delete-only: a wrong price meant deleting the row and
            // retyping it, which also reset its position in the ledger.
            Menu {
                if !locked {
                    Button(action: {
                        Haptics.tap()
                        sheet = .editTrade(trade)
                    }) {
                        Label("改", systemImage: "pencil")
                    }
                }
                Button(role: .destructive, action: {
                    Haptics.tap()
                    pendingAlert = .deleteTrade(trade)
                }) {
                    Label("删", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(theme.ink3)
                    .frame(width: 32, height: 28)
                    .contentShape(Rectangle())
            }
        }
    }

    private func positionCard(_ plan: Plan) -> some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle("持仓与盈亏", trailing: plan.pnl.hasTrades ? nil : "无成交")
                LazyVGrid(columns: twoColumns, alignment: .leading, spacing: 12) {
                    ValueTile("买入", plan.pnl.hasTrades ? TJFormat.qty(plan.pnl.boughtQty) : "—")
                    ValueTile("卖出", plan.pnl.hasTrades ? TJFormat.qty(plan.pnl.soldQty) : "—")
                    ValueTile("未平仓", plan.pnl.hasTrades ? TJFormat.qty(plan.pnl.openQty) : "—")
                    ValueTile("手续费", plan.pnl.hasTrades ? TJFormat.money(plan.pnl.totalFees) : "—")
                    ValueTile("未实现",
                              plan.pnl.hasTrades ? TJFormat.signedMoney(plan.pnl.unrealized) : "—",
                              color: plan.pnl.hasTrades ? theme.pnlColor(plan.pnl.unrealized) : theme.ink3)
                    ValueTile("总盈亏",
                              plan.pnl.hasTrades ? TJFormat.signedMoney(plan.pnl.totalPnl) : "—",
                              color: plan.pnl.hasTrades ? theme.pnlColor(plan.pnl.totalPnl) : theme.ink3)
                }
                Text("所有金额与 R 均由服务端按实际成交计算；没有成交时显示「—」而不是 0。")
                    .font(.system(size: 11))
                    .foregroundColor(theme.ink3)
            }
        }
    }

    private func reviewCard(_ plan: Plan, _ review: Review) -> some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("复盘")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(theme.ink)
                    Spacer(minLength: 8)
                    Pill(review.resultLabel, tint: theme.resultColor(review.result))
                }

                HStack(spacing: 8) {
                    Text(review.followedPlan == nil ? "是否按计划：未记录" : (review.followedPlan == true ? "按计划执行" : "偏离了计划"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(review.followedPlan == true ? theme.down : theme.ink2)
                    Spacer(minLength: 0)
                    Text(TJFormat.day(review.reviewedAt))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(theme.ink3)
                }

                if !review.deviationTags.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("偏差标签")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(theme.ink3)
                        FlowTags(tags: review.deviationTags)
                    }
                }

                if !review.executionNote.isEmpty {
                    reviewSection("执行说明", review.executionNote)
                }
                if !review.psychNote.isEmpty {
                    reviewSection("心理说明", review.psychNote)
                }
                if !review.lesson.isEmpty {
                    reviewSection("教训", review.lesson)
                }

                Button(action: {
                    sheet = .review
                    Haptics.tap()
                }) {
                    Text("编辑复盘")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private func reviewSection(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(theme.ink3)
            Text(text)
                .font(.system(size: 13, design: .serif))
                .foregroundColor(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func actionsCard(_ plan: Plan) -> some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle("操作")

                // One tap writes the live price as 当前价, server-side. Disabled
                // (with the reason as the label) whenever the feed gave nothing,
                // so the button can never silently do nothing.
                Button(action: {
                    syncPrice(plan)
                }) {
                    Text(syncTitle(plan))
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(busy || !(plan.quote?.hasPrice ?? false))

                // 也认 `watching`：那是老计划可能残留的状态值（服务端 planStatuses
                // 白名单里没有它，新计划不会是这个值）。留着这一支只是让历史数据
                // 仍然能标记进场，删掉会让那些计划卡在「没有下一步按钮」。
                if plan.statusEnum == .planned || plan.statusEnum == .watching {
                    Button(action: {
                        pendingAlert = .enter
                    }) {
                        Text("标记进场")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(busy)
                }
                if plan.statusEnum == .planned || plan.statusEnum == .entered {
                    Button(action: {
                        pendingAlert = .close
                    }) {
                        Text("标记平仓")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(busy)
                }
                Button(action: {
                    sheet = .editPlan
                    Haptics.tap()
                }) {
                    Text(plan.isLocked ? "编辑备注与复盘" : "编辑计划")
                }
                .buttonStyle(SecondaryButtonStyle())

                Button(action: {
                    pendingAlert = .delete
                }) {
                    Text("删除计划")
                }
                .buttonStyle(DestructiveButtonStyle())
                .disabled(busy)
            }
        }
    }

    private var menu: some View {
        Menu {
            Button(action: {
                sheet = .editPlan
                Haptics.tap()
            }) {
                Label("编辑", systemImage: "pencil")
            }
            Button(action: {
                reload()
            }) {
                Label("刷新", systemImage: "arrow.clockwise")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .foregroundColor(theme.accent)
        }
    }

    // MARK: 1.18.0 就地编辑 / 本金入口

    /// 「账户本金」那一格：未填时是可点的引导，已填时仍可点改。
    ///
    /// 尺寸与 `ValueTile` 一致（标签 11pt + 值 14pt 等宽、左对齐、撑满列宽），
    /// 这样它混在 LazyVGrid 里不会让那一行高度跳变——`ValueTile` 是两行，
    /// 这里也是两行，标签行高度相同。
    ///
    /// 命中区：整格 44pt 左右高（标签 13 + 间距 3 + 值 20 + 上下内边距），
    /// 横向撑满一列（约 150pt），远大于 30×30；仍然显式 `contentShape`，
    /// 因为值是 `Text`，不加的话只有字形本身可点。
    private func accountSizeTile(_ plan: Plan) -> some View {
        let filled = plan.accountSize != nil
        return Button(action: {
            Haptics.tap()
            accountSizeError = nil
            sheet = .accountSize
        }) {
            VStack(alignment: .leading, spacing: 3) {
                Text("账户本金")
                    .font(.system(size: 11))
                    .foregroundColor(theme.ink3)
                HStack(spacing: 4) {
                    if filled {
                        NumText(TJFormat.money(plan.accountSize), size: 14,
                                weight: .medium, color: theme.ink)
                        // 已填时给一个极小的 pencil：不写「点此修改」这种长文案，
                        // 一个图标就够——这一格的重点已经从「填」变成「改」。
                        Image(systemName: "pencil")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(theme.ink3)
                    } else {
                        Text("未填 · 点此填写")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(theme.accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        // 与同页其它写操作一致：请求在飞时不再接受第二次点击，
        // 否则连点两下会发两个 PATCH（后到的那个覆盖先到的，结果看运气）。
        .disabled(busy)
        .accessibilityLabel(filled ? "修改账户本金" : "填写账户本金")
    }

    /// 打开编辑页并滚到指定区块。`editTarget` 必须在 `sheet` 之前赋值，
    /// 否则 sheet 已经用旧的 nil 建好了视图。
    private func openEditor(_ field: PlanField) {
        Haptics.tap()
        editTarget = field
        sheet = .editPlan
    }

    /// 本金直接 PATCH 到服务端，成功后 reload。
    ///
    /// 只带 `account_size` 一个业务字段。`PlanPatchBody` 的 thesis /
    /// invalidation / worst_case 三个是**非可选**的必填字段（服务端把它们
    /// 当「全量覆盖」处理），所以原样回传计划里已有的值——语义仍是「不改」。
    /// 其余可选字段一律传 nil，`encode(to:)` 会整条省略，服务端就不会动它们。
    ///
    /// 失败时写 `accountSizeError`（参数卡内部原地显示）+ `Haptics.error()`，
    /// **不只写 log**。成功时清掉旧错误并刷新整页，让仓位数字跟着变。
    private func saveAccountSize(_ value: Double, plan: Plan) async -> String? {
        busy = true
        accountSizeError = nil
        let body = PlanPatchBody(
            symbol: nil,
            name: nil,
            market: nil,
            direction: nil,
            strategyID: nil,
            timeframe: nil,
            planEntry: nil,
            planStop: nil,
            planTargets: nil,
            planSize: nil,
            riskPct: nil,
            accountSize: value,
            planBatches: nil,
            thesis: plan.thesis,
            invalidation: plan.invalidation,
            worstCase: plan.worstCase,
            psychScore: nil,
            mood: plan.mood,
            psychAnswers: plan.psychAnswers,
            checklistAnswers: plan.checklistAnswers)
        do {
            let updated = try await session.api.updatePlan(id: plan.id, body: body)
            await MainActor.run {
                self.plan = updated
                busy = false
                accountSizeError = nil
            }
            return nil
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                busy = false
                // 两个出口都写：输入框里显示（用户正在看着它），
                // 参数卡里也留一句（万一输入框被关掉，回到页面仍看得到）。
                accountSizeError = "账户本金没保存成功：\(message)"
            }
            return "账户本金没保存成功：\(message)"
        }
    }

    // MARK: Helpers

    private func suggestedSide(_ plan: Plan) -> TradeSide {
        if plan.direction == "short" {
            return plan.pnl.openQty > 0 ? .buy : .sell
        }
        return plan.pnl.openQty > 0 ? .sell : .buy
    }

    /// Maps check keys back to their human labels using the selected template,
    /// so the read-only answers read as sentences rather than keys.
    private func labelMap() -> [String: String] {
        var map: [String: String] = [:]
        guard let plan = plan, let templateID = plan.strategyID else { return map }
        guard let template = templates.first(where: { $0.id == templateID }) else { return map }
        for item in template.entryCriteria {
            map[item.key] = item.label
        }
        for item in template.psychChecks {
            map[item.key] = item.label
        }
        return map
    }

    // MARK: Actions

    private func reload() {
        Task {
            await load()
        }
    }

    private func load() async {
        do {
            async let planTask = session.api.plan(id: planID)
            async let templateTask = session.api.templates()
            let loadedPlan = try await planTask
            let loadedTemplates = try await templateTask
            await MainActor.run {
                plan = loadedPlan
                templates = loadedTemplates.templates
                state = .loaded
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                if plan == nil {
                    state = .failed(message)
                } else {
                    notice = .error(message)
                }
            }
        }
    }

    /// Button label doubles as the explanation: with no live price the button
    /// says why it is off instead of leaving a mystery disabled control.
    private func syncTitle(_ plan: Plan) -> String {
        if let quote = plan.quote, quote.hasPrice {
            return "按行情更新当前价（\(TJFormat.price(quote.last))）"
        }
        return "暂无行情，当前价请手动填写"
    }

    /// Writes the live price as 当前价 through the server, which owns the feed.
    /// A failed lookup comes back as 404 + reason, so the notice always says
    /// what actually happened.
    private func syncPrice(_ plan: Plan) {
        busy = true
        Task {
            do {
                let updated = try await session.api.syncPlanPrice(planID: plan.id)
                await MainActor.run {
                    self.plan = updated
                    busy = false
                    if let price = updated.currentPrice {
                        notice = .info("当前价已按行情更新为 \(TJFormat.price(price))")
                    } else {
                        notice = .info("当前价已更新")
                    }
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    busy = false
                    notice = .error(message)
                }
            }
        }
    }

    private func setStatus(_ status: String) {
        busy = true
        Haptics.commit()
        Task {
            do {
                let updated = try await session.api.setPlanStatus(id: planID, status: status)
                await MainActor.run {
                    plan = updated
                    busy = false
                    notice = .info(status == "closed" ? "已平仓，交易逻辑已锁定" : "状态已更新")
                    Haptics.success()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    busy = false
                    notice = .error(message)
                }
            }
        }
    }

    private func deleteTrade(_ trade: Trade) {
        busy = true
        Task {
            do {
                let updated = try await session.api.deleteTrade(planID: planID, tradeID: trade.id)
                await MainActor.run {
                    plan = updated
                    busy = false
                    notice = .info("成交已删除，盈亏已重新计算")
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    busy = false
                    notice = .error(message)
                }
            }
        }
    }

    private func deletePlan() {
        busy = true
        Task {
            do {
                try await session.api.deletePlan(id: planID)
                await MainActor.run {
                    busy = false
                    presentationMode.wrappedValue.dismiss()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    busy = false
                    notice = .error(message)
                }
            }
        }
    }
}

/// Wrapping tag row (iOS 16 has no FlowLayout, so this is a manual wrap).
struct FlowTags: View {
    @Environment(\.theme) private var theme

    var tags: [String]

    private let columns = [GridItem(.adaptive(minimum: 70), spacing: 8)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
            ForEach(tags, id: \.self) { tag in
                Text(tag)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(theme.up)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(theme.up.opacity(0.10))
                    )
            }
        }
    }
}

// MARK: - Confirmations

/// Every sheet this screen can present, so it needs exactly one `.sheet`
/// modifier (same reason as `PlanAlert`).
enum PlanSheet: Identifiable {
    case addTrade
    case editTrade(Trade)
    case review
    case editPlan
    /// 1.18.0：账户本金输入框。合并进这个枚举而不是再挂一个 `.sheet`——
    /// iOS 16 同一个视图上多个 `.sheet` 只有最后一个生效。
    case accountSize

    var id: String {
        switch self {
        case .addTrade: return "add-trade"
        case .editTrade(let trade): return "edit-trade-\(trade.id)"
        case .review: return "review"
        case .editPlan: return "edit-plan"
        case .accountSize: return "account-size"
        }
    }
}

/// Every destructive or state-changing action on the detail page, so the
/// screen needs exactly one `.alert` modifier (iOS 16 limitation).
enum PlanAlert: Identifiable {
    case enter
    case close
    case delete
    case deleteTrade(Trade)

    var id: String {
        switch self {
        case .enter: return "enter"
        case .close: return "close"
        case .delete: return "delete"
        case .deleteTrade(let trade): return "trade-\(trade.id)"
        }
    }

    func build(plan: Plan?,
               onDelete: @escaping () -> Void,
               onClose: @escaping () -> Void,
               onEnter: @escaping () -> Void,
               onDeleteTrade: @escaping (Trade) -> Void) -> Alert {
        switch self {
        case .enter:
            return Alert(title: Text("标记进场？"),
                         message: Text("状态将变为「持仓中」，之后可以录入成交。"),
                         primaryButton: .default(Text("进场"), action: onEnter),
                         secondaryButton: .cancel(Text("取消")))
        case .close:
            return Alert(title: Text("标记平仓？"),
                         message: Text("平仓后交易逻辑（买点、止损、止盈、仓位）将被锁定，不能再改。"),
                         primaryButton: .destructive(Text("平仓"), action: onClose),
                         secondaryButton: .cancel(Text("取消")))
        case .delete:
            let trades = plan?.trades.count ?? 0
            let reviews = plan?.review == nil ? 0 : 1
            return Alert(title: Text("删除计划？"),
                         message: Text("将连同 \(trades) 笔成交与 \(reviews) 条复盘一起删除，不可恢复。"),
                         primaryButton: .destructive(Text("删除"), action: onDelete),
                         secondaryButton: .cancel(Text("取消")))
        case .deleteTrade(let trade):
            return Alert(title: Text("删除这笔成交？"),
                         message: Text("\(trade.sideLabel) \(TJFormat.qty(trade.qty)) @ \(TJFormat.price(trade.price))，删除后盈亏会重新计算。"),
                         primaryButton: .destructive(Text("删除"), action: {
                             onDeleteTrade(trade)
                         }),
                         secondaryButton: .cancel(Text("取消")))
        }
    }
}
