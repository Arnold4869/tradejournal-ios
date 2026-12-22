import SwiftUI

// MARK: - 三级：关注详情（看详情 + 记观察 / 改备注 / 删除 / 转计划）

struct ThingsWatchDetail: View {
    let watchID: Int
    @ObservedObject var store: ThingsStore

    private var api: APIClient { store.api }

    @State private var watch: Watch?
    @State private var loading = true
    @State private var errorText: String?
    @State private var message: String?
    @State private var showAddLog = false
    @State private var logPrice = ""
    @State private var logNote = ""
    @State private var savingLog = false
    @State private var converting = false
    @State private var editLog: WatchLog?
    /// 3.5.0：详情页顶部的编辑入口（老板「进去之后没有编辑的选项」）。
    @State private var showEdit = false

    var body: some View {
        ZStack {
            ThingsTheme.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if loading && watch == nil {
                        ProgressView()
                            .padding(.top, 40)
                    } else if let watch = watch {
                        content(watch)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(errorText ?? "读取关注失败")
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.up)
                            Button("重试") {
                                Haptics.tap()
                                Task { await load() }
                            }
                            .font(ThingsTheme.actionFont())
                            .foregroundColor(ThingsTheme.accent)
                        }
                        .padding(.horizontal, ThingsMetric.hPad)
                        .padding(.top, 28)
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("关注")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("编辑") {
                    Haptics.tap()
                    showEdit = true
                }
                .font(ThingsTheme.actionFont())
                .foregroundColor(ThingsTheme.accent)
            }
        }
        .tint(ThingsTheme.accent)
        // 3.6.0：底部固定动作条。三个动作互斥（按 status 只出现一个），
        // 所以这里不用 `ThingsActionBar` 的双按钮版，单独排一行。
        // 观察输入区仍然跟着这一行展开，不占正文高度。
        .safeAreaInset(edge: .bottom) {
            if let watch = watch {
                VStack(spacing: 0) {
                    ThingsDivider()
                    HStack(spacing: 16) {
                        Button(showAddLog ? "收起观察" : "＋ 记观察") {
                            // 3.6.0（P2-5）：这里原来是 select()，语义偏了——
                            // 展开输入区是「打开面板」，属于 tap；
                            // select 只用于选项切换（Picker / 分段 / 开关）。
                            Haptics.tap()
                            showAddLog.toggle()
                        }
                        .font(ThingsTheme.actionFont())
                        .foregroundColor(ThingsTheme.accent)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())

                        Spacer(minLength: 8)

                        if watch.status == "watching" {
                            Button(converting ? "处理中…" : "转为计划") {
                                Haptics.commit()
                                convertToPlan(watch)
                            }
                            .disabled(converting)
                            .font(ThingsTheme.actionFont())
                            .foregroundColor(ThingsTheme.accent)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        if watch.status == "dropped" {
                            Button("恢复关注") {
                                Haptics.commit()
                                restoreWatch()
                            }
                            .font(ThingsTheme.actionFont())
                            .foregroundColor(ThingsTheme.accent)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                    }
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.vertical, 6)
                }
                .background(ThingsTheme.background)
            }
        }
        .task {
            await load()
        }
        .sheet(item: $editLog) { log in
            ThingsLogEditSheet(api: store.api, watchID: watchID, log: log) {
                Task {
                    await load()
                    await store.load()
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            Group {
                if let watch = watch {
                    ThingsWatchEditSheet(api: store.api, watch: watch) {
                        Task {
                            await load()
                            await store.load()
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func content(_ watch: Watch) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(watch.thingsTitle)
                        .font(ThingsTheme.heroFont())
                        .foregroundColor(ThingsTheme.title)
                    ThingsMarketBadge(dayTrade: watch.dayTrade)
                }
                Text(watch.symbol)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
            }
            .padding(.horizontal, ThingsMetric.hPad)
            .padding(.top, 12)
            .padding(.bottom, 8)

            // 3.5.0：状态/方向/市场/关注度/区间/触发条件这一批「设置项」
            // 老板说多余，且没填时会显示一列「—」。这里只留有信息量的三条，
            // 且都判空。状态已经在标题下面那行小字里。
            if watch.triggerCondition.isEmpty == false {
                ThingsInfoRow(label: "触发条件", value: watch.triggerCondition)
            }
            if watch.watchingDays > 0 {
                ThingsInfoRow(label: "已关注", value: "\(watch.watchingDays) 天")
            }
            if !watch.strategyName.isEmpty {
                ThingsInfoRow(label: "策略", value: watch.strategyName)
            }

            // 3.4.0：详情页带 K 线（复用 KLineChart，白底蓝线配色）。
            // 3.5.0：去掉 caption（「T+0 标的，当日可平」）。
            ThingsKLineBlock(api: api,
                             symbol: watch.symbol,
                             name: watch.thingsTitle,
                             market: watch.market)
            if !watch.thesis.isEmpty || !watch.notes.isEmpty {
                ThingsSectionTitle(title: "关注理由")
                if !watch.thesis.isEmpty {
                    ThingsFieldBlock(label: "理由", value: watch.thesis)
                        .padding(.horizontal, ThingsMetric.hPad)
                }
                if !watch.notes.isEmpty {
                    ThingsFieldBlock(label: "备注", value: watch.notes)
                        .padding(.horizontal, ThingsMetric.hPad)
                        .padding(.top, 8)
                }
            }

            if let message = message {
                Text(message)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.accent)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 10)
            }

            // 3.6.0：「该挪位置的挪」。原来「＋ 记观察 / 转为计划 / 恢复关注」
            // 这一行在正文里，位置在 K 线 + 关注理由 + 备注之后——关注理由写得越长，
            // 按钮越往屏幕外跑，正是老板说的「费劲」。现在整行挪到 `.safeAreaInset`
            // 的底部固定条，和计划详情 / 档案详情同一套写法。
            if showAddLog {
                VStack(alignment: .leading, spacing: 10) {
                    ThingsTextFieldRow(label: "现价", placeholder: "0",
                                       text: $logPrice, keyboard: .decimalPad)
                    ThingsTextFieldRow(label: "观察内容", placeholder: "写点什么", text: $logNote)
                    ThingsPrimaryButton(title: savingLog ? "保存中…" : "保存观察",
                                        disabled: savingLog) {
                        addLog()
                    }
                }
                .padding(.horizontal, ThingsMetric.hPad)
                .padding(.top, 10)
            }

            if let errorText = errorText {
                Text(errorText)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.up)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 10)
            }

            ThingsSectionTitle(title: "观察日志")
            if watch.logs.isEmpty {
                Text("暂无观察")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.bottom, 12)
            } else {
                VStack(spacing: 0) {
                    ForEach(watch.logs) { log in
                        logRow(log)
                    }
                }
                .padding(.horizontal, ThingsMetric.hPad)
            }
        }
    }

    private func logRow(_ log: WatchLog) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(log.date) · 现价 \(TJFormat.price(log.price))")
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.secondary)
                Text(log.note.isEmpty ? ThingsTheme.dash : log.note)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Menu {
                Button("改备注") {
                    Haptics.tap()
                    editLog = log
                }
                Button(role: .destructive) {
                    Haptics.commit()
                    deleteLog(log)
                } label: {
                    Text("删除观察")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(ThingsTheme.iconFont(15, weight: .semibold))
                    .foregroundColor(ThingsTheme.secondary)
                    // 3.6.0：命中区 28→32（下限 30）。
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Rectangle().fill(ThingsTheme.divider).frame(height: 1)
        }
    }

    // MARK: 动作

    private func load() async {
        do {
            let result = try await api.watch(id: watchID)
            await MainActor.run {
                watch = result
                loading = false
                errorText = nil
            }
        } catch {
            await MainActor.run {
                if watch == nil {
                    watch = store.watches.first(where: { $0.id == watchID })
                }
                loading = false
                if watch == nil {
                    errorText = thingsErrorText(error)
                }
            }
        }
    }

    private func addLog() {
        let text = logNote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            errorText = "请填写观察内容"
            return
        }
        savingLog = true
        errorText = nil
        let price = TJFormat.parseNumber(logPrice)
        let body = WatchLogBody(date: TJDate.day(Date()), price: price, note: text)
        Task {
            do {
                _ = try await api.addWatchLog(id: watchID, body: body)
                await MainActor.run {
                    savingLog = false
                    logNote = ""
                    logPrice = ""
                    showAddLog = false
                }
                await load()
                await store.load()
            } catch {
                await MainActor.run {
                    savingLog = false
                    errorText = thingsErrorText(error)
                }
            }
        }
    }

    private func deleteLog(_ log: WatchLog) {
        Task {
            do {
                _ = try await api.deleteWatchLog(watchID: watchID, logID: log.id)
                await load()
                await store.load()
            } catch {
                await MainActor.run {
                    errorText = thingsErrorText(error)
                }
            }
        }
    }

    private func convertToPlan(_ watch: Watch) {
        converting = true
        errorText = nil
        let body = PlanBody(
            symbol: watch.symbol, name: watch.name, market: watch.market,
            direction: watch.direction, strategyID: watch.strategyID, timeframe: "1D",
            planEntry: "", planStop: watch.watchStop, planTargets: [], planSize: "",
            riskPct: watch.riskPct, accountSize: watch.accountSize,
            planBatches: watch.watchBatches, dayTrade: watch.dayTrade,
            thesis: watch.thesis, invalidation: "", worstCase: "",
            psychScore: nil, mood: [], psychAnswers: [:], checklistAnswers: [:]
        )
        Task {
            do {
                _ = try await api.convertWatch(id: watch.id, body: body)
                await MainActor.run {
                    converting = false
                    message = "已转为计划"
                }
                await load()
                await store.load()
            } catch {
                await MainActor.run {
                    converting = false
                    errorText = thingsErrorText(error)
                }
            }
        }
    }

    private func restoreWatch() {
        Task {
            do {
                _ = try await api.restoreWatch(id: watchID)
                await load()
                await store.load()
            } catch {
                await MainActor.run {
                    errorText = thingsErrorText(error)
                }
            }
        }
    }
}

