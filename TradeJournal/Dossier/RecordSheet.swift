import SwiftUI

// MARK: - 记成交（H5 / H6）
//
// 成交直接写入服务端对应 plan 的 trades，再由档案六栏聚合出来。
// 3.0.1 及之前：草稿预填假数据（100 / 1492.00 / 12-21 09:42）、带「状态自检」
// 假状态菜单、无当前轮次时只进失败态；本版全部改成真实输入与真实落库。
// 当前没有进行中轮次时（含空态），先建一轮 plan 再记这笔成交。

struct RecordSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    let api: APIClient
    let symbol: String
    let name: String
    /// 当前档案的市场值，只用来给未绑定轮次时的表单预填；真正的可编辑
    /// 状态是下面的 @State market。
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
        NavigationView {
            VStack(spacing: 0) {
                header
                segmented
                ScrollView {
                    form
                    if let errorText = errorText {
                        Text(errorText)
                            .font(DossierTheme.bodySmall())
                            .foregroundColor(DossierTheme.up)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                            .padding(.top, 10)
                    }
                    hint
                }
                if !succeeded {
                    DossierPrimaryButton(
                        title: saving ? "保存中…" : "保存成交",
                        disabled: saving
                    ) { save() }
                    .padding(.bottom, 20)
                }
            }
            .background(DossierTheme.paper)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundColor(DossierTheme.accent)
                }
            }
            .onAppear {
                // 没有进行中轮次但已经选中了一份档案时，标的/名称/市场直接
                // 从当前档案带过来，不让用户对着一份档案再手输一遍代码。
                if planID == nil && !symbol.isEmpty && inputSymbol.isEmpty {
                    inputSymbol = symbol
                    if !name.isEmpty { inputName = name }
                    if !dossierMarket.isEmpty { market = Self.normalMarket(dossierMarket) }
                }
                loadDraft()
            }
            .onDisappear {
                if !succeeded { saveDraft() }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("ARCHIVE · RECORD")
                .font(DossierTheme.kicker())
                .foregroundColor(DossierTheme.faint)
            Text("记成交")
                .font(DossierTheme.title())
                .foregroundColor(DossierTheme.ink)
                .padding(.top, 5)
            Text("成交写入服务端，档案栏目与轮次由服务端聚合更新。")
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink2)
                .padding(.top, 7)
                .padding(.bottom, 11)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .overlay(alignment: .bottom) {
            DossierTheme.ink.frame(height: 1.5)
        }
    }

    private var segmented: some View {
        HStack(spacing: 18) {
            ForEach(RecordKind.allCases) { option in
                Button {
                    kind = option
                    errorText = nil
                } label: {
                    Text(option.label)
                        .font(DossierTheme.body())
                        .foregroundColor(kind == option ? DossierTheme.accent : DossierTheme.faint)
                        .overlay(alignment: .bottom) {
                            if kind == option {
                                DossierTheme.accent.frame(height: 2).offset(y: 6)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { DossierTheme.line.frame(height: 1) }
    }

    private var form: some View {
        VStack(spacing: 0) {
            if planID == nil {
                fieldRow("标的 *") {
                    TextField("600519 / sz159985", text: $inputSymbol)
                        .font(DossierTheme.number(13))
                        .autocapitalization(.allCharacters)
                        .disableAutocorrection(true)
                }
                fieldRow("名称") {
                    TextField("标的名称（可留空）", text: $inputName)
                        .font(DossierTheme.bodySmall())
                }
                fieldRow("市场") {
                    Picker("市场", selection: $market) {
                        Text("A 股").tag("stock")
                        Text("基金").tag("fund")
                        Text("港股").tag("hk")
                        Text("期货").tag("futures")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            } else {
                fieldRow("档案") {
                    HStack(spacing: 5) {
                        Text(name.isEmpty ? symbol : name)
                            .font(.system(size: 13))
                            .foregroundColor(DossierTheme.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        DossierMarketBadge(dayTrade: dayTrade)
                    }
                }
                fieldRow("轮次") {
                    Text(DossierPager.two(roundSeq))
                        .font(DossierTheme.number(14))
                        .foregroundColor(DossierTheme.ink)
                }
            }

            fieldRow("方向") {
                Text(kind.side == "buy" ? "买入" : "卖出")
                    .font(.system(size: 14))
                    .foregroundColor(DossierTheme.ink)
            }
            fieldRow("数量 *") {
                HStack(spacing: 6) {
                    TextField("0", text: $qty)
                        .font(DossierTheme.number(14))
                        .foregroundColor(DossierTheme.ink)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                    Text("股")
                        .font(DossierTheme.bodySmall())
                        .foregroundColor(DossierTheme.faint)
                        .fixedSize()
                }
            }
            fieldRow("价格 *") {
                TextField("0", text: $price)
                    .font(DossierTheme.number(14))
                    .foregroundColor(DossierTheme.ink)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
            }
            fieldRow("时间") {
                TextField("2026-12-22T09:42", text: $time)
                    .font(DossierTheme.number(12))
                    .foregroundColor(DossierTheme.ink)
                    .keyboardType(.default)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
            fieldRow("备注") {
                TextField("—", text: $note)
                    .font(DossierTheme.bodySmall())
                    .foregroundColor(DossierTheme.ink)
            }
        }
        .padding(.horizontal, 20)
    }

    private func fieldRow<Content: View>(_ label: String,
                                         @ViewBuilder value: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(DossierTheme.label())
                .foregroundColor(DossierTheme.faint)
                .frame(width: 66, alignment: .leading)
            value()
            Spacer(minLength: 0)
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { DossierTheme.line.frame(height: 1) }
    }

    private var hint: some View {
        Text("时间格式 2026-12-22T09:42、2026-12-22 或留空取当前时间；无进行中轮次时会自动新建一轮计划。")
            .font(DossierTheme.number(9))
            .foregroundColor(DossierTheme.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 12)
    }

    // MARK: 动作与草稿

    /// 服务端只认 stock/fund/hk/futures 这几种市场值；档案头的 market 可能
    /// 是别的口径，带不进来就退回 stock，不让 Picker 落在非法值上。
    static func normalMarket(_ value: String) -> String {
        switch value {
        case "stock", "fund", "hk", "futures": return value
        default: return "stock"
        }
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
                        symbol: sym, name: inputName, market: market, direction: "long",
                        strategyID: nil, timeframe: "1D", planEntry: "", planStop: nil,
                        planTargets: [], planSize: "", riskPct: nil, accountSize: nil,
                        planBatches: [], dayTrade: nil,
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
                    errorText = (error as? APIError)?.errorDescription ?? error.localizedDescription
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
