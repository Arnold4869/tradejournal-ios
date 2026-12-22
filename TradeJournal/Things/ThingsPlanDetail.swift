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
                                Haptics.tap()
                                Task { await load() }
                            }
                            .font(ThingsTheme.actionFont())
                            .foregroundColor(ThingsTheme.accent)
                        }
                        .padding(.horizontal, ThingsMetric.hPad)
                        .padding(.top, 28)
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("计划")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("编辑") {
                    Haptics.tap()
                    showEdit = true
                }
                .font(ThingsTheme.actionFont())
                .foregroundColor(ThingsTheme.accent)
            }
        }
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
                        dossierMarket: plan.market, dayTrade: plan.dayTrade,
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
                        dayTrade: plan.dayTrade, roundSeq: currentRoundSeq,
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
                        .font(ThingsTheme.heroFont())
                        .foregroundColor(ThingsTheme.title)
                    ThingsMarketBadge(dayTrade: plan.dayTrade)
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

            // 3.5.0：信息区大幅精简。老板：「状态有点多余，方向有点多余，
            // 关注度这个有点多余，区间多余……没有设置或空的话你就不要显示。」
            // 状态已经在标题下面那行小字里（symbol 旁边），这里不再重复；
            // 方向/周期/风险比例属于「设置项」，没填就不出现。
            // 每条都用 `if` 兜住空值：`ThingsInfoRow` 自己不判空。
            if !plan.strategyName.isEmpty {
                ThingsInfoRow(label: "策略", value: plan.strategyName)
            }
            if !plan.planEntry.isEmpty {
                ThingsInfoRow(label: "建仓区间", value: plan.planEntry)
            }
            if let stop = plan.planStop, stop > 0 {
                ThingsInfoRow(label: "止损", value: TJFormat.price(stop))
            }
            if !plan.planTargets.isEmpty {
                ThingsInfoRow(label: "目标", value: targetsText(plan))
            }
            if plan.size.ok {
                ThingsInfoRow(label: "仓位", value: sizeText(plan))
            }
            if plan.pnl.hasTrades {
                ThingsInfoRow(label: "累计盈亏",
                              value: TJFormat.signedMoney(plan.pnl.totalPnl),
                              valueColor: ThingsTheme.pnlColor(plan.pnl.totalPnl))
            }
            if plan.pnl.hasR {
                ThingsInfoRow(label: "平均 R",
                              value: TJFormat.r(plan.pnl.rMultiple),
                              valueColor: ThingsTheme.pnlColor(plan.pnl.rMultiple))
            }
            if plan.pnl.hasTrades && plan.pnl.openQty > 0 {
                ThingsInfoRow(label: "持仓",
                              value: "\(TJFormat.qty(plan.pnl.openQty)) 股 · 成本 \(TJFormat.price(plan.pnl.avgCost))")
            }

            // 3.4.0：详情页带 K 线。用 `ThingsKLineBlock`（内部复用 KLineChart），
            // 不是旧 `KLineCard`——那个读旧 Theme 的暖灰底，和白底风格冲突。
            // 3.5.0：去掉 caption（「T+0 标的，当日可平」那类说明文字）。
            ThingsKLineBlock(api: api,
                             symbol: plan.symbol,
                             name: plan.thingsTitle,
                             market: plan.market)
            ThingsSectionTitle(title: "立项")
            ThingsFieldBlock(label: "立项理由", value: plan.thesis)
                .padding(.horizontal, ThingsMetric.hPad)
            ThingsFieldBlock(label: "失效条件", value: plan.invalidation)
                .padding(.horizontal, ThingsMetric.hPad)
                .padding(.top, 8)
            ThingsFieldBlock(label: "最坏情况", value: plan.worstCase)
                .padding(.horizontal, ThingsMetric.hPad)
                .padding(.top, 8)

            // 3.6.0：这里原来有「改备注 + 改状态」两个入口，其中「改备注」和
            // 导航栏的「编辑」打开的是同一张 `ThingsPlanEditSheet`——
            // 同一件事两个入口，正是老板说的「让人犹豫」。
            // 导航栏那个更顺手（在顶上看得到，不用滚到底），保留；
            // 正文这处删掉「改备注」，只留「改状态」。
            HStack(spacing: 18) {
                // 3.6.0：菜单项自己也要震一次——原来只在 `setStatus()` 里挂了
                // 一次 `commit()`，那已经是请求发出之后的提交反馈；
                // 菜单被选中这一刻如果不动，手感就是「点了没反应」。
                // 这里挂 `select()`（选中一个状态），`setStatus()` 的
                // `commit()` 保留为提交确认，两者语义不重复。
                Menu(working ? "处理中…" : "改状态") {
                    Button("等信号") {
                        Haptics.select()
                        setStatus("planned")
                    }
                    Button("持仓中") {
                        Haptics.select()
                        setStatus("entered")
                    }
                    Button("已平仓") {
                        Haptics.select()
                        setStatus("closed")
                    }
                    Button("已复盘") {
                        Haptics.select()
                        setStatus("reviewed")
                    }
                    Button("已取消") {
                        Haptics.select()
                        setStatus("cancelled")
                    }
                }
                .disabled(working)
                .font(ThingsTheme.actionFont())
                .foregroundColor(ThingsTheme.accent)
                Spacer(minLength: 0)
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
                    dayTrade: plan.dayTrade, roundSeq: currentRoundSeq,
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
        // 3.6.0：改状态是提交动作，震一下确认收到了。
        Haptics.commit()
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

// MARK: - 编辑计划（3.5.0）
//
// 3.4.0 这里叫「改备注」，只改立项/失效/最坏情况三段文字。老板 3.5.0：
// 「现在已经有的这些关注的或者说计划的，你进去之后没有编辑的选项，没法编辑。」
// 所以扩成一张真正的编辑表：名称、方向、周期、建仓区间、止损、理由、
// 失效条件、最坏情况。提交 `PATCH /plans/{id}`（`APIClient.updatePlan`）。
//
// 刻意**不**在编辑表里放：symbol / market（换了就等于另一笔计划，服务端
// 也不支持改）、成交与复盘（各有自己的入口）、T+0（标的固有属性，只读）。
// 这些字段在 `PlanPatchBody` 里传 nil，服务端按「别动这一列」处理。

struct ThingsPlanEditSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    let api: APIClient
    let plan: Plan
    let onSaved: () -> Void

    @State private var name = ""
    @State private var direction = "long"
    @State private var timeframe = ""
    @State private var entryText = ""
    @State private var stopText = ""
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
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(plan.thingsTitle)
                                .font(ThingsTheme.titleFont())
                                .foregroundColor(ThingsTheme.title)
                            ThingsDayTradeMark(dayTrade: plan.dayTrade)
                            Text(plan.symbol)
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.secondary)
                        }

                        ThingsTextFieldRow(label: "名称", placeholder: "标的名称（可留空）",
                                           text: $name)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("方向")
                                .font(ThingsTheme.tinyFont())
                                .foregroundColor(ThingsTheme.secondary)
                            Picker("方向", selection: $direction) {
                                Text("做多").tag("long")
                                Text("做空").tag("short")
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            // 3.6.0：换方向是选项切换，挂 select。
                            .onChange(of: direction) { _ in Haptics.select() }
                        }

                        ThingsTextFieldRow(label: "周期", placeholder: "1D",
                                           text: $timeframe, keyboard: .asciiCapable)
                        ThingsTextFieldRow(label: "建仓区间", placeholder: "如 3.80 – 3.95",
                                           text: $entryText)
                        ThingsTextFieldRow(label: "止损", placeholder: "可留空",
                                           text: $stopText, keyboard: .decimalPad)

                        ThingsTextArea(label: "立项理由", placeholder: "这笔要做的是什么",
                                       text: $thesis, minHeight: 90)
                        ThingsTextArea(label: "失效条件", placeholder: "什么情况下不做了",
                                       text: $invalidation, minHeight: 70)
                        ThingsTextArea(label: "最坏情况", placeholder: "最多亏多少",
                                       text: $worstCase, minHeight: 70)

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
            .navigationTitle("编辑计划")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        Haptics.select()
                        presentationMode.wrappedValue.dismiss()
                    }
                    .foregroundColor(ThingsTheme.accent)
                }
            }
            .onAppear {
                name = plan.name
                direction = plan.direction
                timeframe = plan.timeframe
                entryText = plan.planEntry
                stopText = plan.planStop.map { TJFormat.inputText($0) } ?? ""
                thesis = plan.thesis
                invalidation = plan.invalidation
                worstCase = plan.worstCase
            }
        }
        .tint(ThingsTheme.accent)
        .preferredColorScheme(.light)
    }

    private func save() {
        saving = true
        errorText = nil
        let body = PlanPatchBody(
            symbol: nil,
            name: name,
            market: nil,
            direction: direction,
            strategyID: nil,
            timeframe: timeframe,
            planEntry: entryText,
            // 留空 = 不改（PATCH 里 nil 表示别动；服务端也无法通过 PATCH 清空列）。
            planStop: TJFormat.parseOptional(stopText),
            planTargets: nil,
            planSize: nil,
            riskPct: nil,
            accountSize: nil,
            planBatches: nil,
            dayTrade: nil,
            thesis: thesis,
            invalidation: invalidation,
            worstCase: worstCase,
            psychScore: nil,
            mood: plan.mood,
            psychAnswers: plan.psychAnswers,
            checklistAnswers: plan.checklistAnswers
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
