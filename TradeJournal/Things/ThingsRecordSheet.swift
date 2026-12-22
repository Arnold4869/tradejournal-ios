import SwiftUI

// MARK: - 记成交（真实写入 plan trades）

struct ThingsRecordSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    let api: APIClient
    let symbol: String
    let name: String
    let dossierMarket: String
    let dayTrade: Bool
    let roundSeq: Int
    let planID: Int?
    let onSaved: () -> Void

    enum RecordKind: String, CaseIterable, Identifiable {
        case entry, add, reduce, close

        var id: String { return rawValue }

        var label: String {
            switch self {
            case .entry: return "建仓"
            case .add: return "加仓"
            case .reduce: return "减仓"
            case .close: return "平仓"
            }
        }

        var side: String {
            switch self {
            case .close, .reduce: return "sell"
            default: return "buy"
            }
        }
    }

    @State private var kind: RecordKind = .entry
    @State private var inputSymbol = ""
    @State private var inputName = ""
    @State private var market = "stock"
    @State private var qty = ""
    @State private var price = ""
    @State private var time = ""
    @State private var note = ""
    @State private var saving = false
    @State private var errorText: String?
    @State private var succeeded = false

    var body: some View {
        NavigationStack {
            ZStack {
                ThingsTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if planID == nil {
                            ThingsTextFieldRow(label: "标的 *", placeholder: "600519 / sz159985",
                                               text: $inputSymbol, keyboard: .asciiCapable)
                            ThingsTextFieldRow(label: "名称", placeholder: "标的名称（可留空）",
                                               text: $inputName)
                            VStack(alignment: .leading, spacing: 6) {
                                Text("市场")
                                    .font(ThingsTheme.tinyFont())
                                    .foregroundColor(ThingsTheme.secondary)
                                Picker("市场", selection: $market) {
                                    Text("A 股").tag("stock")
                                    Text("基金").tag("fund")
                                    Text("港股").tag("hk")
                                    Text("期货").tag("futures")
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                // 3.6.0：换市场是选项切换，挂 select。
                                .onChange(of: market) { _ in Haptics.select() }
                            }
                        } else {
                            ThingsInfoRow(label: "档案", value: name.isEmpty ? symbol : name)
                            ThingsInfoRow(label: "轮次", value: ThingsRoundFormat.two(roundSeq))
                            ThingsInfoRow(label: "标记", value: dayTrade ? "T+0" : "T+1")
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("类型")
                                .font(ThingsTheme.tinyFont())
                                .foregroundColor(ThingsTheme.secondary)
                            Picker("类型", selection: $kind) {
                                ForEach(RecordKind.allCases) { option in
                                    Text(option.label).tag(option)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .onChange(of: kind) { _ in Haptics.select() }
                        }

                        ThingsInfoRow(label: "方向", value: kind.side == "buy" ? "买入" : "卖出")

                        // 3.4.0：数量和价格是这笔成交最要紧的两个数字，
                        // 走按位编辑面板（大字号、点哪一位改哪一位），
                        // 不再用 13pt 的 TextField。
                        ThingsNumberRow(
                            label: "数量 *",
                            display: qty.isEmpty ? "未填" : qty,
                            detail: TJFormat.qtyUnit(market: market, symbol: inputSymbol),
                            editor: ThingsNumberRow.Editor(
                                title: "数量",
                                style: .quantity,
                                initialText: qty,
                                caption: "填多少\(TJFormat.qtyUnit(market: market, symbol: inputSymbol))",
                                onSave: { value in
                                    qty = TJFormat.inputText(value)
                                }))

                        ThingsNumberRow(
                            label: "价格 *",
                            display: price.isEmpty ? "未填" : price,
                            editor: ThingsNumberRow.Editor(
                                title: "价格",
                                style: .price,
                                initialText: price,
                                caption: "成交价",
                                onSave: { value in
                                    price = TJFormat.inputText(value)
                                }))
                        ThingsTextFieldRow(label: "时间", placeholder: "2026-12-22T09:42", text: $time)
                        ThingsTextFieldRow(label: "备注", placeholder: "—", text: $note)

                        if let errorText = errorText {
                            Text(errorText)
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.up)
                        }

                        Text("留空取当前时间；没有进行中的轮次会自动新建一轮。")
                            .font(ThingsTheme.tinyFont())
                            .foregroundColor(ThingsTheme.secondary)

                        if !succeeded {
                            ThingsPrimaryButton(title: saving ? "保存中…" : "保存成交",
                                                disabled: saving) {
                                save()
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("记成交")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        Haptics.select()
                        dismiss()
                    }
                    .foregroundColor(ThingsTheme.accent)
                }
            }
            .onAppear {
                if planID == nil && !symbol.isEmpty && inputSymbol.isEmpty {
                    inputSymbol = symbol
                    if !name.isEmpty { inputName = name }
                    if !dossierMarket.isEmpty { market = ThingsMarket.normal(dossierMarket) }
                }
                loadDraft()
            }
            .onDisappear {
                if !succeeded { saveDraft() }
            }
        }
        .tint(ThingsTheme.accent)
        .preferredColorScheme(.light)
    }

    private func save() {
        errorText = nil
        guard let q = TJFormat.parseNumber(qty), q > 0 else {
            errorText = "请填写大于 0 的数量"
            return
        }
        guard let p = TJFormat.parseNumber(price), p > 0 else {
            errorText = "请填写大于 0 的价格"
            return
        }
        let tradedAt = time.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tradedAt.isEmpty && TJDate.parse(tradedAt) == nil {
            errorText = "时间格式无法识别，请用 2026-12-22T09:42 这种格式"
            return
        }
        let sym = planID == nil ? inputSymbol.trimmingCharacters(in: .whitespacesAndNewlines) : symbol
        guard !sym.isEmpty else {
            errorText = "请填写标的代码"
            return
        }
        saving = true
        let body = TradeBody(
            side: kind.side, qty: q, price: p, fee: 0,
            tradedAt: tradedAt.isEmpty ? TJDate.minute(Date()) : tradedAt,
            note: note
        )
        Task {
            do {
                var targetPlanID = planID
                if targetPlanID == nil {
                    let planBody = PlanBody(
                        symbol: sym, name: inputName, market: ThingsMarket.normal(market),
                        direction: "long", strategyID: nil, timeframe: "1D",
                        planEntry: "", planStop: nil, planTargets: [], planSize: "",
                        riskPct: nil, accountSize: nil, planBatches: [], dayTrade: nil,
                        thesis: "", invalidation: "", worstCase: "", psychScore: nil,
                        mood: [], psychAnswers: [:], checklistAnswers: [:]
                    )
                    let created = try await api.createPlan(planBody)
                    targetPlanID = created.id
                }
                guard let pid = targetPlanID else {
                    throw APIError.encoding("未能确定所属轮次")
                }
                _ = try await api.addTrade(planID: pid, body: body)
                await MainActor.run {
                    saving = false
                    succeeded = true
                    clearDraft()
                    onSaved()
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    saving = false
                    errorText = thingsErrorText(error)
                }
            }
        }
    }

    private var draftKey: String { return "tj.dossier.draft.\(symbol)" }

    private func loadDraft() {
        time = TJDate.minute(Date())
        guard let raw = UserDefaults.standard.string(forKey: draftKey) else { return }
        let parts = raw.components(separatedBy: "|")
        if parts.count >= 5 {
            qty = parts[0]
            price = parts[1]
            time = parts[2].isEmpty ? TJDate.minute(Date()) : parts[2]
            note = parts[3]
            kind = RecordKind(rawValue: parts[4]) ?? .entry
        }
    }

    private func saveDraft() {
        let raw = [qty, price, time, note, kind.rawValue].joined(separator: "|")
        UserDefaults.standard.set(raw, forKey: draftKey)
    }

    private func clearDraft() {
        UserDefaults.standard.removeObject(forKey: draftKey)
    }

    private func dismiss() {
        presentationMode.wrappedValue.dismiss()
    }
}
