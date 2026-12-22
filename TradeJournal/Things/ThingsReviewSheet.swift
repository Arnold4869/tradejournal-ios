import SwiftUI

// MARK: - 复盘（真实写入 PUT /plans/{id}/review）

struct ThingsReviewSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    let api: APIClient
    let symbol: String
    let name: String
    let dayTrade: Bool
    let roundSeq: Int
    let planID: Int?
    let onSaved: () -> Void

    enum ReviewType: String, CaseIterable, Identifiable {
        case inRound, closeOut

        var id: String { return rawValue }

        var label: String {
            switch self {
            case .inRound: return "轮次内复盘"
            case .closeOut: return "轮次结案"
            }
        }

        var caption: String {
            switch self {
            case .inRound: return "这笔怎么走的"
            case .closeOut: return "这轮学到了什么"
            }
        }
    }

    @State private var type: ReviewType = .inRound
    @State private var lesson = ""
    @State private var executionNote = ""
    @State private var psychNote = ""
    @State private var rMultiple = ""
    @State private var closeResult = "win"
    @State private var emotion = "平静"
    @State private var saving = false
    @State private var errorText: String?
    @State private var detail: DossierColumnsResponse?
    @State private var activePlanID: Int?

    private let emotions = ["平静", "犹豫", "追涨", "焦虑"]
    private let results = ["win", "loss", "breakeven"]

    var body: some View {
        NavigationStack {
            ZStack {
                ThingsTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ThingsInfoRow(label: "标的", value: name.isEmpty ? symbol : name)
                        ThingsInfoRow(label: "标记", value: dayTrade ? "T+0" : "T+1")
                        ThingsInfoRow(label: "轮次", value: ThingsRoundFormat.two(roundSeq))

                        VStack(alignment: .leading, spacing: 6) {
                            Text("复盘类型")
                                .font(ThingsTheme.tinyFont())
                                .foregroundColor(ThingsTheme.secondary)
                            Picker("复盘类型", selection: $type) {
                                ForEach(ReviewType.allCases) { option in
                                    Text(option.label).tag(option)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            // 3.6.0：换复盘类型是选项切换，挂 select。
                            .onChange(of: type) { _ in Haptics.select() }
                        }

                        content

                        if let errorText = errorText {
                            Text(errorText)
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.up)
                        }

                        ThingsPrimaryButton(
                            title: saving ? "保存中…" : (type == .inRound ? "追加复盘" : "完成复盘"),
                            disabled: saving
                        ) {
                            save()
                        }
                        .padding(.top, 4)
                    }
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("复盘")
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
            .task {
                activePlanID = planID
                await loadDetail()
            }
        }
        .tint(ThingsTheme.accent)
        .preferredColorScheme(.light)
    }

    @ViewBuilder
    private var content: some View {
        if activePlanID == nil {
            noRoundBlock
        } else {
            switch type {
            case .inRound:
                inRoundContent
            case .closeOut:
                closeOutContent
            }
        }
    }

    private var noRoundBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            if symbol.isEmpty {
                Text("未选择档案")
                    .font(ThingsTheme.titleFont())
                    .foregroundColor(ThingsTheme.title)
                Text("请先从列表选择档案。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
            } else {
                Text("没有进行中的轮次")
                    .font(ThingsTheme.titleFont())
                    .foregroundColor(ThingsTheme.title)
                Text("暂无轮次，可为 \(symbol) 新建一轮计划。")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                Button("建计划") {
                    Haptics.commit()
                    Task { await createPlanForReview() }
                }
                .font(ThingsTheme.actionFont())
                .foregroundColor(ThingsTheme.accent)
            }
        }
    }

    // MARK: 轮次内复盘

    private var inRoundContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            ThingsSectionTitle(title: "轮次内复盘 · 过程观察")

            let logs = detail?.columns.observe.logs ?? []
            if logs.isEmpty {
                Text(ThingsTheme.dash)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
            } else {
                ForEach(Array(logs.enumerated()), id: \.offset) { _, log in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(ThingsColumnSummary.shortTime(log.at)) · 现价 \(TJFormat.price(log.price))")
                            .font(ThingsTheme.tinyFont())
                            .foregroundColor(ThingsTheme.secondary)
                        Text((log.note ?? "").isEmpty ? ThingsTheme.dash : (log.note ?? ""))
                            .font(ThingsTheme.smallFont())
                            .foregroundColor(ThingsTheme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(ThingsTheme.divider).frame(height: 1)
                    }
                }
            }

            Text("持仓期间只记过程，不结案。")
                .font(ThingsTheme.tinyFont())
                .foregroundColor(ThingsTheme.secondary)

            ThingsSectionTitle(title: "本次追加")
            inputBlock
        }
    }

    // MARK: 轮次结案

    private var closeOutContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            ThingsSectionTitle(title: "轮次结案")

            if let round = detail?.currentRound {
                ThingsInfoRow(label: "建仓",
                              value: "\(ThingsRoundFormat.shortDate(round.entryAt)) · \(TJFormat.qty(round.qty)) 股 · 名义 \(TJFormat.num(round.notional))")
                ThingsInfoRow(label: "平仓",
                              value: "\(ThingsRoundFormat.shortDate(round.closeAt)) · 持有 \(round.holdingDays.map { "\($0) 日" } ?? ThingsTheme.dash)")
                ThingsInfoRow(label: "盈亏",
                              value: "\(TJFormat.signedMoney(round.pnl)) · 止损 \(TJFormat.price(round.stop)) · 风险额 \(TJFormat.num(round.riskAmount))")
            } else {
                Text(ThingsTheme.dash)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
            }

            ThingsFieldBlock(label: "立项原文", value: detail?.columns.thesis.text ?? "")

            inputBlock

            VStack(alignment: .leading, spacing: 6) {
                Text("结案结果")
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.secondary)
                HStack(spacing: 14) {
                    ForEach(results, id: \.self) { item in
                        Button(resultLabel(item)) {
                            Haptics.select()
                            closeResult = item
                        }
                            .font(ThingsTheme.smallFont())
                            .foregroundColor(closeResult == item ? ThingsTheme.accent : ThingsTheme.secondary)
                    }
                }
            }

            // 3.4.0：R 倍数是会为负的数字，走按位编辑面板（含正负切换）。
            // 面板只写 `rMultiple` 这个草稿字符串，空串 = 留空，和原来一致。
            ThingsNumberRow(
                label: "R 倍数（可留空）",
                display: rMultiple.isEmpty ? "未填" : (Double(rMultiple).map { TJFormat.r($0) } ?? rMultiple),
                detail: "系统口径的 R 由服务端计算，此处填你的判断",
                editor: ThingsNumberRow.Editor(
                    title: "R 倍数",
                    style: .rMultiple,
                    initialText: rMultiple,
                    caption: "留空不记 R，可填负数。",
                    onSave: { value in
                        rMultiple = String(format: "%.2f", value)
                    }))

            VStack(alignment: .leading, spacing: 6) {
                Text("当时情绪")
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.secondary)
                HStack(spacing: 14) {
                    ForEach(emotions, id: \.self) { item in
                        Button(item) {
                            Haptics.select()
                            emotion = item
                        }
                            .font(ThingsTheme.smallFont())
                            .foregroundColor(emotion == item ? ThingsTheme.accent : ThingsTheme.secondary)
                    }
                }
            }
        }
    }

    private func resultLabel(_ value: String) -> String {
        switch value {
        case "win": return "盈利"
        case "loss": return "亏损"
        default: return "持平"
        }
    }

    private var inputBlock: some View {
        VStack(alignment: .leading, spacing: 12) {
            reviewField("执行记录", text: $executionNote)
            reviewField("心理记录", text: $psychNote)
            reviewField("复盘教训", text: $lesson)
        }
    }

    /// 3.4.0：统一的多行输入，样式只有 `ThingsTextArea` 一份。
    private func reviewField(_ label: String, text: Binding<String>) -> some View {
        return ThingsTextArea(label: label, placeholder: "可留空", text: text, minHeight: 60)
    }

    // MARK: 数据

    private func loadDetail() async {
        guard !symbol.isEmpty else { return }
        do {
            let response = try await api.dossierColumns(symbol: symbol)
            await MainActor.run {
                detail = response
                if activePlanID == nil {
                    let pid = response.currentRound?.planID ?? response.columns.thesis.planID
                    if pid > 0 { activePlanID = pid }
                }
                if let pnl = response.currentRound?.pnl {
                    closeResult = pnl >= 0 ? "win" : "loss"
                }
            }
        } catch {
            // 没有档案时保留空详情，由 noRoundBlock 引导先建计划。
        }
    }

    private func createPlanForReview() async {
        let body = PlanBody(
            symbol: symbol, name: name, market: ThingsMarket.normal(detail?.market ?? "stock"),
            direction: "long", strategyID: nil, timeframe: "1D",
            planEntry: "", planStop: nil, planTargets: [], planSize: "",
            riskPct: nil, accountSize: nil, planBatches: [], dayTrade: nil,
            thesis: "", invalidation: "", worstCase: "", psychScore: nil,
            mood: [], psychAnswers: [:], checklistAnswers: [:]
        )
        do {
            let created = try await api.createPlan(body)
            await MainActor.run {
                activePlanID = created.id
                Task { await loadDetail() }
            }
        } catch {
            await MainActor.run {
                errorText = thingsErrorText(error)
            }
        }
    }

    private func save() {
        guard let pid = activePlanID, pid > 0 else {
            errorText = "当前轮次未就绪，请先建计划"
            return
        }
        var r: Double? = nil
        if type == .closeOut && !rMultiple.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsed = TJFormat.parseNumber(rMultiple) else {
                errorText = "R 倍数不是有效数字"
                return
            }
            r = parsed
        }
        saving = true
        errorText = nil
        let emotionText = emotion.isEmpty ? "" : "情绪：\(emotion)"
        let psych = [psychNote, emotionText].filter { !$0.isEmpty }.joined(separator: " · ")
        let body = DossierReviewBody(
            result: type == .closeOut ? closeResult : "open",
            rMultiple: r,
            deviationTags: [],
            executionNote: executionNote,
            psychNote: psych,
            lesson: lesson,
            followedPlan: nil
        )
        Task {
            do {
                _ = try await api.saveDossierReview(planID: pid, body: body)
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
