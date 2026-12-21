import SwiftUI

/// 关注编辑页里「可以直接跳过去」的区块（1.18.0）。
///
/// 只有两块——详情页那两处有小笔：想怎么做（策略）和触发条件 / 备注。
/// 其余区块（标的、仓位、优先级）仍可从右上角「编辑」进来后手滚，
/// 不额外加锚点：没有入口的 id 就是死代码。
enum WatchField: String, Identifiable {
    case thesis
    case trigger

    var id: String { return rawValue }
}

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

    /// 打开就滚到哪一块（1.18.0）。nil = 从头开始。
    /// 延迟 0.35s 再滚，理由同 `PlanEditView.scrollTo`：sheet 呈现动画
    /// 没结束时滚动会被吃掉。
    var scrollTo: WatchField? = nil

    @State private var symbol = ""
    @State private var name = ""
    @State private var market = "stock"
    @State private var direction = "long"
    // 1.20.0：T+0 是标的的固有属性，不再是编辑开关（老板：「不要我自己设置」）。
    // 开关、@State、保存时的 payloadDayTrade 全部删掉；服务端计算下发
    // `Watch.dayTrade`，旧服务端/字段缺失时用 Models/DayTrade.isDayTrade 兜底。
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

    // Position sizing, same four inputs a plan has. The entry price is the
    // watch range itself (midpoint when both edges are set), because a watch
    // has no free-text buy point to parse.
    @State private var watchStop = ""
    @State private var accountSize = ""
    @State private var riskPct = ""
    @State private var batches: [PlanTargetDraft] = []

    var body: some View {
        NavigationView {
            // 1.18.0：`ScrollViewReader` 必须包在 `PageScroll`（内部是
            // ScrollView）外面才能拿到 proxy。`scrollTo == nil` 时一次都不滚。
            ScrollViewReader { proxy in
                formContent
                    .onAppear {
                        // 同 PlanEditView：0.35s 后再滚，避开 sheet 呈现动画。
                        // `scrollTo == nil` 时一次都不滚（guard 直接返回）。
                        guard let target = scrollTo else { return }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            withAnimation(.easeOut(duration: 0.25)) {
                                proxy.scrollTo(target, anchor: .top)
                            }
                        }
                    }
                .navigationBarTitle(mode.title, displayMode: .inline)
                .navigationBarItems(trailing: Button("取消") {
                    presentationMode.wrappedValue.dismiss()
                })
            }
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

    /// 编辑已有记录时该记录的服务端 T+0 值（权威）；新建为 nil，
    /// 由 DayTradeStatusRow 走 meta / 本地兜底。
    private var recordedDayTrade: Bool? {
        if case .edit(let watch) = mode { return watch.dayTrade }
        return nil
    }

    /// A watch has no free-text buy point, so the entry is the watch range
    /// itself: midpoint when both edges are set, the one edge that exists
    /// otherwise. Mirrors the server's buildWatchSizeView exactly — the preview
    /// is worthless if it quotes a different price than the saved record.
    private var previewEntry: Double? {
        let l = TJFormat.parseOptional(low)
        let h = TJFormat.parseOptional(high)
        if let l = l, let h = h { return (l + h) / 2 }
        if let l = l { return l }
        if let h = h { return h }
        return nil
    }

    /// Live position preview. Only while the form is open; the number the
    /// journal records comes back from the server after save (`Watch.size`).
    private var previewSize: PositionMath.Result {
        PositionMath.calc(PositionMath.Input(
            accountSize: TJFormat.parseOptional(accountSize),
            riskPct: TJFormat.parseOptional(riskPct),
            entry: previewEntry,
            stop: TJFormat.parseOptional(watchStop)))
    }

    private var previewBatches: [PlanBatch] {
        let valid = batches.compactMap { draft -> (Double, Double, String)? in
            guard let price = TJFormat.parseOptional(draft.price), price > 0 else { return nil }
            return (price, TJFormat.parseOptional(draft.ratio) ?? 0, draft.note)
        }
        guard !valid.isEmpty else { return [] }
        let qtys = PositionMath.batchQty(total: previewSize.qty, ratios: valid.map { $0.1 })
        return valid.enumerated().map { pair in
            let (price, ratio, note) = pair.element
            return PlanBatch(price: price, ratio: ratio, note: note,
                             qty: qtys[pair.offset], amount: qtys[pair.offset] * price)
        }
    }

    /// Shares for one row, matched by its position among the rows that have a
    /// price — a half-filled row must not shift the counts below it.
    private func batchQtyAt(_ index: Int) -> Double {
        guard index < batches.count else { return 0 }
        guard let price = TJFormat.parseOptional(batches[index].price), price > 0 else { return 0 }
        var ratios: [Double] = []
        var slot = -1
        for (i, draft) in batches.enumerated() {
            guard let p = TJFormat.parseOptional(draft.price), p > 0 else { continue }
            if i == index { slot = ratios.count }
            ratios.append(TJFormat.parseOptional(draft.ratio) ?? 0)
        }
        guard slot >= 0 else { return 0 }
        let qtys = PositionMath.batchQty(total: previewSize.qty, ratios: ratios)
        return slot < qtys.count ? qtys[slot] : 0
    }

    /// A staged-entry row: price, share of the position, and the shares it buys.
    private func batchRow(index: Int, qty: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("买入价", text: Binding(
                    get: { index < batches.count ? batches[index].price : "" },
                    set: { if index < batches.count { batches[index].price = $0 } }))
                    .keyboardType(.decimalPad)
                    .font(.system(size: 13, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.ground))

                TextField("比例%", text: Binding(
                    get: { index < batches.count ? batches[index].ratio : "" },
                    set: { if index < batches.count { batches[index].ratio = $0 } }))
                    .keyboardType(.decimalPad)
                    .font(.system(size: 13, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.ground))
                    .frame(width: 84)

                Button(action: {
                    if index < batches.count { batches.remove(at: index) }
                }) {
                    Image(systemName: "minus.circle")
                        .font(.system(size: 15))
                        .foregroundColor(theme.ink3)
                }
                .buttonStyle(PlainButtonStyle())
            }
            if qty > 0 {
                Text("\(TJFormat.qty(qty)) 股")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(theme.accent)
                    .padding(.leading, 2)
            }
        }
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

    private var formContent: some View {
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

                        // 1.21.0：只读 T+0 状态行（不可勾选）。判定优先级与
                        // 降级规则见 DayTradeStatusRow 注释；编辑已立项记录时
                        // 身份字段锁死，这行只读展示，不需要 disabled。
                        DayTradeStatusRow(symbol: symbol, market: market,
                                          recordedDayTrade: recordedDayTrade)
                            .environmentObject(session)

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

                        // 1.20.0：T+0 开关删掉——它由标的决定（服务端 day_trade
                        // 计算下发，缺失时 isDayTrade 兜底），不是用户偏好。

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
                            // 1.18.0：详情页「想怎么做」的小笔滚到这里。
                            .id(WatchField.thesis)
                        FormField("触发条件", placeholder: "放量突破 185", text: $trigger, multiline: true)
                            // 1.18.0：详情页「触发条件 / 备注」的小笔滚到这里。
                            .id(WatchField.trigger)
                        HStack(spacing: 12) {
                            FormField("区间下沿", placeholder: "180", text: $low, keyboard: .decimalPad)
                            FormField("区间上沿", placeholder: "190", text: $high, keyboard: .decimalPad)
                        }
                    }
                }
            }

            TJSection(SectionHeader(2, "仓位", subtitle: "和计划用同一套算法")) {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            FormField("止损价", placeholder: "175", text: $watchStop, keyboard: .decimalPad)
                            FormField("单笔风险 %", placeholder: "1", text: $riskPct, keyboard: .decimalPad)
                        }
                        // 1.18.0：文案与计划编辑页对齐（老板找不到本金在哪填）。
                        // 「可选」语义由下面那行说明承担，留空仍然合法。
                        FormField("账户本金", placeholder: "例如 300000", text: $accountSize, keyboard: .decimalPad)
                        Text("填了才能算「买多少股」。这是整个账户的总资金，不是这一笔要投的钱。")
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)
                            .fixedSize(horizontal: false, vertical: true)

                        PositionCard(size: previewSize, batches: previewBatches,
                                     accountSize: TJFormat.parseOptional(accountSize),
                                     riskPct: TJFormat.parseOptional(riskPct))

                        Hairline()
                        HStack {
                            Text("分批建仓")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(theme.ink3)
                            Spacer()
                            Button(action: {
                                if batches.count < 5 {
                                    batches.append(PlanTargetDraft())
                                }
                            }) {
                                Text("＋ 添加")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(theme.accent)
                            }
                            .disabled(batches.count >= 5)
                        }
                        if batches.isEmpty {
                            Text("不分批就一次买。分了批，每档显示该买多少股。")
                                .font(.system(size: 12))
                                .foregroundColor(theme.ink3)
                        }
                        ForEach(Array(batches.enumerated()), id: \.element.id) { pair in
                            batchRow(index: pair.offset, qty: batchQtyAt(pair.offset))
                        }
                        if !batches.isEmpty {
                            Text("比例合计不用凑满 100%——没分掉的部分就是留着不动的子弹。")
                                .font(.system(size: 11))
                                .foregroundColor(theme.ink3)
                        }
                    }
                }
            }

            // 1.19.0：老板「高这个有点容易混淆。应该是关注度高……关注度高用
            // 三星，低的话用一星」。区块名从「优先级」改成「关注度」，
            // 选项从「高/中/低」改成「★★★ 高」——编辑页是**选择**的场合，
            // 星数和文字一起给，用户不必先猜「三颗星对应哪一档」。
            //
            // 存储值仍然是服务端的 1/2/3（`level.value`），只改呈现：
            // 服务端零改动，`priority` 字段一个字没动。
            TJSection(SectionHeader(3, "关注度", subtitle: "三星最关注，决定它在列表里的位置")) {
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
                                Text(level.starLabel)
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

            TJSection(SectionHeader(4, "想怎么交易", subtitle: "立项时会带过去")) {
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
                                    Text(template.pickerLabel).tag(template.id)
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
        watchStop = TJFormat.inputText(watch.watchStop)
        accountSize = TJFormat.inputText(watch.accountSize)
        riskPct = TJFormat.inputText(watch.riskPct)
        // Opening the form and pressing save must not wipe the staged entries,
        // so they come back exactly as stored.
        batches = watch.watchBatches.map { PlanTargetDraft(price: TJFormat.inputText($0.price),
                                                          ratio: TJFormat.inputText($0.ratio),
                                                          note: $0.note) }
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

        // Sizing inputs. A blank capital stays nil on purpose (the server then
        // explains why there is no share count instead of guessing one); a
        // filled but unparseable one is an error, not a silent zero.
        var stopValue: Double?
        if !watchStop.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsed = TJFormat.parseOptional(watchStop), parsed > 0 else {
                errorMessage = "止损价必须大于 0"
                Haptics.warning()
                return
            }
            stopValue = parsed
        }
        var capitalValue: Double?
        if !accountSize.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsed = TJFormat.parseOptional(accountSize), parsed > 0 else {
                errorMessage = "账户本金必须大于 0，留空表示不算数量"
                Haptics.warning()
                return
            }
            capitalValue = parsed
        }
        var riskValue: Double?
        if !riskPct.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let parsed = TJFormat.parseOptional(riskPct), parsed > 0, parsed <= 100 else {
                errorMessage = "单笔风险要填 0 到 100 之间的百分比"
                Haptics.warning()
                return
            }
            riskValue = parsed
        }

        // Staged entries: a row with only a ratio is a half-finished row, and
        // dropping it silently would quietly move the user's shares elsewhere.
        var payloadBatches: [PlanTarget] = []
        var ratioTotal = 0.0
        for (i, draft) in batches.enumerated() {
            let p = draft.price.trimmingCharacters(in: .whitespacesAndNewlines)
            let r = draft.ratio.trimmingCharacters(in: .whitespacesAndNewlines)
            if p.isEmpty && r.isEmpty && draft.note.isEmpty { continue }
            guard let price = TJFormat.parseOptional(p), price > 0 else {
                errorMessage = "第 \(i + 1) 批建仓价必须大于 0"
                Haptics.warning()
                return
            }
            var ratio = 0.0
            if !r.isEmpty {
                guard let parsed = TJFormat.parseOptional(r), parsed >= 0, parsed <= 100 else {
                    errorMessage = "第 \(i + 1) 批比例要填 0 到 100 之间"
                    Haptics.warning()
                    return
                }
                ratio = parsed
            }
            ratioTotal += ratio
            payloadBatches.append(PlanTarget(price: price, ratio: ratio, note: draft.note))
        }
        if ratioTotal > 100 {
            errorMessage = "分批建仓比例合计 \(TJFormat.num(ratioTotal))%，不能超过 100%"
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
                             strategyID: strategyID,
                             watchStop: stopValue,
                             accountSize: capitalValue,
                             riskPct: riskValue,
                             watchBatches: payloadBatches)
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
