import SwiftUI

// MARK: - 空态「建关注 / 建计划」真实入口
//
// 3.0.1 及之前这两个按钮只弹「待接入」提示；这里直接落库：
// 建关注 -> POST /api/v1/watches，建计划 -> POST /api/v1/plans。
// 建完回调刷新档案列表，用户立刻看到新档案（建关注本身不生成档案，
// 但关注会出现在服务端 watchlist，且观察栏能直接记日志）。

struct DossierCreateSheet: View {
    enum Mode: Identifiable {
        case watch
        case plan

        var id: String {
            switch self {
            case .watch: return "watch"
            case .plan: return "plan"
            }
        }
    }

    @Environment(\.presentationMode) private var presentationMode

    let mode: Mode
    let api: APIClient
    let onCreated: () -> Void

    @State private var symbol = ""
    @State private var name = ""
    @State private var market = "stock"
    @State private var direction = "long"
    @State private var thesis = ""
    @State private var suggestions: [SymbolHit] = []
    @State private var saving = false
    @State private var errorText: String?

    private var title: String {
        switch mode {
        case .watch: return "建关注"
        case .plan: return "建计划"
        }
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("ARCHIVE · \(title)")
                        .font(DossierTheme.kicker())
                        .foregroundColor(DossierTheme.faint)
                    Text(title)
                        .font(DossierTheme.title())
                        .foregroundColor(DossierTheme.ink)
                        .padding(.top, 5)
                    Text("标的会写入服务端，保存后可继续记成交、观察与复盘。")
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

                VStack(spacing: 0) {
                    field("代码 *") {
                        TextField("600519 / sz159985 / 00700", text: $symbol)
                            .font(DossierTheme.number(13))
                            .autocapitalization(.allCharacters)
                            .disableAutocorrection(true)
                            .onChange(of: symbol) { newValue in
                                Task { await search(newValue) }
                            }
                    }
                    if !suggestions.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(suggestions) { hit in
                                Button {
                                    symbol = hit.symbol
                                    if !hit.name.isEmpty { name = hit.name }
                                    market = hit.market
                                    suggestions = []
                                } label: {
                                    HStack {
                                        Text(hit.symbol).font(DossierTheme.number(11))
                                        Text(hit.name).font(DossierTheme.bodySmall())
                                        Spacer(minLength: 6)
                                        Text(hit.venueLabel).font(DossierTheme.number(9))
                                    }
                                    .foregroundColor(DossierTheme.ink)
                                    .padding(.vertical, 8)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                        .overlay(alignment: .bottom) { DossierTheme.line.frame(height: 1) }
                    }
                    field("名称") {
                        TextField("标的名称（可留空）", text: $name)
                            .font(DossierTheme.bodySmall())
                    }
                    field("市场") {
                        Picker("市场", selection: $market) {
                            Text("A 股").tag("stock")
                            Text("基金").tag("fund")
                            Text("港股").tag("hk")
                            Text("期货").tag("futures")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    field("方向") {
                        Picker("方向", selection: $direction) {
                            Text("做多").tag("long")
                            Text("做空").tag("short")
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    field(mode == .watch ? "关注理由" : "立项原文") {
                        TextEditor(text: $thesis)
                            .font(DossierTheme.bodySmall())
                            .frame(minHeight: 90)
                            .overlay(Rectangle().stroke(DossierTheme.line, lineWidth: 1))
                    }
                }
                .padding(.horizontal, 20)

                if let errorText = errorText {
                    Text(errorText)
                        .font(DossierTheme.bodySmall())
                        .foregroundColor(DossierTheme.up)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                }

                DossierPrimaryButton(
                    title: saving ? "保存中…" : "保存\(title)",
                    disabled: saving
                ) { save() }
                .padding(.top, 20)
                .padding(.bottom, 24)
            }
            .background(DossierTheme.paper)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                        .foregroundColor(DossierTheme.accent)
                }
            }
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder value: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(DossierTheme.label())
                .foregroundColor(DossierTheme.faint)
            value()
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { DossierTheme.line.frame(height: 1) }
    }

    private func search(_ keyword: String) async {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            suggestions = []
            return
        }
        do {
            let hits = try await api.searchSymbols(trimmed)
            await MainActor.run { suggestions = Array(hits.prefix(6)) }
        } catch {
            await MainActor.run { suggestions = [] }
        }
    }

    private func save() {
        let sym = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sym.isEmpty else {
            errorText = "请先填写标的代码"
            return
        }
        saving = true
        errorText = nil
        Task {
            do {
                switch mode {
                case .watch:
                    let body = WatchBody(
                        symbol: sym, name: name, market: market, direction: direction,
                        thesis: thesis, watchLow: nil, watchHigh: nil,
                        triggerCondition: "", priority: 1, notes: "",
                        strategyID: nil, riskPct: DossierRules.riskPct, dayTrade: false
                    )
                    _ = try await api.createWatch(body)
                case .plan:
                    let body = PlanBody(
                        symbol: sym, name: name, market: market, direction: direction,
                        strategyID: nil, timeframe: "1D", planEntry: "", planStop: nil,
                        planTargets: [], planSize: "", riskPct: DossierRules.riskPct, accountSize: nil,
                        planBatches: [], dayTrade: nil,
                        thesis: thesis, invalidation: "", worstCase: "", psychScore: nil,
                        mood: [], psychAnswers: [:], checklistAnswers: [:]
                    )
                    _ = try await api.createPlan(body)
                }
                await MainActor.run {
                    saving = false
                    onCreated()
                    presentationMode.wrappedValue.dismiss()
                }
            } catch {
                await MainActor.run {
                    saving = false
                    errorText = (error as? APIError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }
}
