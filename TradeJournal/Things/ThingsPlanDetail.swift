import SwiftUI

// MARK: - 三级：计划 / 持仓 / 复盘详情（看详情 + 记成交 / 复盘 / 改备注 / 改状态）

struct ThingsPlanDetail: View {
    let planID: Int
    @ObservedObject var store: ThingsStore

    private var api: APIClient { store.api }

    @State private var plan: Plan?
    @State private var columns: DossierColumnsResponse?
    @State private var rounds: DossierRoundsResponse?
    @State private var loading = true
    @State private var working = false
    @State private var errorText: String?
    @State private var showRecord = false
    @State private var showReview = false
    @State private var showEdit = false

    var body: some View {
        ZStack {
            ThingsTheme.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if loading && plan == nil {
                        ProgressView()
                            .padding(.top, 40)
                    } else if let plan = plan {
                        content(plan)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(errorText ?? "读取计划失败")
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.up)
                            Button("重试") {
                                Task { await load() }
                            }
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(ThingsTheme.accent)
                        }
                        .padding(.horizontal, ThingsMetric.hPad)
                        .padding(.top, 28)
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .tint(ThingsTheme.accent)
        .safeAreaInset(edge: .bottom) {
            if plan != nil {
                ThingsActionBar(primary: "记成交", secondary: "复盘",
                                onPrimary: { showRecord = true },
                                onSecondary: { showReview = true })
            }
        }
        .task {
            await load()
        }
        .sheet(isPresented: $showRecord) {
            Group {
                if let plan = plan {
                    ThingsRecordSheet(
                        api: store.api, symbol: plan.symbol, name: plan.name,
                        dossierMarket: plan.market, dayTrade: plan.isDayTrade,
                        roundSeq: currentRoundSeq, planID: plan.id,
                        onSaved: {
                            Task {
                                await load()
                                await store.load()
                            }
                        }
                    )
                }
            }
        }
        .sheet(isPresented: $showReview) {
            Group {
                if let plan = plan {
                    ThingsReviewSheet(
                        api: store.api, symbol: plan.symbol, name: plan.name,
                        dayTrade: plan.isDayTrade, roundSeq: currentRoundSeq,
                        planID: plan.id,
                        onSaved: {
                            Task {
                                await load()
                                await store.load()
                            }
                        }
                    )
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            Group {
                if let plan = plan {
                    ThingsPlanEditSheet(api: store.api, plan: plan) {
                        Task {
                            await load()
                            await store.load()
                        }
                    }
                }
            }
        }
    }

    private var currentRoundSeq: Int {
        if let seq = rounds?.current?.seq { return seq }
        if let seq = columns?.currentRound?.seq { return seq }
        return 1
    }

    @ViewBuilder
    private func content(_ plan: Plan) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(plan.thingsTitle)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(ThingsTheme.title)
                    ThingsMarketBadge(dayTrade: plan.isDayTrade)
                }
                HStack(spacing: 8) {
                    Text(plan.symbol)
                        .font(ThingsTheme.smallFont())
                        .foregroundColor(ThingsTheme.secondary)
                    Text(plan.statusLabel)
                        .font(ThingsTheme.smallFont())
                        .foregroundColor(ThingsTheme.accent)
                }
            }
            .padding(.horizontal, ThingsMetric.hPad)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ThingsInfoRow(label: "状态", value: plan.statusLabel)
            ThingsInfoRow(label: "方向", value: plan.directionLabel)
            ThingsInfoRow(label: "市场", value: plan.marketLabel)
            if !plan.strategyName.isEmpty {
                ThingsInfoRow(label: "策略", value: plan.strategyName)
            }
            if !plan.timeframe.isEmpty {
                ThingsInfoRow(label: "周期", value: plan.timeframe)
            }
            ThingsInfoRow(label: "建仓区间", value: plan.planEntry.isEmpty ? ThingsTheme.dash : plan.planEntry)
            ThingsInfoRow(label: "止损", value: TJFormat.price(plan.planStop))
            ThingsInfoRow(label: "目标", value: targetsText(plan))
            ThingsInfoRow(label: "仓位", value: sizeText(plan))
            ThingsInfoRow(label: "风险比例", value: plan.riskPct == nil ? ThingsTheme.dash : String(format: "%.1f%%", plan.riskPct ?? 0))
            ThingsInfoRow(label: "当前价", value: TJFormat.price(plan.currentPrice))
            let pnlValue: Double? = plan.pnl.hasTrades ? plan.pnl.totalPnl : nil
            let rValue: Double? = plan.pnl.hasR ? plan.pnl.rMultiple : nil
            ThingsInfoRow(label: "盈亏",
                          value: plan.pnl.hasTrades ? TJFormat.signedMoney(plan.pnl.totalPnl) : ThingsTheme.dash,
                          valueColor: ThingsTheme.pnlColor(pnlValue))
            ThingsInfoRow(label: "R",
                          value: plan.pnl.hasR ? TJFormat.r(plan.pnl.rMultiple) : ThingsTheme.dash,
                          valueColor: ThingsTheme.pnlColor(rValue))
            ThingsInfoRow(label: "持仓",
                          value: plan.pnl.hasTrades
                            ? "\(TJFormat.qty(plan.pnl.openQty)) 股 · 成本 \(TJFormat.price(plan.pnl.avgCost))"
                            : ThingsTheme.dash)

