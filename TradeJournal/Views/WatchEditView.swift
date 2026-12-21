import SwiftUI

/// 关注编辑页的定位锚点。
enum WatchField: String, Identifiable {
    case thesis
    case trigger

    var id: String { return rawValue }
}

/// 新建 / 编辑关注记录。仓位数量只由服务端计算；表单不做本地公式估算。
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
    var scrollTo: WatchField? = nil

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
    @State private var strategyID: Int?
    @State private var templates: [StrategyTemplate] = []
    @State private var isLoadingTemplates = true
    @State private var danglingStrategyID: Int?
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var didSeed = false

    @State private var watchStop = ""
    @State private var accountSize = ""
    @State private var riskPct = ""
    @State private var batches: [PlanTargetDraft] = []

    var body: some View {
        NavigationView {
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

    private var identityLocked: Bool {
        guard case .edit(let watch) = mode else { return false }
        return watch.statusEnum == .converted
    }

    private var selectedTemplate: StrategyTemplate? {
        guard let strategyID = strategyID else { return nil }
        return templates.first(where: { $0.id == strategyID })
    }

    private var recordedDayTrade: Bool? {
        if case .edit(let watch) = mode { return watch.dayTrade }
        return nil
    }

    private func inputBox(_ placeholder: String, text: Binding<String>) -> some View {
        return TextField(placeholder, text: text)
            .keyboardType(.decimalPad)
            .font(TJType.number(13, weight: .regular))
            .padding(.horizontal, TJSpace.sm)
            .padding(.vertical, TJSpace.sm)
            .background(Rectangle().fill(theme.ground))
            .overlay(Rectangle().stroke(theme.divider, lineWidth: 1))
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

    private func loadTemplates() {
        guard templates.isEmpty else { return }
        isLoadingTemplates = true
        Task {
            do {
                let response = try await session.api.templates()
                await MainActor.run {
                    templates = response.templates
                    isLoadingTemplates = false
                    if let id = strategyID,
                       !templates.contains(where: { $0.id == id }) {
                        strategyID = nil
                        danglingStrategyID = id
                    }
                }
            } catch {
                await MainActor.run {
                    isLoadingTemplates = false
                }
            }
        }
    }

    private var formContent: some View {
        TJPage {
            TJBand("标的")
            TJSpan(padding: TJSpace.page, bottomRule: true) {

                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        SymbolSearchField(symbol: $symbol, name: $name, market: $market)
                            .environmentObject(session)
                            .disabled(identityLocked)
                        TJField("名称", placeholder: "宁德时代", text: $name)
                            .disabled(identityLocked)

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
                            .onChange(of: market) { _ in Haptics.select() }
                            .disabled(identityLocked)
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
                                .disabled(identityLocked)
                        }

                        if identityLocked {
                            TJNotice("已立项：代码、名称、市场和方向跟随计划，不能再改。理由、区间、优先级和备注仍然可以改。")
                        }
                    }
                
            }

            TJBand("观察什么")
            TJSpan(padding: TJSpace.page, bottomRule: true) {

                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        TJField("关注理由", placeholder: "等右侧确认", text: $thesis, multiline: true)
                            .id(WatchField.thesis)
                        TJField("触发条件", placeholder: "放量突破 185", text: $trigger, multiline: true)
                            .id(WatchField.trigger)
                        HStack(spacing: TJSpace.md) {
                            TJField("区间下沿", placeholder: "180", text: $low, keyboard: .decimalPad)
                            TJField("区间上沿", placeholder: "190", text: $high, keyboard: .decimalPad)
                        }
                    }
                
            }

            TJBand("仓位", subtitle: "和计划用同一套服务端算法")
            TJSpan(padding: TJSpace.page, bottomRule: true) {

                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        HStack(spacing: TJSpace.md) {
                            TJField("止损价", placeholder: "175", text: $watchStop, keyboard: .decimalPad)
                            TJField("单笔风险 %", placeholder: "1", text: $riskPct, keyboard: .decimalPad)
                        }
                        TJField("账户本金", placeholder: "例如 300000", text: $accountSize,
                                keyboard: .decimalPad,
                                hint: "填了才能算「买多少股」。这是整个账户的总资金，不是这一笔要投的钱。")

                        if case .edit(let watch) = mode,
                           let size = watch.size,
                           size.ok || !size.reason.isEmpty {
                            TJRule()
                            TJPositionView(size: size,
                                           batches: size.batches,
                                           accountSize: watch.accountSize,
                                           riskPct: watch.riskPct,
                                           onEditAccountSize: nil)
                            Text("以上为上次保存时服务端计算的结果，保存后会按新值刷新。")
                                .font(TJType.caption())
                                .foregroundColor(theme.ink3)
                        } else {
                            Text("保存后由服务端按区间中价、止损、风险 % 与本金计算仓位数量。")
                                .font(TJType.caption())
                                .foregroundColor(theme.ink3)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        TJRule()
                        HStack {
                            Text("分批建仓")
                                .font(TJType.captionMedium())
                                .foregroundColor(theme.ink3)
                            Spacer()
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

            TJBand("关注度", subtitle: "三星最关注，决定它在列表里的位置")
            TJSpan(padding: TJSpace.page, bottomRule: true) {

                    HStack(spacing: TJSpace.sm) {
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
                                        RoundedRectangle(cornerRadius: TJRadius.control, style: .continuous)
                                            .fill(priority == level.value ? theme.accent : theme.ground)
                                    )
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                
            }

            TJBand("想怎么交易", subtitle: "立项时会带过去")
            TJSpan(padding: TJSpace.page, bottomRule: true) {

                    VStack(alignment: .leading, spacing: TJSpace.sm) {
                        if isLoadingTemplates {
                            Text("加载策略中…")
                                .font(TJType.subhead())
                                .foregroundColor(theme.ink3)
                        } else if templates.isEmpty {
                            Text("还没有策略模板，可以先在「设置 → 策略管理」新建，之后再回来选")
                                .font(TJType.subhead())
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

                            if let template = selectedTemplate, !template.description.isEmpty {
                                Text(template.description)
                                    .font(TJType.subhead())
                                    .foregroundColor(theme.ink2)
                            }
                            if let template = selectedTemplate, !template.entryCriteria.isEmpty {
                                VStack(alignment: .leading, spacing: TJSpace.xs) {
                                    ForEach(template.entryCriteria.prefix(4)) { item in
                                        HStack(alignment: .top, spacing: 5) {
                                            Text("·")
                                            Text(item.label)
                                        }
                                        .font(TJType.subhead())
                                        .foregroundColor(theme.ink2)
                                    }
                                }
                            }
                        }
                        if let id = danglingStrategyID {
                            TJNotice("原关联的策略已删除（#\(id)），保存后会清掉关联，可在这里重新选一个。",
                                     isError: true)
                        }
                    }
                
            }

            TJSpan(padding: TJSpace.page, bottomRule: true) {
                TJField("备注", placeholder: "可选", text: $notes, multiline: true)
            }

            if let errorMessage = errorMessage {
                TJNotice(errorMessage, isError: true)
            }

            VStack(alignment: .leading, spacing: TJSpace.sm) {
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

                Button(action: {
                    presentationMode.wrappedValue.dismiss()
                }) {
                    Text("取消")
                }
                .buttonStyle(TJSecondaryButtonStyle())
            }
            .padding(.horizontal, TJSpace.page)
            .padding(.top, TJSpace.sm)
            .padding(.bottom, TJSpace.lg)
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
