import SwiftUI

// MARK: - 新建关注 / 计划（真实落库）

struct ThingsCreateSheet: View {
    enum Mode: String, Identifiable {
        case watch
        case plan

        var id: String { return rawValue }

        var title: String {
            switch self {
            case .watch: return "新建关注"
            case .plan: return "新建计划"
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
    /// 策略清单（`GET /api/v1/templates`）。加载失败时为空，界面上只剩「不引用」。
    @State private var strategies: [StrategyTemplate] = []
    /// 选中的策略 id。nil = 不引用策略（服务端 `plans.strategy_id` 为空）。
    @State private var strategyID: Int?
    @State private var strategiesLoaded = false

    var body: some View {
        NavigationStack {
            ZStack {
                ThingsTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(mode == .watch ? "把要跟踪的标的放进关注。" : "写下还没建仓的计划。")
                            .font(ThingsTheme.smallFont())
                            .foregroundColor(ThingsTheme.secondary)

                        ThingsTextFieldRow(label: "代码 *", placeholder: "600519 / sz159985 / 00700",
                                           text: $symbol, keyboard: .asciiCapable)
                            .onChange(of: symbol) { newValue in
                                Task { await search(newValue) }
                            }

                        if !suggestions.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(suggestions) { hit in
                                    Button {
                                        Haptics.picked()
                                        symbol = hit.symbol
                                        if !hit.name.isEmpty { name = hit.name }
                                        market = hit.market
                                        suggestions = []
                                    } label: {
                                        HStack(spacing: 8) {
                                            Text(hit.symbol)
                                                .font(ThingsTheme.numberFont(13))
                                                .foregroundColor(ThingsTheme.title)
                                            Text(hit.name)
                                                .font(ThingsTheme.smallFont())
                                                .foregroundColor(ThingsTheme.text)
                                            Spacer(minLength: 6)
                                            Text(hit.venueLabel)
                                                .font(ThingsTheme.tinyFont())
                                                .foregroundColor(ThingsTheme.secondary)
                                        }
                                        .padding(.horizontal, 12)
                                        .frame(minHeight: 40)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    ThingsDivider()
                                }
                            }
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(ThingsTheme.field))
                        }

                        ThingsTextFieldRow(label: "名称", placeholder: "标的名称（可留空）", text: $name)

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
                            .onChange(of: direction) { _ in Haptics.select() }
                        }

                        // 3.4.0：任务书要求的「创建计划时能选策略」。
                        // 数据来自 `GET /api/v1/templates`，写进 `plans.strategy_id`
                        // （关注同理写 `watches.strategy_id`）。
                        // 清单为空（服务端还没有策略 / 拉取失败）时整块不显示，
                        // 不给出一个点不动的空选择器。
                        if !strategies.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("策略")
                                    .font(ThingsTheme.tinyFont())
                                    .foregroundColor(ThingsTheme.secondary)
                                Picker("策略", selection: $strategyID) {
                                    Text("不引用").tag(Int?.none)
                                    ForEach(strategies) { template in
                                        Text(template.pickerLabel).tag(Int?.some(template.id))
                                    }
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                                .onChange(of: strategyID) { _ in Haptics.select() }
                            }
                        }

                        // 3.4.0：统一的多行输入（白底 + 一条细线）。
                        ThingsTextArea(label: mode == .watch ? "关注理由" : "立项原文",
                                       placeholder: mode == .watch ? "为什么关注它" : "这笔交易的目标",
                                       text: $thesis, minHeight: 90)

                        if let errorText = errorText {
                            Text(errorText)
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.up)
                        }

                        ThingsPrimaryButton(title: saving ? "保存中…" : "保存",
                                            disabled: saving) {
                            save()
                        }
                        .padding(.top, 4)
                    }
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle(mode.title)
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
        }
        .tint(ThingsTheme.accent)
        .preferredColorScheme(.light)
        .task {
            // 只拉一次：这是表单，不是列表页，重进一次就重拉没必要。
            guard !strategiesLoaded else { return }
            strategiesLoaded = true
            do {
                let response = try await api.templates()
                await MainActor.run { strategies = response.templates }
            } catch {
                // 拉不到策略不该挡住新建：整块选择器隐藏，其它字段照常可填。
                await MainActor.run { strategies = [] }
            }
        }
    }

    private func search(_ keyword: String) async {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            await MainActor.run { suggestions = [] }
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
                        strategyID: strategyID, riskPct: ThingsRules.riskPct, dayTrade: false
                    )
                    _ = try await api.createWatch(body)
                case .plan:
                    let body = PlanBody(
                        symbol: sym, name: name, market: market, direction: direction,
                        strategyID: strategyID, timeframe: "1D", planEntry: "", planStop: nil,
                        planTargets: [], planSize: "", riskPct: ThingsRules.riskPct, accountSize: nil,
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
                    errorText = thingsErrorText(error)
                }
            }
        }
    }
}
