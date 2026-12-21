import SwiftUI

/// 编辑页里「可以直接跳过去」的区块。详情页的小笔先把 `scrollTo` 设好，
/// 再打开编辑页，0.35s 后滚到对应区块（避开 sheet 呈现动画）。
enum PlanField: String, Identifiable {
    case basics
    case thesis
    case levels
    case sizing
    case batches
    case psych

    var id: String { return rawValue }
}

/// 新建 / 编辑 / 由关注转为计划。
/// 产品规则：快照永不进入请求体；平仓后交易逻辑锁定，只允许改备注类字段；
/// 仓位数量只由服务端 `size` 计算，表单里不重写公式。
struct PlanEditView: View {
    enum Mode {
        case create
        case edit(Plan)
        case convert(Watch)

        var title: String {
            switch self {
            case .create: return "新建计划"
            case .edit: return "编辑计划"
            case .convert: return "转为计划"
            }
        }
    }

    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var mode: Mode
    var scrollTo: PlanField? = nil

    @State private var symbol = ""
    @State private var name = ""
    @State private var market = "stock"
    @State private var direction = "long"
    @State private var strategyID: Int?
    @State private var timeframe = "日线"
    @State private var planEntry = ""
    @State private var planStop = ""
    @State private var planSize = ""
    @State private var riskPct = ""
    @State private var accountSize = ""
    @State private var batches: [PlanTargetDraft] = []
    @State private var thesis = ""
    @State private var invalidation = ""
    @State private var worstCase = ""
    @State private var psychScore: Int?
    @State private var mood: [String] = []
    @State private var psychAnswers: [String: PsychAnswer] = [:]
    @State private var checklistAnswers: [String: Bool] = [:]
    @State private var targets: [PlanTargetDraft] = []

    @State private var templates: [StrategyTemplate] = []
    @State private var moodTags: [String] = MoodVocabulary.fallback
    @State private var loadState: LoadState = .loading
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var loaded = false
    @State private var convertSource: Watch?