            // 3.4.0：详情页带 K 线。用 `ThingsKLineBlock`（内部复用 KLineChart），
            // 不是旧 `KLineCard`——那个读旧 Theme 的纸本色底，和白底风格冲突。
            ThingsKLineBlock(api: api,
                             symbol: plan.symbol,
                             name: plan.thingsTitle,
                             market: plan.market,
                             caption: plan.isDayTrade ? "T+0 标的，当日可平" : "")
            ThingsSectionTitle(title: "立项")
            ThingsFieldBlock(label: "立项理由", value: plan.thesis)
                .padding(.horizontal, ThingsMetric.hPad)
            ThingsFieldBlock(label: "失效条件", value: plan.invalidation)
                .padding(.horizontal, ThingsMetric.hPad)
                .padding(.top, 8)
            ThingsFieldBlock(label: "最坏情况", value: plan.worstCase)
                .padding(.horizontal, ThingsMetric.hPad)
                .padding(.top, 8)

            HStack(spacing: 18) {
                Button("改备注") { showEdit = true }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(ThingsTheme.accent)
                Menu(working ? "处理中…" : "改状态") {
                    Button("等信号") { setStatus("planned") }
                    Button("持仓中") { setStatus("entered") }
                    Button("已平仓") { setStatus("closed") }
                    Button("已复盘") { setStatus("reviewed") }
                    Button("已取消") { setStatus("cancelled") }
                }
                .disabled(working)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(ThingsTheme.accent)
            }
            .padding(.horizontal, ThingsMetric.hPad)
            .padding(.top, 14)

