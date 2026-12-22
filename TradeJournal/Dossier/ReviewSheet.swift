import SwiftUI

// MARK: - 复盘（H7）
//
// 两类入口必须分清：
//   A 轮次内复盘 —— 这笔怎么走的，只记过程，不结案（result=open），可追加多条观察
//   B 轮次结案   —— 这轮学到了什么，一次性，选真实结果并写 R（result=win/loss/breakeven）
//
// 3.0.1 及之前把「过程记录 / 建仓平仓数字 / 立项原文」写死在界面上，
// 且结案固定提交 result=win；本版全部从 /dossiers/{symbol}/columns 读取真实数据。

struct ReviewSheet: View {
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
    @State private var errorItem: DossierAlert?
    @State private var detail: DossierColumnsResponse?
    @State private var activePlanID: Int?

    private let emotions = ["平静", "犹豫", "追涨", "焦虑"]
    private let results = ["win", "loss", "breakeven"]

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                header
                entrySwitch
                ScrollView {
                    content
                }
                DossierPrimaryButton(
                    title: saving ? "保存中…" : (type == .inRound ? "追加复盘" : "完成复盘"),
                    disabled: saving
                ) { save() }
                .padding(.bottom, 20)
            }
            .background(DossierTheme.paper)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                        .foregroundColor(DossierTheme.accent)
                }
            }
            .alert(item: $errorItem) { item in
                Alert(title: Text("复盘"), message: Text(item.id))
            }
            .task {
                activePlanID = planID
                await loadDetail()
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("REVIEW · \(symbol)")
                .font(DossierTheme.kicker())
                .foregroundColor(DossierTheme.faint)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("复盘")
                    .font(DossierTheme.title())
                    .foregroundColor(DossierTheme.ink)
                HStack(spacing: 5) {
                    Text(name)
                        .font(.system(size: 15, design: .serif))
                        .foregroundColor(DossierTheme.ink)
                    DossierMarketBadge(dayTrade: dayTrade)
                }
            }
            .padding(.top, 5)
            Text("轮次内复盘：这笔怎么走的 / 轮次结案：这轮学到了什么")
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink2)
                .padding(.top, 7)
                .padding(.bottom, 11)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .overlay(alignment: .bottom) { DossierTheme.ink.frame(height: 1.5) }
    }

    private var entrySwitch: some View {
        HStack(spacing: 10) {
            ForEach(ReviewType.allCases) { option in
                Button {
                    type = option
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(option.label)
                            .font(DossierTheme.body())
                            .foregroundColor(type == option ? DossierTheme.accent : DossierTheme.faint)
                        Text(option.caption)
                            .font(DossierTheme.bodySmall())
                            .foregroundColor(DossierTheme.ink2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 9)
                    .overlay(alignment: .bottom) {
                        if type == option { DossierTheme.accent.frame(height: 2) }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .overlay(alignment: .bottom) { DossierTheme.line.frame(height: 1) }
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
                // 没有选中档案时复盘无从谈起：不给一个残缺的「为 新建一轮计划」。
                DossierSectionTitle(title: "当前没有选中档案", note: "先回主屏选档案")
                Text("复盘写在某一轮轮次上。请回到主屏，用档案脊选中一份档案，再从右上菜单进复盘。")
                    .font(DossierTheme.bodySmall())
                    .foregroundColor(DossierTheme.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
            } else {
                DossierSectionTitle(title: "当前没有进行中的轮次", note: "先建计划再复盘")
                Text("还没有可复盘的轮次，点下方按钮为 \(symbol) 新建一轮计划。")
                    .font(DossierTheme.bodySmall())
                    .foregroundColor(DossierTheme.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                Button("建计划") {
                    Task { await createPlanForReview() }
                }
                .font(DossierTheme.body())
                .foregroundColor(DossierTheme.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: A 轮次内复盘

    private var inRoundContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            DossierSectionTitle(
                title: "轮次内复盘",
                note: "轮次 \(DossierPager.two(roundSeq)) · 过程观察"
            )

            let logs = detail?.columns.observe.logs ?? []
            if logs.isEmpty {
                Text(DossierTheme.dash)
                    .font(DossierTheme.number(12))
                    .foregroundColor(DossierTheme.faint)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(Array(logs.enumerated()), id: \.offset) { _, log in
                    processNote(
                        date: ColumnList.shortTime(log.at),
                        price: log.price,
                        text: (log.note ?? "").isEmpty ? DossierTheme.dash : (log.note ?? "")
                    )
                }
                .padding(.horizontal, 20)
            }

            Text("持仓期间只记过程，不结案；观察记录来自该标的真实观察日志。")
                .font(DossierTheme.number(9))
                .foregroundColor(DossierTheme.faint)
                .padding(.horizontal, 20)
                .padding(.top, 5)

            DossierSectionTitle(title: "本次追加", note: "过程记录")
            inputBlock
        }
    }

    private func processNote(date: String, price: Double?, text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(date) · 现价 \(TJFormat.price(price))")
                .font(DossierTheme.number(9))
                .foregroundColor(DossierTheme.faint)
            Text(text)
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { DossierTheme.line.frame(height: 1) }
    }

    // MARK: B 轮次结案

    private var closeOutContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            DossierSectionTitle(title: "轮次结案", note: "平仓完成后一次性")

            VStack(alignment: .leading, spacing: 4) {
                if let round = detail?.currentRound {
                    Text("建仓 \(RoundTable.shortDate(round.entryAt)) · \(TJFormat.qty(round.qty)) 股 · 名义 \(TJFormat.num(round.notional))")
                    Text("平仓 \(RoundTable.shortDate(round.closeAt)) · 持有 \(round.holdingDays.map { "\($0) 日" } ?? DossierTheme.dash)")
                    Text("盈亏 \(TJFormat.signedMoney(round.pnl)) · 止损 \(TJFormat.price(round.stop)) · 风险额 \(TJFormat.num(round.riskAmount))")
                } else {
                    Text(DossierTheme.dash)
                }
            }
            .font(DossierTheme.bodySmall())
            .foregroundColor(DossierTheme.ink2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)

            DossierSectionTitle(title: "栏目 01 立项原文", note: "结案时并列显示")
            let thesis = detail?.columns.thesis.text ?? ""
            Text(thesis.isEmpty ? DossierTheme.dash : thesis)
                .font(DossierTheme.bodySmall())
                .foregroundColor(thesis.isEmpty ? DossierTheme.faint : DossierTheme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)

            DossierSectionTitle(title: "栏目 06 教训", note: "结案正文")
            inputBlock

            DossierSectionTitle(title: "结案结果", note: "决定计划状态")
            HStack(spacing: 14) {
                ForEach(results, id: \.self) { item in
                    Button(resultLabel(item)) { closeResult = item }
                        .font(DossierTheme.bodySmall())
                        .foregroundColor(closeResult == item ? DossierTheme.accent : DossierTheme.faint)
                }
            }
            .padding(.horizontal, 20)

            DossierSectionTitle(title: "R 倍数（可留空）", note: "写入复盘")
            TextField("例如 1.5", text: $rMultiple)
                .font(DossierTheme.number(12))
                .keyboardType(.decimalPad)
                .padding(.horizontal, 20)

            DossierSectionTitle(title: "当时情绪", note: "计入心理记录")
            HStack(spacing: 14) {
                ForEach(emotions, id: \.self) { item in
                    Button(item) { emotion = item }
                        .font(DossierTheme.bodySmall())
                        .foregroundColor(emotion == item ? DossierTheme.accent : DossierTheme.faint)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 14)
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
        VStack(alignment: .leading, spacing: 8) {
            reviewField("执行记录", text: $executionNote)
            reviewField("心理记录", text: $psychNote)
            reviewField("复盘教训", text: $lesson)
        }
        .padding(.horizontal, 20)
    }

    private func reviewField(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(DossierTheme.label())
                .foregroundColor(DossierTheme.faint)
            TextEditor(text: text)
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink)
                .frame(minHeight: 56)
                .overlay(Rectangle().stroke(DossierTheme.line, lineWidth: 1))
        }
    }

    // MARK: 数据加载与保存

    private func loadDetail() async {
        guard !symbol.isEmpty else { return }
        do {
            let response = try await api.dossierColumns(symbol: symbol)
            await MainActor.run {
                detail = response
                if activePlanID == nil {
                    activePlanID = response.currentRound?.planID ?? response.columns.thesis.planID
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
            symbol: symbol, name: name, market: detail?.market ?? "stock", direction: "long",
            strategyID: nil, timeframe: "1D", planEntry: "", planStop: nil,
            planTargets: [], planSize: "", riskPct: nil, accountSize: nil,
            planBatches: [], dayTrade: nil,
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
                errorItem = .message((error as? APIError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }

    private func save() {
        guard let pid = activePlanID, pid > 0 else {
            errorItem = .message("当前轮次未就绪，请先建计划")
            return
        }
        var r: Double? = nil
        if type == .closeOut && !rMultiple.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsed = TJFormat.parseNumber(rMultiple) else {
                errorItem = .message("R 倍数不是有效数字")
                return
            }
            r = parsed
        }
        saving = true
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
                    errorItem = .message((error as? APIError)?.errorDescription ?? error.localizedDescription)
                }
            }
        }
    }
}