    var body: some View {
        NavigationView {
            Group {
                switch loadState {
                case .loading:
                    TJPage {
                        TJLoading(count: 2, height: 140)
                    }
                case .failed(let message):
                    TJPage {
                        TJErrorState(message: message, retry: {
                            Task { await load() }
                        })
                    }
                case .loaded:
                    form
                }
            }
            .navigationBarTitle(mode.title, displayMode: .inline)
            .navigationBarItems(
                leading: Button("取消") {
                    presentationMode.wrappedValue.dismiss()
                },
                trailing: Button(action: save) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Text("保存").fontWeight(.semibold)
                    }
                }
                .disabled(isSaving || loadState.isFailed || symbol.isEmpty)
            )
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .task {
            if !loaded {
                await load()
            }
        }
    }

    private var locked: Bool {
        if case .edit(let plan) = mode {
            return plan.isLocked
        }
        return false
    }

    private var recordedDayTrade: Bool? {
        switch mode {
        case .create: return nil
        case .edit(let plan): return plan.dayTrade
        case .convert(let watch): return watch.dayTrade
        }
    }

    private var convertSubtitle: String? {
        guard convertSource != nil else { return nil }
        return "从关注记录带过来，可直接改"
    }

    private func inheritedTag(_ inherited: Bool) -> String {
        return inherited ? "继承" : ""
    }

    private var selectedTemplate: StrategyTemplate? {
        guard let strategyID = strategyID else { return nil }
        return templates.first(where: { $0.id == strategyID })
    }

    private var form: some View {
        ScrollViewReader { proxy in
            formContent
                .onAppear {
                    guard let target = scrollTo else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(target, anchor: .top)
                        }
                    }
                }
        }
    }

    private var formContent: some View {
        TJPage {
            if locked {
                TJNotice("已平仓：买点、止损、止盈、仓位和策略已锁定，只能改理由、失效条件、最坏情况与自检记录。")
            }

            if convertSource != nil {
                TJNotice("止损、风险、本金、分批已从关注记录带过来，可直接改。")
            }

            TJBand("标的与策略")
            TJSpan(padding: TJSpace.page, bottomRule: true) {

                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        SymbolSearchField(symbol: $symbol, name: $name, market: $market)
                            .environmentObject(session)
                            .disabled(locked)
                        TJField("名称", placeholder: "贵州茅台", text: $name)
                            .disabled(locked)

                        VStack(alignment: .leading, spacing: TJSpace.xs + 2) {
                            Text("市场")
                                .font(TJType.captionMedium())
                                .foregroundColor(theme.ink2)
                            Picker("市场", selection: $market) {
                                ForEach(Market.allCases) { item in
                                    Text(item.label).tag(item.rawValue)
                                }
                            }
                            .pickerStyle(MenuPickerStyle())
                            .disabled(locked)
                            .onChange(of: market) { _ in Haptics.select() }
                        }

                        DayTradeStatusRow(symbol: symbol, market: market,
                                          recordedDayTrade: recordedDayTrade)
                            .environmentObject(session)

                        VStack(alignment: .leading, spacing: TJSpace.xs + 2) {
                            Text("方向")
                                .font(TJType.captionMedium())
                                .foregroundColor(theme.ink2)
                            TJSegmented(items: TradeDirection.allCases,
                                        label: { $0.label },
                                        selection: Binding<TradeDirection>(
                                            get: { TradeDirection(rawValue: direction) ?? .long },
                                            set: { newValue in
                                                if direction != newValue.rawValue { Haptics.select() }
                                                direction = newValue.rawValue
                                            }))
                                .disabled(locked)
                        }

                        VStack(alignment: .leading, spacing: TJSpace.xs + 2) {
                            Text("策略模板")
                                .font(TJType.captionMedium())
                                .foregroundColor(theme.ink2)
                            if templates.isEmpty {
                                Text("没有可用模板")
                                    .font(TJType.subhead())
                                    .foregroundColor(theme.ink3)
                            } else {
                                Picker("策略模板", selection: Binding(
                                    get: { strategyID ?? 0 },
                                    set: { newValue in
                                        selectStrategy(newValue == 0 ? nil : newValue)
                                    })) {
                                    Text("不选策略").tag(0)
                                    ForEach(templates) { template in
                                        Text(template.pickerLabel).tag(template.id)
                                    }
                                }
                                .pickerStyle(MenuPickerStyle())
                                .disabled(locked)
                            }
                            if let template = selectedTemplate, !template.description.isEmpty {
                                Text(template.description)
                                    .font(TJType.subhead())
                                    .foregroundColor(theme.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        TJField("周期", placeholder: "日线 / 60分钟", text: $timeframe)
                            .disabled(locked)
                    }
                
            }
            .id(PlanField.basics)

            TJBand("交易逻辑", subtitle: "这几栏会冻结进快照，之后不再变")
            TJSpan(padding: TJSpace.page, bottomRule: true) {

                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        TJField("立项理由", placeholder: "为什么现在关注它", text: $thesis, multiline: true)
                        TJField("什么情况证明我错了", placeholder: "跌破 1500 就走", text: $invalidation, multiline: true)
                        TJField("最坏情况", placeholder: "亏 1.5%，可以接受", text: $worstCase, multiline: true)
                    }
                
            }
            .id(PlanField.thesis)

            TJBand("价位与仓位", subtitle: convertSubtitle)
            TJSpan(padding: TJSpace.page, bottomRule: true) {

                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        TJField("买点（文本）", placeholder: "1560-1580", text: $planEntry)
                            .disabled(locked)
                        HStack(spacing: TJSpace.md) {
                            TJField("止损价", placeholder: "1500", text: $planStop,
                                    keyboard: .decimalPad,
                                    tag: inheritedTag(convertSource?.watchStop != nil))
                                .disabled(locked)
                            TJField("单笔风险 %", placeholder: "2.5", text: $riskPct,
                                    keyboard: .decimalPad,
                                    tag: inheritedTag(convertSource?.riskPct != nil))
                                .disabled(locked)
                        }
                        TJField("账户本金", placeholder: "例如 300000", text: $accountSize,
                                keyboard: .decimalPad,
                                tag: inheritedTag(convertSource?.accountSize != nil),
                                hint: "填了才能算「买多少股」。这是整个账户的总资金，不是这一笔要投的钱。")
                            .disabled(locked)
                        TJField("仓位", placeholder: "10%", text: $planSize)
                            .disabled(locked)

                        if !locked {
                            TJRule()
                            VStack(alignment: .leading, spacing: TJSpace.sm) {
                                if case .edit(let plan) = mode,
                                   plan.size.ok || !plan.size.reason.isEmpty {
                                    TJPositionView(size: plan.size,
                                                   batches: plan.size.batches,
                                                   accountSize: plan.accountSize,
                                                   riskPct: plan.riskPct,
                                                   onEditAccountSize: nil)
                                    Text("以上为上次保存时服务端计算的结果，保存后会按新值刷新。")
                                        .font(TJType.caption())
                                        .foregroundColor(theme.ink3)
                                } else {
                                    Text("保存后由服务端按账户本金、单笔风险 % 与止损价计算仓位数量；分批按比例分配。")
                                        .font(TJType.caption())
                                        .foregroundColor(theme.ink3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .id(PlanField.sizing)
                        }

                        TJRule()
                        HStack {
                            Text("止盈档位")
                                .font(TJType.captionMedium())
                                .foregroundColor(theme.ink3)
                            Spacer()
                            if !locked {
                                Button(action: {
                                    if targets.count < 5 {
                                        targets.append(PlanTargetDraft())
                                    }
                                }) {
                                    Text("＋ 添加")
                                        .font(TJType.subheadMedium())
                                        .foregroundColor(theme.accent)
                                }
                                .disabled(targets.count >= 5)
                            }
                        }
                        if targets.isEmpty {
                            Text("可以不分批，也可以最多设 5 档。")
                                .font(TJType.subhead())
                                .foregroundColor(theme.ink3)
                        }
                        ForEach(Array(targets.enumerated()), id: \.element.id) { pair in
                            targetRow(index: pair.offset)
                        }
                        if targets.count >= 5 {
                            Text("服务端限制：分批止盈最多 5 条。")
                                .font(TJType.caption())
                                .foregroundColor(theme.ink3)
                        }

                        TJRule()
                        HStack {
                            Text("分批建仓")
                                .font(TJType.captionMedium())
                                .foregroundColor(theme.ink3)
                            if let source = convertSource, !source.watchBatches.isEmpty {
                                Text("继承")
                                    .font(TJType.micro())
                                    .foregroundColor(theme.ink3)
                                    .padding(.horizontal, TJSpace.xs)
                                    .padding(.vertical, 1)
                                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(theme.ground))
                            }
                            Spacer()
                            if !locked {
                                Button(action: {
                                    if batches.count < 5 {
                                        batches.append(PlanTargetDraft())
                                    }
                                }) {
                                    Text("＋ 添加")
                                        .font(TJType.subheadMedium())
                                        .foregroundColor(theme.accent)
                                }
                                .disabled(batches.count >= 5)
                            }
                        }
                        .id(PlanField.batches)
                        if batches.isEmpty {
                            Text("不分批就一次买。分了批，每档在保存后由服务端分配数量。")
                                .font(TJType.subhead())
                                .foregroundColor(theme.ink3)
                        }
                        ForEach(Array(batches.enumerated()), id: \.element.id) { pair in
                            batchRow(index: pair.offset)
                        }
                        if !batches.isEmpty {
                            Text("比例合计不用凑满 100%——没分掉的部分就是留着不动的子弹。")
                                .font(TJType.caption())
                                .foregroundColor(theme.ink3)
                        }
                    }
                
            }
            .id(PlanField.levels)

            if let template = selectedTemplate {
                TJBand("入场条件", subtitle: template.name)
                TJSpan(padding: TJSpace.page, bottomRule: true) {

                        VStack(alignment: .leading, spacing: TJSpace.md) {
                            TJChecklist(items: template.entryCriteria,
                                        values: checklistAnswers,
                                        onChange: { key, value in
                                            checklistAnswers[key] = value
                                        })
                            if !template.exitRules.isEmpty || !template.stopRules.isEmpty {
                                TJRule()
                                if !template.stopRules.isEmpty {
                                    ruleList("止损规则", template.stopRules)
                                }
                                if !template.exitRules.isEmpty {
                                    ruleList("离场规则", template.exitRules)
                                }
                            }
                        }
                    
                }
            }

            TJBand("交易心理自检", subtitle: "对照《交易心理学》逐条确认")
            TJSpan(padding: TJSpace.page, bottomRule: true) {

                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        if let template = selectedTemplate, !template.psychChecks.isEmpty {
                            TJPsychChecks(checks: template.psychChecks,
                                          answers: psychAnswers,
                                          onChange: { key, checked, note in
                                              psychAnswers[key] = PsychAnswer(checked: checked, note: note)
                                          })
                        } else {
                            Text("选择策略模板后，这里会列出该策略的心理自检项。")
                                .font(TJType.subhead())
                                .foregroundColor(theme.ink3)
                        }

                        TJRule()

                        Text("信心评分")
                            .font(TJType.captionMedium())
                            .foregroundColor(theme.ink2)
                        HStack(spacing: TJSpace.sm) {
                            ForEach(1...5, id: \.self) { score in
                                Button(action: {
                                    psychScore = (psychScore == score) ? nil : score
                                    Haptics.select()
                                }) {
                                    Text("\(score)")
                                        .font(TJType.number(15, weight: .semibold))
                                        .foregroundColor(psychScore == score ? theme.card : theme.ink2)
                                        .frame(width: 40, height: 36)
                                        .background(
                                            RoundedRectangle(cornerRadius: TJRadius.control, style: .continuous)
                                                .fill(psychScore == score ? theme.accent : theme.ground)
                                        )
                                }
                                .buttonStyle(PlainButtonStyle())
                            }
                            Spacer(minLength: 0)
                        }

                        TJRule()

                        Text("当前情绪")
                            .font(TJType.captionMedium())
                            .foregroundColor(theme.ink2)
                        TJChipPicker(tags: moodTags, selection: mood, onToggle: { tag in
                            if let index = mood.firstIndex(of: tag) {
                                mood.remove(at: index)
                            } else {
                                mood.append(tag)
                            }
                        })
                    }
                
            }
            .id(PlanField.psych)

            if let errorMessage = errorMessage {
                TJNotice(errorMessage, isError: true)
            }

            Button(action: save) {
                HStack(spacing: TJSpace.sm) {
                    if isSaving {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: theme.card))
                    }
                    Text(isSaving ? "保存中…" : "保存")
                }
            }
            .buttonStyle(TJPrimaryButtonStyle())
            .disabled(isSaving || symbol.isEmpty)
            .opacity(isSaving || symbol.isEmpty ? 0.6 : 1.0)
            .padding(.horizontal, TJSpace.page)
            .padding(.top, TJSpace.sm)
            .padding(.bottom, TJSpace.lg)
        }
        .background(theme.ground.ignoresSafeArea())
    }

    private func ruleList(_ title: String, _ rules: [String]) -> some View {
        return VStack(alignment: .leading, spacing: TJSpace.xs) {
            Text(title)
                .font(TJType.captionMedium())
                .foregroundColor(theme.ink3)
            ForEach(Array(rules.enumerated()), id: \.offset) { pair in
                Text("· \(pair.element)")
                    .font(TJType.subhead())
                    .foregroundColor(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func inputBox(_ placeholder: String, text: Binding<String>) -> some View {
        return TextField(placeholder, text: text)
            .keyboardType(.decimalPad)
            .font(TJType.number(13, weight: .regular))
            .padding(.horizontal, TJSpace.sm)
            .padding(.vertical, TJSpace.sm)
            .background(Rectangle().fill(theme.ground))
            .overlay(Rectangle().stroke(theme.divider, lineWidth: 1))
            .disabled(locked)
    }

    private func targetRow(index: Int) -> some View {
        return HStack(spacing: TJSpace.sm) {
            inputBox("止盈价", text: Binding(
                get: { index < targets.count ? targets[index].price : "" },
                set: { newValue in
                    if index < targets.count { targets[index].price = newValue }
                }))

            inputBox("比例%", text: Binding(
                get: { index < targets.count ? targets[index].ratio : "" },
                set: { newValue in
                    if index < targets.count { targets[index].ratio = newValue }
                }))
                .frame(width: 84)

            if !locked {
                Button(action: {
                    if index < targets.count {
                        targets.remove(at: index)
                    }
                }) {
                    Image(systemName: "minus.circle")
                        .font(.system(size: 15))
                        .foregroundColor(theme.ink3)
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }

    private func batchRow(index: Int) -> some View {
        return HStack(spacing: TJSpace.sm) {
            inputBox("买入价", text: Binding(
                get: { index < batches.count ? batches[index].price : "" },
                set: { if index < batches.count { batches[index].price = $0 } }))

            inputBox("比例%", text: Binding(
                get: { index < batches.count ? batches[index].ratio : "" },
                set: { if index < batches.count { batches[index].ratio = $0 } }))
                .frame(width: 84)

            if !locked {
                Button(action: {
                    if index < batches.count { batches.remove(at: index) }
                }) {
                    Image(systemName: "minus.circle")
                        .font(.system(size: 15))
                        .foregroundColor(theme.ink3)
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }

    // MARK: - Loading / seeding

    private func load() async {
        await MainActor.run {
            loadState = .loading
        }
        do {
            let templateResponse = try await session.api.templates()
            let loadedTemplates = templateResponse.templates
            let loadedMood = templateResponse.moodTags

            var existing: Plan?
            if case .edit(let plan) = mode {
                existing = plan
            }

            await MainActor.run {
                templates = loadedTemplates
                moodTags = loadedMood.isEmpty ? MoodVocabulary.fallback : loadedMood
                seed(existing: existing, templates: loadedTemplates)
                loadState = .loaded
                loaded = true
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                loadState = .failed(message)
            }
        }
    }

    private func seed(existing: Plan?, templates: [StrategyTemplate]) {
        switch mode {
        case .create:
            if strategyID == nil, let first = templates.first {
                selectStrategy(first.id)
            }
        case .edit(let plan):
            symbol = plan.symbol
            name = plan.name
            market = plan.market
            direction = plan.direction
            timeframe = plan.timeframe
            planEntry = plan.planEntry
            planStop = TJFormat.inputText(plan.planStop)
            planSize = plan.planSize
            riskPct = TJFormat.inputText(plan.riskPct)
            accountSize = TJFormat.inputText(plan.accountSize)
            thesis = plan.thesis
            invalidation = plan.invalidation
            worstCase = plan.worstCase
            psychScore = plan.psychScore
            mood = plan.mood
            psychAnswers = plan.psychAnswers
            checklistAnswers = plan.checklistAnswers
            targets = plan.planTargets.map { PlanTargetDraft(price: TJFormat.inputText($0.price),
                                                             ratio: TJFormat.inputText($0.ratio),
                                                             note: $0.note) }
            batches = plan.planBatches.map { PlanTargetDraft(price: TJFormat.inputText($0.price),
                                                             ratio: TJFormat.inputText($0.ratio),
                                                             note: $0.note) }
            selectStrategy(plan.strategyID)
        case .convert(let watch):
            symbol = watch.symbol
            name = watch.name
            market = watch.market
            direction = watch.direction
            thesis = watch.thesis
            planStop = TJFormat.inputText(watch.watchStop)
            riskPct = TJFormat.inputText(watch.riskPct)
            accountSize = TJFormat.inputText(watch.accountSize)
            batches = watch.watchBatches.map { PlanTargetDraft(price: TJFormat.inputText($0.price),
                                                               ratio: TJFormat.inputText($0.ratio),
                                                               note: $0.note) }
            convertSource = watch
            if strategyID == nil, let first = templates.first {
                selectStrategy(first.id)
            }
        }
    }

    private func selectStrategy(_ id: Int?) {
        if strategyID != id { Haptics.select() }
        strategyID = id
        guard let id = id, let template = templates.first(where: { $0.id == id }) else {
            return
        }
        for item in template.entryCriteria where checklistAnswers[item.key] == nil {
            checklistAnswers[item.key] = false
        }
        for item in template.psychChecks where psychAnswers[item.key] == nil {
            psychAnswers[item.key] = PsychAnswer(checked: false, note: "")
        }
    }

    // MARK: - Save

    private func save() {
        guard !isSaving else { return }
        errorMessage = nil

        let trimmedSymbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSymbol.isEmpty else {
            errorMessage = "代码不能为空"
            return
        }

        var stopValue: Double?
        var riskValue: Double?
        var capitalValue: Double?
        if !locked {
            if !planStop.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let parsed = TJFormat.parseOptional(planStop), parsed > 0 else {
                    errorMessage = "止损价必须大于 0，或留空"
                    return
                }
                stopValue = parsed
            }
            if !riskPct.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let parsed = TJFormat.parseOptional(riskPct), parsed >= 0, parsed <= 100 else {
                    errorMessage = "单笔风险必须在 0~100 之间"
                    return
                }
                riskValue = parsed
            }
            if !accountSize.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let parsed = TJFormat.parseOptional(accountSize), parsed > 0 else {
                    errorMessage = "账户本金必须大于 0，或留空"
                    return
                }
                capitalValue = parsed
            }
        }

        var targetValues: [PlanTarget] = []
        if !locked {
            for (index, draft) in targets.enumerated() {
                let priceText = draft.price.trimmingCharacters(in: .whitespacesAndNewlines)
                let ratioText = draft.ratio.trimmingCharacters(in: .whitespacesAndNewlines)
                let noteText = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
                if priceText.isEmpty && ratioText.isEmpty && noteText.isEmpty {
                    continue
                }
                guard let price = TJFormat.parseNumber(priceText), price > 0 else {
                    errorMessage = "第 \(index + 1) 档止盈价必须大于 0"
                    return
                }
                var ratio = 0.0
                if !ratioText.isEmpty {
                    guard let parsed = TJFormat.parseNumber(ratioText) else {
                        errorMessage = "第 \(index + 1) 档止盈比例不是有效数字"
                        return
                    }
                    ratio = parsed
                }
                guard ratio >= 0, ratio <= 100 else {
                    errorMessage = "第 \(index + 1) 档止盈比例必须在 0~100 之间"
                    return
                }
                targetValues.append(PlanTarget(price: price, ratio: ratio, note: draft.note))
            }
        }

        var batchValues: [PlanTarget] = []
        if !locked {
            for (index, draft) in batches.enumerated() {
                let priceText = draft.price.trimmingCharacters(in: .whitespacesAndNewlines)
                let ratioText = draft.ratio.trimmingCharacters(in: .whitespacesAndNewlines)
                if priceText.isEmpty && ratioText.isEmpty {
                    continue
                }
                guard let price = TJFormat.parseNumber(priceText), price > 0 else {
                    errorMessage = "第 \(index + 1) 批建仓价必须大于 0"
                    return
                }
                var ratio = 0.0
                if !ratioText.isEmpty {
                    guard let parsed = TJFormat.parseNumber(ratioText) else {
                        errorMessage = "第 \(index + 1) 批建仓比例不是有效数字"
                        return
                    }
                    ratio = parsed
                }
                guard ratio >= 0, ratio <= 100 else {
                    errorMessage = "第 \(index + 1) 批建仓比例必须在 0~100 之间"
                    return
                }
                batchValues.append(PlanTarget(price: price, ratio: ratio, note: draft.note))
            }
        }

        isSaving = true
        let payloadSymbol = trimmedSymbol
        let payloadName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let payloadThesis = thesis
        let payloadInvalidation = invalidation
        let payloadWorst = worstCase
        let payloadAnswers = psychAnswers
        let payloadChecklist = checklistAnswers
        let payloadMood = mood
        let payloadScore = psychScore
        let payloadTargets = targetValues
        let payloadBatches = batchValues
        let payloadStrategy = strategyID
        let payloadMarket = market
        let payloadDirection = direction
        let payloadTimeframe = timeframe
        let payloadEntry = planEntry
        let payloadSize = planSize

        Task {
            do {
                switch mode {
                case .create:
                    let body = PlanBody(symbol: payloadSymbol, name: payloadName,
                                        market: payloadMarket, direction: payloadDirection,
                                        strategyID: payloadStrategy, timeframe: payloadTimeframe,
                                        planEntry: payloadEntry, planStop: stopValue,
                                        planTargets: payloadTargets, planSize: payloadSize,
                                        riskPct: riskValue,
                                        accountSize: capitalValue, planBatches: payloadBatches,
                                        dayTrade: nil,
                                        thesis: payloadThesis,
                                        invalidation: payloadInvalidation, worstCase: payloadWorst,
                                        psychScore: payloadScore, mood: payloadMood,
                                        psychAnswers: payloadAnswers, checklistAnswers: payloadChecklist)
                    _ = try await session.api.createPlan(body)
                case .edit(let plan):
                    let body = PlanPatchBody(
                        symbol: locked ? nil : payloadSymbol,
                        name: locked ? nil : payloadName,
                        market: locked ? nil : payloadMarket,
                        direction: locked ? nil : payloadDirection,
                        strategyID: locked ? nil : payloadStrategy,
                        timeframe: locked ? nil : payloadTimeframe,
                        planEntry: locked ? nil : payloadEntry,
                        planStop: locked ? nil : stopValue,
                        planTargets: locked ? nil : payloadTargets,
                        planSize: locked ? nil : payloadSize,
                        riskPct: locked ? nil : riskValue,
                        accountSize: locked ? nil : capitalValue,
                        planBatches: locked ? nil : payloadBatches,
                        thesis: payloadThesis,
                        invalidation: payloadInvalidation,
                        worstCase: payloadWorst,
                        psychScore: payloadScore,
                        mood: payloadMood,
                        psychAnswers: payloadAnswers,
                        checklistAnswers: payloadChecklist)
                    _ = try await session.api.updatePlan(id: plan.id, body: body)
                case .convert(let watch):
                    let body = PlanBody(symbol: payloadSymbol, name: payloadName,
                                        market: payloadMarket, direction: payloadDirection,
                                        strategyID: payloadStrategy, timeframe: payloadTimeframe,
                                        planEntry: payloadEntry, planStop: stopValue,
                                        planTargets: payloadTargets, planSize: payloadSize,
                                        riskPct: riskValue,
                                        accountSize: capitalValue, planBatches: payloadBatches,
                                        dayTrade: nil,
                                        thesis: payloadThesis,
                                        invalidation: payloadInvalidation, worstCase: payloadWorst,
                                        psychScore: payloadScore, mood: payloadMood,
                                        psychAnswers: payloadAnswers, checklistAnswers: payloadChecklist)
                    _ = try await session.api.convertWatch(id: watch.id, body: body)
                }
                await MainActor.run {
                    isSaving = false
                    presentationMode.wrappedValue.dismiss()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    isSaving = false
                    errorMessage = message
                }
            }
        }
    }
}

struct PlanTargetDraft: Identifiable {
    let id = UUID()
    var price: String = ""
    var ratio: String = ""
    var note: String = ""
}
