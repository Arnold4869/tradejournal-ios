import SwiftUI

/// Create or edit a watch record (symbol, trigger, range, priority, notes).
struct WatchEditView: View {
    enum Mode {
        case create
        case edit(Watch)

        var title: String {
            switch self {
            case .create: return "新增关注"
            case .edit: return "编辑关注"
            }
        }
    }

    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var mode: Mode

    @State private var symbol = ""
    @State private var name = ""
    @State private var market = "stock"
    @State private var direction = "long"
    @State private var thesis = ""
    @State private var low = ""
    @State private var high = ""
    @State private var trigger = ""
    @State private var priority = 1
    @State private var notes = ""
    /// The strategy this idea is meant to be traded with, picked here rather
    /// than only at convert time. nil = 不选策略.
    @State private var strategyID: Int?
    @State private var templates: [StrategyTemplate] = []
    /// Starts true: the fetch is kicked off in onAppear, and a false start would
    /// flash "还没有策略模板" for one frame before the list arrives.
    @State private var isLoadingTemplates = true
    /// The id of a strategy that no longer exists. Remembered only so the form
    /// can say what happened; the value itself is already cleared.
    @State private var danglingStrategyID: Int?
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var didSeed = false

    var body: some View {
        NavigationView {
            PageScroll {
                TJSectionGroup {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 14) {
                            SymbolSearchField(symbol: $symbol, name: $name, market: $market)
                                .environmentObject(session)
                                .disabled(identityLocked)
                            FormField("名称", placeholder: "宁德时代", text: $name)
                                .disabled(identityLocked)

                            VStack(alignment: .leading, spacing: 6) {
                                Text("市场")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(theme.ink3)
                                // Menu style: five markets don't fit a segmented row.
                                Picker("市场", selection: $market) {
                                    ForEach(Market.allCases) { item in
                                        Text(item.label).tag(item.rawValue)
                                    }
                                }
                                .pickerStyle(MenuPickerStyle())
                                .onChange(of: market) { _ in Haptics.select() }
                                .disabled(identityLocked)
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("方向")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(theme.ink3)
                                Picker("方向", selection: $direction) {
                                    ForEach(TradeDirection.allCases) { item in
                                        Text(item.label).tag(item.rawValue)
                                    }
                                }
                                .pickerStyle(SegmentedPickerStyle())
                                .onChange(of: direction) { _ in Haptics.select() }
                                .disabled(identityLocked)
                            }

                            if identityLocked {
                                InlineNotice("已立项：代码、名称、市场和方向跟随计划，不能再改。理由、区间、优先级和备注仍然可以改。")
                            }
                        }
                    }
                }

                TJSection(SectionHeader(1, "观察什么")) {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 14) {
                            FormField("关注理由", placeholder: "等右侧确认", text: $thesis, multiline: true)
                            FormField("触发条件", placeholder: "放量突破 185", text: $trigger, multiline: true)
                            HStack(spacing: 12) {
                                FormField("区间下沿", placeholder: "180", text: $low, keyboard: .decimalPad)
                                FormField("区间上沿", placeholder: "190", text: $high, keyboard: .decimalPad)
                            }
                        }
                    }
                }

                TJSection(SectionHeader(2, "优先级", subtitle: "决定它在列表里的位置")) {
                    FloatingCard {
                        // Labels only: the stored values are the server's
                        // (1=高 2=中 3=低) and printing the number made the two
                        // ends disagree about what "3" means.
                        HStack(spacing: 8) {
                            ForEach(PriorityLevel.allCases) { level in
                                Button(action: {
                                    guard priority != level.value else { return }
                                    priority = level.value
                                    Haptics.select()
                                }) {
                                    Text(level.label)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(priority == level.value ? theme.card : theme.ink2)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(priority == level.value ? theme.accent : theme.ground)
                                        )
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                        }
                    }
                }

                TJSection(SectionHeader(3, "想怎么交易", subtitle: "立项时会带过去")) {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 8) {
                            if isLoadingTemplates {
                                Text("加载策略中…")
                                    .font(.system(size: 12))
                                    .foregroundColor(theme.ink3)
                            } else if templates.isEmpty {
                                Text("还没有策略模板，可以先在「策略」页新建，之后再回来选")
                                    .font(.system(size: 12))
                                    .foregroundColor(theme.ink3)
                            } else {
                                Picker("策略模板", selection: Binding(
                                    get: { strategyID ?? 0 },
                                    set: { newValue in
                                        let value = newValue == 0 ? nil : newValue
                                        guard value != strategyID else { return }
                                        strategyID = value
                                        Haptics.select()
                                    })) {
                                    Text("不选策略").tag(0)
                                    ForEach(templates) { template in
                                        Text("\(template.name) · \(template.kindLabel)").tag(template.id)
                                    }
                                }
                                .pickerStyle(MenuPickerStyle())

                                // Show what the strategy actually demands, so the
                                // choice is informed here rather than discovered
                                // after the plan is created.
                                if let template = selectedTemplate, !template.description.isEmpty {
                                    Text(template.description)
                                        .font(.system(size: 12))
                                        .foregroundColor(theme.ink2)
                                }
                                if let template = selectedTemplate, !template.entryCriteria.isEmpty {
                                    VStack(alignment: .leading, spacing: 3) {
                                        ForEach(template.entryCriteria.prefix(4)) { item in
                                            HStack(alignment: .top, spacing: 5) {
                                                Text("·")
                                                Text(item.label)
                                            }
                                            .font(.system(size: 12))
                                            .foregroundColor(theme.ink2)
                                        }
                                    }
                                }
                            }
                            // loadTemplates() already dropped a dangling id;
                            // this only explains why the field is now empty.
                            if let id = danglingStrategyID {
                                InlineNotice("原关联的策略已删除（#\(id)），保存后会清掉关联，可在这里重新选一个。",
                                             isError: true)
                            }
                        }
                    }
                }

                TJSectionGroup {
                    FloatingCard {
                        FormField("备注", placeholder: "可选", text: $notes, multiline: true)
                    }
                }

                if let errorMessage = errorMessage {
                    TJSectionGroup {
                        InlineNotice(errorMessage, isError: true)
                            .padding(.horizontal, 4)
                    }
                }

                TJSectionGroup {
                    Button(action: save) {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: theme.card))
                            }
                            Text(isSaving ? "保存中…" : "保存")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(isSaving || symbol.isEmpty)
                    .opacity(isSaving || symbol.isEmpty ? 0.6 : 1.0)

                    Button(action: {
                        presentationMode.wrappedValue.dismiss()
                    }) {
                        Text("取消")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
            .navigationBarTitle(mode.title, displayMode: .inline)
            .navigationBarItems(trailing: Button("取消") {
                presentationMode.wrappedValue.dismiss()
            })
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .onAppear {
            if !didSeed {
                seed()
                didSeed = true
            }
            loadTemplates()
        }
    }

    /// A converted watch is a plan already: the server freezes
    /// symbol/name/market/direction and silently writes the old values back
    /// (UpdateWatch), so an editable field here would return 200 while throwing
    /// the user's edit away. Show the same freeze on this side.
    private var identityLocked: Bool {
        guard case .edit(let watch) = mode else { return false }
        return watch.statusEnum == .converted
    }

    private var selectedTemplate: StrategyTemplate? {
        guard let strategyID = strategyID else { return nil }
        return templates.first(where: { $0.id == strategyID })
    }

    /// Templates rarely change mid-session, so this only fetches once.
    private func loadTemplates() {
        // isLoadingTemplates starts true, so it cannot gate the first fetch.
        guard templates.isEmpty else { return }
        isLoadingTemplates = true
        Task {
            do {
                let response = try await session.api.templates()
                await MainActor.run {
                    templates = response.templates
                    isLoadingTemplates = false
                    // Drop a dangling strategy id as soon as we can prove it is
                    // dangling: keeping it would make save() fail server-side
                    // with "策略不存在", which is not something the user did.
                    if let id = strategyID,
                       !templates.contains(where: { $0.id == id }) {
                        strategyID = nil
                        danglingStrategyID = id
                    }
                }
            } catch {
                // The form still works without a strategy: the picker just says
                // there are none, and the user can save the idea as-is.
                await MainActor.run {
                    isLoadingTemplates = false
                }
            }
        }
    }

    private func seed() {
        guard case .edit(let watch) = mode else { return }
        symbol = watch.symbol
        name = watch.name
        market = watch.market
        direction = watch.direction
        thesis = watch.thesis
        low = TJFormat.inputText(watch.watchLow)
        high = TJFormat.inputText(watch.watchHigh)
        trigger = watch.triggerCondition
        priority = watch.priority
        notes = watch.notes
        strategyID = watch.strategyID
    }

    private func save() {
        guard !isSaving else { return }
        errorMessage = nil
        let trimmed = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "代码不能为空"
            Haptics.warning()
            return
        }

        var lowValue: Double?
        var highValue: Double?
        if !low.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsed = TJFormat.parseOptional(low), parsed > 0 else {
                errorMessage = "区间下沿必须大于 0"
                Haptics.warning()
                return
            }
            lowValue = parsed
        }
        if !high.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsed = TJFormat.parseOptional(high), parsed > 0 else {
                errorMessage = "区间上沿必须大于 0"
                Haptics.warning()
                return
            }
            highValue = parsed
        }
        if let l = lowValue, let h = highValue, l > h {
            errorMessage = "区间下沿不能高于上沿"
            Haptics.warning()
            return
        }

        let body = WatchBody(symbol: trimmed,
                             name: name,
                             market: market,
                             direction: direction,
                             thesis: thesis,
                             watchLow: lowValue,
                             watchHigh: highValue,
                             triggerCondition: trigger,
                             priority: priority,
                             notes: notes,
                             strategyID: strategyID)
        isSaving = true
        Task {
            do {
                switch mode {
                case .create:
                    _ = try await session.api.createWatch(body)
                case .edit(let watch):
                    _ = try await session.api.updateWatch(id: watch.id, body: body)
                }
                await MainActor.run {
                    isSaving = false
                    Haptics.success()
                    presentationMode.wrappedValue.dismiss()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isSaving = false
                    errorMessage = message
                    Haptics.error()
                }
            }
        }
    }
}
