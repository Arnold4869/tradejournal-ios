import SwiftUI

/// 计划详情：新的层次是「原文 → 当前计划 → 实际执行 → 复盘 → 操作」。
/// 原文（plan_snapshot）只读；当前计划可编辑；平仓后交易逻辑锁定，只有
/// 备注类字段和复盘仍可改。所有数字（盈亏 / R / 仓位数量）来自服务端。
struct PlanDetailView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var planID: Int

    @State private var plan: Plan?
    @State private var templates: [StrategyTemplate] = []
    @State private var state: LoadState = .loading
    @State private var notice: Notice?
    @State private var sheet: PlanSheet?
    @State private var pendingAlert: PlanAlert?
    @State private var busy = false
    @State private var showSourceLogs = false
    @State private var editTarget: PlanField?
    @State private var accountSizeError: String?

    private let twoColumns = [GridItem(.flexible(), spacing: TJSpace.md),
                              GridItem(.flexible(), spacing: TJSpace.md)]

    var body: some View {
        TJPage {
            switch state {
            case .loading:
                TJLoading(count: 3, height: 120)
            case .failed(let message):
                TJErrorState(message: message, retry: {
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
                    PlanEditView(mode: .edit(plan), scrollTo: editTarget)
                        .environmentObject(session)
                case .accountSize:
                    TJAccountSizeSheet(current: plan.accountSize, onSave: { value in
                        await saveAccountSize(value, plan: plan)
                    })
                }
            }
        }
        .alert(item: $pendingAlert) { alert in
            alert.build(plan: plan,
                        onDelete: { deletePlan() },
                        onClose: { setStatus("closed") },
                        onEnter: { setStatus("entered") },
                        onCancel: { setStatus("cancelled") },
                        onDeleteTrade: { trade in deleteTrade(trade) })
        }
    }

    // MARK: - Body

    @ViewBuilder
    private func loadedBody(_ plan: Plan) -> some View {
        TJBand("计划", subtitle: plan.symbol, trailing: plan.statusEnum?.label ?? plan.status)
        headerCard(plan)

        TJBand("行情", subtitle: "实时报价")
        TJQuotePanel(quote: plan.quote)

        TJBand("K 线", subtitle: "8 周期 · 指标 · 副图 · 全屏")
        KLineCard(symbol: plan.symbol, name: plan.name, market: plan.market,
                  overlays: KOverlays.forPlan(plan))

        if let notice = notice {
            TJNotice(notice.message, isError: notice.isError)
        }

        if plan.isLocked {
            lockedBanner
        }

        if !plan.sourceWatchLogs.isEmpty {
            sourceLogsCard(plan)
        }

        TJBand("立项原文",
               subtitle: plan.snapshotAt == nil ? "快照" : "锁定于 \(TJFormat.dateTime(plan.snapshotAt))",
               trailing: "只读")
        SnapshotCard(plan: plan)
        if plan.snapshot != nil {
            SnapshotDiffCard(plan: plan)
        }

        TJBand("当前计划", subtitle: "可编辑字段")
        planGridCard(plan)

        TJBand("实际执行", subtitle: "\(plan.trades.count) 笔成交")
        tradesCard(plan)
        positionCard(plan)

        TJBand("复盘", subtitle: plan.review == nil ? "未复盘" : plan.review?.resultLabel)
        if let review = plan.review {
            reviewCard(plan, review)
        } else {
            TJEmptyState(icon: "square.and.pencil",
                         title: "还没有复盘",
                         message: plan.isLocked ? "已经平仓，趁记忆还清楚写下执行偏差和教训。" : "平仓后再复盘；也可以先记下未结束的想法。",
                         actionTitle: "写复盘",
                         action: {
                             sheet = .review
                             Haptics.tap()
                         })
        }

        TJBand("操作")
        actionsCard(plan)
    }

    // MARK: - Header

    private func headerCard(_ plan: Plan) -> some View {
        return TJSpan(padding: TJSpace.page, bottomRule: true) {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                HStack(alignment: .firstTextBaseline, spacing: TJSpace.sm) {
                    Text(plan.name)
                        .font(TJType.title())
                        .foregroundColor(theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(2)
                    Text(plan.symbol)
                        .font(TJType.number(15, weight: .semibold))
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    TJStatusBadge(status: plan.status)
                }

                HStack(spacing: 6) {
                    if plan.direction == "short" {
                        TJPill(plan.directionLabel, tint: theme.down)
                    }
                    if plan.market != "fund" {
                        TJPill(plan.marketLabel, tint: theme.ink2)
                    }
                    if plan.isDayTrade {
                        TJPill("T+0", tint: theme.accent)
                    }
                    if !plan.timeframe.isEmpty {
                        TJPill(plan.timeframe, tint: theme.ink2)
                    }
                    if !plan.strategyName.isEmpty {
                        TJPill(plan.strategyName, tint: theme.accent)
                    }
                    Spacer(minLength: 0)
                }

                if plan.isDayTrade {
                    Text("T+0 · 可当天平仓，不受隔夜限制")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                }

                TJRule()

                HStack(spacing: 0) {
                    TJStat("加权成本",
                           plan.pnl.hasTrades ? TJFormat.price(plan.pnl.avgCost) : "—",
                           color: plan.pnl.hasTrades ? theme.ink : theme.ink3)
                        .padding(.horizontal, 8)
                    Rectangle().fill(theme.divider).frame(width: 1, height: 30)
                    TJStat("已实现",
                           plan.pnl.hasTrades ? TJFormat.signedMoney(plan.pnl.realized) : "—",
                           color: plan.pnl.hasTrades ? theme.pnlColor(plan.pnl.realized) : theme.ink3)
                        .padding(.horizontal, 8)
                    Rectangle().fill(theme.divider).frame(width: 1, height: 30)
                    TJStat("R 倍数",
                           plan.pnl.hasR ? TJFormat.r(plan.pnl.rMultiple) : "—",
                           color: plan.pnl.hasR ? theme.pnlColor(plan.pnl.rMultiple) : theme.ink3)
                        .padding(.horizontal, 8)
                }

                if let current = plan.currentPrice {
                    TJKVRow("当前价", TJFormat.price(current), mono: true, color: theme.ink2)
                }
            }
        }
    }

    private var lockedBanner: some View {
        return TJSpan(padding: TJSpace.md, background: theme.band, bottomRule: true) {
            HStack(alignment: .top, spacing: TJSpace.sm) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 13))
                    .foregroundColor(theme.ink2)
                VStack(alignment: .leading, spacing: TJSpace.xxs + 1) {
                    Text("交易逻辑已锁定")
                        .font(TJType.subheadMedium())
                        .foregroundColor(theme.ink)
                    Text("已平仓：买点、止损、止盈、仓位不能再改；理由、失效条件、最坏情况和复盘仍可编辑。")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func sourceLogsCard(_ plan: Plan) -> some View {
        return TJSpan(padding: TJSpace.page, bottomRule: true) {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: {
                    showSourceLogs.toggle()
                    Haptics.select()
                }) {
                    HStack(spacing: 6) {
                        Text("关注期间的记录（\(plan.sourceWatchLogs.count) 条）")
                            .font(TJType.subheadMedium())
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
                    VStack(alignment: .leading, spacing: TJSpace.sm) {
                        ForEach(plan.sourceWatchLogs) { log in
                            sourceLogRow(log)
                        }
                    }
                    .padding(.top, TJSpace.md)
                }
            }
        }
    }

    private func sourceLogRow(_ log: WatchLog) -> some View {
        return HStack(alignment: .top, spacing: TJSpace.md) {
            VStack(alignment: .leading, spacing: TJSpace.xxs) {
                Text(log.date)
                    .font(TJType.number(12, weight: .medium))
                    .foregroundColor(theme.ink)
                if let price = log.price {
                    Text(TJFormat.price(price))
                        .font(TJType.number(12, weight: .regular))
                        .foregroundColor(theme.ink2)
                }
            }
            .frame(width: 86, alignment: .leading)

            Text(log.note.isEmpty ? "（无备注）" : log.note)
                .font(TJType.readingSmall())
                .foregroundColor(log.note.isEmpty ? theme.ink3 : theme.ink)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
    }

    // MARK: - Current plan

    private func planGridCard(_ plan: Plan) -> some View {
        return TJSpan(padding: TJSpace.page, bottomRule: true) {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                TJBlockTitle("计划参数", onEdit: {
                    openEditor(.levels)
                })
                LazyVGrid(columns: twoColumns, alignment: .leading, spacing: TJSpace.md) {
                    TJStat("买点", plan.planEntry.isEmpty ? "—" : plan.planEntry, color: theme.ink, size: 14)
                    TJStat("止损", TJFormat.price(plan.planStop), color: theme.ink, size: 14)
                    TJStat("仓位", plan.planSize.isEmpty ? "—" : plan.planSize, color: theme.ink, size: 14)
                    TJStat("单笔风险", plan.riskPct == nil ? "—" : TJFormat.pct(plan.riskPct), color: theme.ink, size: 14)
                    accountSizeTile(plan)
                    TJStat("信心", plan.psychScore == nil ? "—" : "\(plan.psychScore ?? 0) / 5", color: theme.ink, size: 14)
                    TJStat("情绪", plan.mood.isEmpty ? "—" : plan.mood.joined(separator: "、"), color: theme.ink, size: 14)
                }

                if let accountSizeError = accountSizeError {
                    Text(accountSizeError)
                        .font(TJType.caption())
                        .foregroundColor(theme.up)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if plan.size.ok || !plan.size.reason.isEmpty {
                    TJRule()
                    TJPositionView(size: plan.size,
                                   batches: plan.size.batches,
                                   accountSize: plan.accountSize,
                                   riskPct: plan.riskPct,
                                   onEditAccountSize: nil)
                } else if !plan.planBatches.isEmpty {
                    TJRule()
                    Text("分批建仓")
                        .font(TJType.captionMedium())
                        .foregroundColor(theme.ink3)
                    ForEach(Array(plan.planBatches.enumerated()), id: \.offset) { pair in
                        TJKVRow("第 \(pair.offset + 1) 批 · \(TJFormat.pct(pair.element.ratio))",
                                TJFormat.price(pair.element.price)
                                + (pair.element.note.isEmpty ? "" : " · \(pair.element.note)"),
                                mono: true)
                    }
                }

                if !plan.planTargets.isEmpty {
                    TJRule()
                    Text("止盈档位")
                        .font(TJType.captionMedium())
                        .foregroundColor(theme.ink3)
                    ForEach(Array(plan.planTargets.enumerated()), id: \.offset) { pair in
                        TJKVRow("第 \(pair.offset + 1) 档 · \(TJFormat.pct(pair.element.ratio))",
                                TJFormat.price(pair.element.price)
                                + (pair.element.note.isEmpty ? "" : " · \(pair.element.note)"),
                                mono: true)
                    }
                }

                TJRule()

                VStack(alignment: .leading, spacing: TJSpace.sm) {
                    HStack(spacing: 0) {
                        Text("当时写的理由")
                            .font(TJType.captionMedium())
                            .foregroundColor(theme.ink3)
                        Spacer(minLength: 0)
                        TJPencilButton(label: "编辑立项理由", action: {
                            openEditor(.thesis)
                        })
                    }
                    Text(plan.thesis.isEmpty ? "未填写" : plan.thesis)
                        .font(TJType.reading())
                        .foregroundColor(plan.thesis.isEmpty ? theme.ink3 : theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !plan.invalidation.isEmpty {
                        Text("什么证明我错了：\(plan.invalidation)")
                            .font(TJType.readingSmall())
                            .foregroundColor(theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !plan.worstCase.isEmpty {
                        Text("最坏情况：\(plan.worstCase)")
                            .font(TJType.readingSmall())
                            .foregroundColor(theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !plan.psychAnswers.isEmpty || !plan.checklistAnswers.isEmpty {
                    TJRule()
                    TJAnswersView(answers: plan.psychAnswers,
                                  checklist: plan.checklistAnswers,
                                  labels: labelMap())
                }
            }
        }
    }

    private func accountSizeTile(_ plan: Plan) -> some View {
        let filled = plan.accountSize != nil
        return Button(action: {
            Haptics.tap()
            accountSizeError = nil
            sheet = .accountSize
        }) {
            VStack(alignment: .leading, spacing: TJSpace.xxs + 1) {
                Text("账户本金")
                    .font(TJType.caption())
                    .foregroundColor(theme.ink3)
                HStack(spacing: TJSpace.xs) {
                    if filled {
                        TJNum(TJFormat.money(plan.accountSize), size: 14, weight: .semibold, color: theme.ink)
                        Image(systemName: "pencil")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(theme.ink3)
                    } else {
                        Text("未填 · 点此填写")
                            .font(TJType.subheadMedium())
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
        .disabled(busy)
        .accessibilityLabel(filled ? "修改账户本金" : "填写账户本金")
    }

    // MARK: - Execution

    private func tradesCard(_ plan: Plan) -> some View {
        return TJSpan(padding: TJSpace.page, bottomRule: true) {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                TJBlockTitle("成交流水", trailing: plan.trades.isEmpty ? nil : "\(plan.trades.count) 笔")

                if plan.trades.isEmpty {
                    Text("还没有成交。标记进场后在这里记录每一笔买卖。")
                        .font(TJType.subhead())
                        .foregroundColor(theme.ink3)
                } else {
                    VStack(alignment: .leading, spacing: TJSpace.sm) {
                        ForEach(Array(plan.trades.enumerated()), id: \.element.id) { pair in
                            if pair.offset > 0 {
                                TJRule()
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
                .buttonStyle(TJSecondaryButtonStyle())
            }
        }
    }

    private func tradeRow(_ trade: Trade, locked: Bool) -> some View {
        return HStack(alignment: .center, spacing: TJSpace.sm) {
            Text(trade.sideLabel)
                .font(TJType.label())
                .foregroundColor(trade.side == "buy" ? theme.up : theme.down)
                .frame(width: 24, alignment: .leading)

            VStack(alignment: .leading, spacing: TJSpace.xxs + 1) {
                HStack(spacing: TJSpace.sm) {
                    TJNum(TJFormat.price(trade.price), size: 14, weight: .medium)
                    Text("×")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                    TJNum(TJFormat.qty(trade.qty), size: 13, weight: .regular, color: theme.ink2)
                }
                HStack(spacing: TJSpace.sm) {
                    Text(TJFormat.dateTime(trade.tradedAt))
                        .font(TJType.number(11, weight: .regular))
                        .foregroundColor(theme.ink3)
                    if trade.fee > 0 {
                        Text("费 \(TJFormat.money(trade.fee))")
                            .font(TJType.number(11, weight: .regular))
                            .foregroundColor(theme.ink3)
                    }
                }
                if !trade.note.isEmpty {
                    Text(trade.note)
                        .font(TJType.caption())
                        .foregroundColor(theme.ink2)
                }
            }

            Spacer(minLength: 0)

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
        return TJSpan(padding: TJSpace.page, bottomRule: true) {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                TJBlockTitle("持仓与盈亏", trailing: plan.pnl.hasTrades ? nil : "无成交")
                LazyVGrid(columns: twoColumns, alignment: .leading, spacing: TJSpace.md) {
                    TJStat("买入", plan.pnl.hasTrades ? TJFormat.qty(plan.pnl.boughtQty) : "—", color: theme.ink, size: 14)
                    TJStat("卖出", plan.pnl.hasTrades ? TJFormat.qty(plan.pnl.soldQty) : "—", color: theme.ink, size: 14)
                    TJStat("未平仓", plan.pnl.hasTrades ? TJFormat.qty(plan.pnl.openQty) : "—", color: theme.ink, size: 14)
                    TJStat("手续费", plan.pnl.hasTrades ? TJFormat.money(plan.pnl.totalFees) : "—", color: theme.ink, size: 14)
                    TJStat("未实现",
                           plan.pnl.hasTrades ? TJFormat.signedMoney(plan.pnl.unrealized) : "—",
                           color: plan.pnl.hasTrades ? theme.pnlColor(plan.pnl.unrealized) : theme.ink3, size: 14)
                    TJStat("总盈亏",
                           plan.pnl.hasTrades ? TJFormat.signedMoney(plan.pnl.totalPnl) : "—",
                           color: plan.pnl.hasTrades ? theme.pnlColor(plan.pnl.totalPnl) : theme.ink3, size: 14)
                }
                Text("所有金额与 R 均由服务端按实际成交计算；没有成交时显示「—」而不是 0。")
                    .font(TJType.caption())
                    .foregroundColor(theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Review

    private func reviewCard(_ plan: Plan, _ review: Review) -> some View {
        return TJSpan(padding: TJSpace.page, bottomRule: true) {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                HStack(alignment: .firstTextBaseline) {
                    Text("复盘")
                        .font(TJType.headline())
                        .foregroundColor(theme.ink)
                    Spacer(minLength: TJSpace.sm)
                    TJPill(review.resultLabel, tint: theme.resultColor(review.result))
                }

                HStack(spacing: TJSpace.sm) {
                    Text(review.followedPlan == nil ? "是否按计划：未记录" : (review.followedPlan == true ? "按计划执行" : "偏离了计划"))
                        .font(TJType.subheadMedium())
                        .foregroundColor(review.followedPlan == true ? theme.down : theme.ink2)
                    Spacer(minLength: 0)
                    Text(TJFormat.day(review.reviewedAt))
                        .font(TJType.number(11, weight: .regular))
                        .foregroundColor(theme.ink3)
                }

                if !review.deviationTags.isEmpty {
                    VStack(alignment: .leading, spacing: TJSpace.xs + 2) {
                        Text("偏差标签")
                            .font(TJType.captionMedium())
                            .foregroundColor(theme.ink3)
                        TJFlowTags(tags: review.deviationTags)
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
                .buttonStyle(TJSecondaryButtonStyle())
            }
        }
    }

    private func reviewSection(_ title: String, _ text: String) -> some View {
        return VStack(alignment: .leading, spacing: TJSpace.xs) {
            Text(title)
                .font(TJType.captionMedium())
                .foregroundColor(theme.ink3)
            Text(text)
                .font(TJType.reading())
                .foregroundColor(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func actionsCard(_ plan: Plan) -> some View {
        return TJSpan(padding: TJSpace.page, bottomRule: true) {
            VStack(alignment: .leading, spacing: TJSpace.sm + 2) {
                Button(action: {
                    syncPrice(plan)
                }) {
                    Text(syncTitle(plan))
                }
                .buttonStyle(TJSecondaryButtonStyle())
                .disabled(busy || !(plan.quote?.hasPrice ?? false))

                if plan.statusEnum == .planned || plan.statusEnum == .watching {
                    Button(action: {
                        pendingAlert = .enter
                    }) {
                        Text("标记进场")
                    }
                    .buttonStyle(TJPrimaryButtonStyle())
                    .disabled(busy)
                }
                if plan.statusEnum == .planned || plan.statusEnum == .entered {
                    Button(action: {
                        pendingAlert = .close
                    }) {
                        Text("标记平仓")
                    }
                    .buttonStyle(TJSecondaryButtonStyle())
                    .disabled(busy)
                }
                if plan.statusEnum == .planned || plan.statusEnum == .entered {
                    Button(action: {
                        pendingAlert = .cancel
                    }) {
                        Text("取消计划")
                    }
                    .buttonStyle(TJSecondaryButtonStyle())
                    .disabled(busy)
                }
                Button(action: {
                    sheet = .editPlan
                    Haptics.tap()
                }) {
                    Text(plan.isLocked ? "编辑备注与复盘" : "编辑计划")
                }
                .buttonStyle(TJSecondaryButtonStyle())

                NavigationLink(destination: TimelineView(symbol: plan.symbol,
                                                         market: plan.market,
                                                         name: plan.name)
                    .environmentObject(session)) {
                    Text("查看这只票的时间线")
                }
                .buttonStyle(TJSecondaryButtonStyle())

                Button(action: {
                    pendingAlert = .delete
                }) {
                    Text("删除计划")
                }
                .buttonStyle(TJDangerButtonStyle())
                .disabled(busy)
            }
        }
    }

    private var menu: some View {
        return Menu {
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

    // MARK: - Helpers

    private func openEditor(_ field: PlanField) {
        Haptics.tap()
        editTarget = field
        sheet = .editPlan
    }

    private func saveAccountSize(_ value: Double, plan: Plan) async -> String? {
        busy = true
        accountSizeError = nil
        let body = PlanPatchBody(
            symbol: nil, name: nil, market: nil, direction: nil, strategyID: nil,
            timeframe: nil, planEntry: nil, planStop: nil, planTargets: nil,
            planSize: nil, riskPct: nil, accountSize: value, planBatches: nil,
            thesis: plan.thesis, invalidation: plan.invalidation, worstCase: plan.worstCase,
            psychScore: nil, mood: plan.mood, psychAnswers: plan.psychAnswers,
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
                accountSizeError = "账户本金没保存成功：\(message)"
            }
            return "账户本金没保存成功：\(message)"
        }
    }

    private func suggestedSide(_ plan: Plan) -> TradeSide {
        if plan.direction == "short" {
            return plan.pnl.openQty > 0 ? .buy : .sell
        }
        return plan.pnl.openQty > 0 ? .sell : .buy
    }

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

    private func reload() {
        Task {
            await load()
        }
    }

    private func load() async {
        do {
            let loadedPlan = try await session.api.plan(id: planID)
            var loadedTemplates: [StrategyTemplate] = []
            if let response = try? await session.api.templates() {
                loadedTemplates = response.templates
            }
            await MainActor.run {
                plan = loadedPlan
                templates = loadedTemplates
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

    private func syncTitle(_ plan: Plan) -> String {
        if let quote = plan.quote, quote.hasPrice {
            return "按行情更新当前价（\(TJFormat.price(quote.last))）"
        }
        return "暂无行情，当前价请手动填写"
    }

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
                    if status == "closed" {
                        notice = .info("已平仓，交易逻辑已锁定")
                    } else if status == "cancelled" {
                        notice = .info("计划已取消")
                    } else {
                        notice = .info("状态已更新")
                    }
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

// MARK: - Confirmations

enum PlanSheet: Identifiable {
    case addTrade
    case editTrade(Trade)
    case review
    case editPlan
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

enum PlanAlert: Identifiable {
    case enter
    case close
    case cancel
    case delete
    case deleteTrade(Trade)

    var id: String {
        switch self {
        case .enter: return "enter"
        case .close: return "close"
        case .cancel: return "cancel"
        case .delete: return "delete"
        case .deleteTrade(let trade): return "trade-\(trade.id)"
        }
    }

    func build(plan: Plan?,
               onDelete: @escaping () -> Void,
               onClose: @escaping () -> Void,
               onEnter: @escaping () -> Void,
               onCancel: @escaping () -> Void,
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
        case .cancel:
            return Alert(title: Text("取消计划？"),
                         message: Text("状态变为「已取消」，之后不能再标记进场或平仓。"),
                         primaryButton: .destructive(Text("取消计划"), action: onCancel),
                         secondaryButton: .cancel(Text("再想想")))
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