            if let errorText = errorText {
                Text(errorText)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.up)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 10)
            }

            ThingsSectionTitle(title: "档案栏目")
            if let columns = columns {
                ThingsColumnsPanel(
                    symbol: plan.symbol, name: plan.name, market: plan.market,
                    dayTrade: plan.isDayTrade, roundSeq: currentRoundSeq,
                    planID: plan.id, columns: columns.columns, api: store.api,
                    onChanged: {
                        Task {
                            await load()
                            await store.load()
                        }
                    }
                )
            } else {
                Text(ThingsTheme.dash)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.bottom, 12)
            }

            ThingsSectionTitle(title: "轮次")
            if let rounds = rounds {
                VStack(spacing: 0) {
                    if let current = rounds.current {
                        roundRow(current, isCurrent: true)
                    }
                    ForEach(rounds.history) { round in
                        roundRow(round, isCurrent: false)
                    }
                }
                .padding(.horizontal, ThingsMetric.hPad)
            } else {
                Text(ThingsTheme.dash)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.bottom, 12)
            }
        }
    }

    private func targetsText(_ plan: Plan) -> String {
        if plan.planTargets.isEmpty { return ThingsTheme.dash }
        return plan.planTargets.map { target in
            let note = target.note.isEmpty ? "" : " \(target.note)"
            return "\(TJFormat.price(target.price))（\(String(format: "%.0f%%", target.ratio))）\(note)"
        }.joined(separator: " · ")
    }

    private func sizeText(_ plan: Plan) -> String {
        if plan.size.ok {
            return "\(TJFormat.qty(plan.size.qty)) 股 · 名义 \(TJFormat.num(plan.size.notional)) · 风险额 \(TJFormat.num(plan.size.riskAmount))"
        }
        if !plan.planSize.isEmpty { return plan.planSize }
        if !plan.size.reason.isEmpty { return plan.size.reason }
        return ThingsTheme.dash
    }

    private func roundRow(_ round: DossierRound, isCurrent: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(ThingsRoundFormat.two(round.seq))
                .font(ThingsTheme.numberFont(12))
                .foregroundColor(isCurrent ? ThingsTheme.accent : ThingsTheme.secondary)
                .frame(width: 26, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(ThingsRoundFormat.shortDate(round.entryAt)) → \(round.isOpen ? "持仓" : ThingsRoundFormat.shortDate(round.closeAt))")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.text)
                Text("持有 \(round.holdingDays.map { "\($0) 日" } ?? ThingsTheme.dash) · 数量 \(TJFormat.qty(round.qty))")
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.secondary)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text(TJFormat.signedMoney(round.pnl))
                    .font(ThingsTheme.numberFont(12))
                    .foregroundColor(ThingsTheme.pnlColor(round.pnl))
                Text(round.isOpen ? "持仓" : TJFormat.r(round.r))
                    .font(ThingsTheme.numberFont(11))
                    .foregroundColor(ThingsTheme.secondary)
            }
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) {
            Rectangle().fill(ThingsTheme.divider).frame(height: 1)
        }
    }

    // MARK: 数据与动作

    private func load() async {
        await MainActor.run {
            loading = true
            errorText = nil
        }
        do {
            let loaded = try await api.plan(id: planID)
            await MainActor.run {
                plan = loaded
                loading = false
            }
            do {
                let c = try await api.dossierColumns(symbol: loaded.symbol)
                await MainActor.run { columns = c }
            } catch {
                // 栏目接口失败不把整页打成错误页，保留计划本身。
            }
            do {
                let r = try await api.dossierRounds(symbol: loaded.symbol, page: 1, pageSize: 10)
                await MainActor.run { rounds = r }
            } catch {
                // 轮次接口失败同上。
            }
        } catch {
            await MainActor.run {
                loading = false
                errorText = thingsErrorText(error)
            }
        }
    }

    private func setStatus(_ status: String) {
        working = true
        errorText = nil
        Task {
            do {
                _ = try await api.setPlanStatus(id: planID, status: status)
                await MainActor.run { working = false }
                await load()
                await store.load()
            } catch {
                await MainActor.run {
                    working = false
                    errorText = thingsErrorText(error)
                }
            }
        }
    }
}

// MARK: - 改备注（立项 / 失效 / 最坏情况）

struct ThingsPlanEditSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    let api: APIClient
    let plan: Plan
    let onSaved: () -> Void

    @State private var thesis = ""
    @State private var invalidation = ""
    @State private var worstCase = ""
    @State private var saving = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ZStack {
                ThingsTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        textArea("立项理由", text: $thesis)
                        textArea("失效条件", text: $invalidation)
                        textArea("最坏情况", text: $worstCase)
                        if let errorText = errorText {
                            Text(errorText)
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.up)
                        }
                        ThingsPrimaryButton(title: saving ? "保存中…" : "保存",
                                            disabled: saving) {
                            save()
                        }
                    }
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("改备注")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                        .foregroundColor(ThingsTheme.accent)
                }
            }
            .onAppear {
                thesis = plan.thesis
                invalidation = plan.invalidation
                worstCase = plan.worstCase
            }
        }
        .tint(ThingsTheme.accent)
        .preferredColorScheme(.light)
    }

    /// 3.4.0：统一的多行输入。样式只有 `ThingsTextArea` 一份，
    /// 这里保留同名包装只为不动上面的调用点。
    private func textArea(_ label: String, text: Binding<String>) -> some View {
        return ThingsTextArea(label: label, placeholder: "写点什么", text: text, minHeight: 76)
    }

    private func save() {
        saving = true
        errorText = nil
        let body = PlanPatchBody(
            symbol: nil, name: nil, market: nil, direction: nil, strategyID: nil,
            timeframe: nil, planEntry: nil, planStop: nil, planTargets: nil,
            planSize: nil, riskPct: nil, accountSize: nil, planBatches: nil,
            dayTrade: nil, thesis: thesis, invalidation: invalidation,
            worstCase: worstCase, psychScore: nil, mood: plan.mood,
            psychAnswers: plan.psychAnswers, checklistAnswers: plan.checklistAnswers
        )
        Task {
            do {
                _ = try await api.updatePlan(id: plan.id, body: body)
                await MainActor.run {
                    saving = false
                    onSaved()
                    presentationMode.wrappedValue.dismiss()
                }
            } catch {
                await MainActor.run {
                    saving = false
                    errorText = thingsErrorText(error)
                }
            }
        }
    }
}
