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
                    PlanEditView(mode: .edit(plan))
                        .environmentObject(session)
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
                    // 代码 17 semibold 等宽退回次要。顺序仍是「代码 → 名称」。
                    Text(plan.symbol)
                        .font(.system(size: 17, weight: .semibold, design: .monospaced))
                        .foregroundColor(theme.ink2)
                        .layoutPriority(1)
                    Text(plan.name)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(2)
                    Spacer(minLength: 4)
                    StatusPill(status: plan.status)
                }

                HStack(spacing: 6) {
                    Pill(plan.directionLabel, tint: plan.direction == "long" ? theme.up : theme.down)
                    Pill(plan.marketLabel, tint: theme.ink2)
                    if !plan.timeframe.isEmpty {
                        Pill(plan.timeframe, tint: theme.ink2)
                    }
                    if !plan.strategyName.isEmpty {
                        Pill(plan.strategyName, tint: theme.accent)
                    }
                    Spacer(minLength: 0)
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
                CardTitle("计划参数")
                LazyVGrid(columns: twoColumns, alignment: .leading, spacing: 12) {
                    ValueTile("买点", plan.planEntry.isEmpty ? "—" : plan.planEntry, mono: false)
                    ValueTile("止损", TJFormat.price(plan.planStop))
                    ValueTile("仓位", plan.planSize.isEmpty ? "—" : plan.planSize, mono: false)
                    ValueTile("单笔风险", plan.riskPct == nil ? "—" : TJFormat.pct(plan.riskPct))
                    ValueTile("账户本金", plan.accountSize == nil ? "未填" : TJFormat.money(plan.accountSize))
                    ValueTile("信心", plan.psychScore == nil ? "—" : "\(plan.psychScore ?? 0) / 5")
                    ValueTile("情绪", plan.mood.isEmpty ? "—" : plan.mood.joined(separator: "、"), mono: false)
                }

                // The size block: what the capital and stop price actually
                // allow, plus how it splits across staged entries. Rendered
                // even when it cannot be computed — the reason is the answer.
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
                    Text("当时写的理由")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(theme.ink3)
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

    var id: String {
        switch self {
        case .addTrade: return "add-trade"
        case .editTrade(let trade): return "edit-trade-\(trade.id)"
        case .review: return "review"
        case .editPlan: return "edit-plan"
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