// MARK: - 编辑关注（3.5.0）

/// 关注编辑。老板：「现在已经有的这些关注的或者说计划的，你进去之后没有
/// 编辑的选项，没法编辑。」入口有两处：列表长按悬浮框、详情页导航栏。
///
/// 写的是 `PATCH /watches/{id}`（`APIClient.updateWatch`），提交 `WatchBody`。
/// 服务端把「缺字段」当「别动这一列」，所以 T+0 传 nil（不在界面上改它：
/// 那是标的固有属性，不是用户偏好）。策略用 `strategyID` 原样带回，
/// 不清空也不新建。
struct ThingsWatchEditSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    let api: APIClient
    let watch: Watch
    let onSaved: () -> Void

    @State private var name = ""
    @State private var thesis = ""
    @State private var notes = ""
    @State private var triggerCondition = ""
    @State private var lowText = ""
    @State private var highText = ""
    @State private var direction = "long"
    @State private var priority = 2
    @State private var saving = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ZStack {
                ThingsTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(watch.thingsTitle)
                                .font(ThingsTheme.titleFont())
                                .foregroundColor(ThingsTheme.title)
                            ThingsDayTradeMark(dayTrade: watch.dayTrade)
                            Text(watch.symbol)
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.secondary)
                        }

                        ThingsTextFieldRow(label: "名称", placeholder: "标的名称（可留空）",
                                           text: $name)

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
                            // 3.6.0：换方向 / 关注度都是选项切换，挂 select。
                            .onChange(of: direction) { _ in Haptics.select() }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("关注度")
                                .font(ThingsTheme.tinyFont())
                                .foregroundColor(ThingsTheme.secondary)
                            Picker("关注度", selection: $priority) {
                                ForEach(PriorityLevel.allCases) { level in
                                    Text(level.label).tag(level.value)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .onChange(of: priority) { _ in Haptics.select() }
                        }

                        ThingsTextFieldRow(label: "区间下限", placeholder: "可留空",
                                           text: $lowText, keyboard: .decimalPad)
                        ThingsTextFieldRow(label: "区间上限", placeholder: "可留空",
                                           text: $highText, keyboard: .decimalPad)
                        ThingsTextFieldRow(label: "触发条件", placeholder: "可留空",
                                           text: $triggerCondition)

                        ThingsTextArea(label: "关注理由", placeholder: "为什么关注它",
                                       text: $thesis, minHeight: 90)
                        ThingsTextArea(label: "备注", placeholder: "可留空",
                                       text: $notes, minHeight: 70)

                        if let errorText = errorText {
                            Text(errorText)
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.up)
                        }

                        ThingsPrimaryButton(title: saving ? "保存中…" : "保存",
                                            disabled: saving) {
                            save()
                        }
                    }
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("编辑关注")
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
            .onAppear {
                name = watch.name
                thesis = watch.thesis
                notes = watch.notes
                triggerCondition = watch.triggerCondition
                lowText = watch.watchLow.map { TJFormat.inputText($0) } ?? ""
                highText = watch.watchHigh.map { TJFormat.inputText($0) } ?? ""
                direction = watch.direction
                priority = watch.priority >= 1 && watch.priority <= 3 ? watch.priority : 2
            }
        }
        .tint(ThingsTheme.accent)
        .preferredColorScheme(.light)
    }

    private func save() {
        saving = true
        errorText = nil
        let body = WatchBody(
            symbol: watch.symbol,
            name: name,
            market: watch.market,
            direction: direction,
            thesis: thesis,
            watchLow: TJFormat.parseOptional(lowText),
            watchHigh: TJFormat.parseOptional(highText),
            triggerCondition: triggerCondition,
            priority: priority,
            notes: notes,
            strategyID: watch.strategyID,
            watchStop: watch.watchStop,
            accountSize: watch.accountSize,
            riskPct: watch.riskPct,
            watchBatches: watch.watchBatches,
            // nil = 不改这一列（PATCH 语义）。T+0 是标的属性，不在这里改。
            dayTrade: nil)
        Task {
            do {
                _ = try await api.updateWatch(id: watch.id, body: body)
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

// MARK: - 观察日志改备注

struct ThingsLogEditSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    let api: APIClient
    let watchID: Int
    let log: WatchLog
    let onSaved: () -> Void

    @State private var priceText = ""
    @State private var note = ""
    @State private var saving = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ZStack {
                ThingsTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ThingsTextFieldRow(label: "现价", placeholder: "0",
                                           text: $priceText, keyboard: .decimalPad)
                        ThingsTextFieldRow(label: "备注", placeholder: "—", text: $note)
                        if let errorText = errorText {
                            Text(errorText)
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.up)
                        }
                        ThingsPrimaryButton(title: saving ? "保存中…" : "保存",
                                            disabled: saving) {
                            save()
                        }
                    }
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 12)
                }
            }
            .navigationTitle("改备注")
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
            .onAppear {
                priceText = TJFormat.inputText(log.price)
                note = log.note
            }
        }
        .tint(ThingsTheme.accent)
        .preferredColorScheme(.light)
    }

    private func save() {
        saving = true
        errorText = nil
        let date = log.date.isEmpty ? TJDate.day(Date()) : log.date
        let body = WatchLogBody(date: date, price: TJFormat.parseNumber(priceText), note: note)
        Task {
            do {
                _ = try await api.updateWatchLog(watchID: watchID, logID: log.id, body: body)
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
