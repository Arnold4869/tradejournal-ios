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
                                Task { await load() }
                            }
                            .font(.system(size: 15, weight: .medium))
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
        .tint(ThingsTheme.accent)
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
    }

    @ViewBuilder
    private func content(_ watch: Watch) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(watch.thingsTitle)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(ThingsTheme.title)
                    ThingsMarketBadge(dayTrade: watch.isDayTrade)
                }
                Text(watch.symbol)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
            }
            .padding(.horizontal, ThingsMetric.hPad)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ThingsInfoRow(label: "状态", value: watch.statusLabel)
            ThingsInfoRow(label: "方向", value: watch.directionLabel)
            ThingsInfoRow(label: "市场", value: watch.marketLabel)
            ThingsInfoRow(label: "关注度", value: watch.priorityLabel)
            ThingsInfoRow(label: "区间", value: watch.rangeText)
            ThingsInfoRow(label: "触发条件", value: watch.triggerCondition.isEmpty ? ThingsTheme.dash : watch.triggerCondition)
            ThingsInfoRow(label: "已关注", value: "\(watch.watchingDays) 天")
            if !watch.strategyName.isEmpty {
                ThingsInfoRow(label: "策略", value: watch.strategyName)
            }

            // 3.4.0：详情页带 K 线（复用 KLineChart，白底蓝线配色）。
            ThingsKLineBlock(api: api,
                             symbol: watch.symbol,
                             name: watch.thingsTitle,
                             market: watch.market,
                             caption: watch.isDayTrade ? "T+0 标的，当日可平" : "")
            ThingsSectionTitle(title: "关注理由")
            ThingsFieldBlock(label: "理由", value: watch.thesis)
                .padding(.horizontal, ThingsMetric.hPad)
            ThingsFieldBlock(label: "备注", value: watch.notes)
                .padding(.horizontal, ThingsMetric.hPad)
                .padding(.top, 8)

            if let message = message {
                Text(message)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.accent)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 10)
            }

            HStack(spacing: 16) {
                Button(showAddLog ? "收起观察" : "＋ 记观察") {
                    showAddLog.toggle()
                }
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(ThingsTheme.accent)

                if watch.status == "watching" {
                    Button(converting ? "处理中…" : "转为计划") {
                        convertToPlan(watch)
                    }
                    .disabled(converting)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(ThingsTheme.accent)
                }
                if watch.status == "dropped" {
                    Button("恢复关注") {
                        restoreWatch()
                    }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(ThingsTheme.accent)
                }
            }
            .padding(.horizontal, ThingsMetric.hPad)
            .padding(.top, 14)

            if showAddLog {
                VStack(alignment: .leading, spacing: 10) {
                    ThingsTextFieldRow(label: "现价（可留空）", placeholder: "0",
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
                Button("改备注") { editLog = log }
                Button(role: .destructive) {
                    deleteLog(log)
                } label: {
                    Text("删除观察")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(ThingsTheme.secondary)
                    .frame(width: 28, height: 28)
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
                    message = "已转为计划，可在「计划」里查看"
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
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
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
