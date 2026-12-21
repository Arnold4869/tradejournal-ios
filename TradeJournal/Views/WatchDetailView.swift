import SwiftUI

/// 关注详情：身份与区间 → 行情 + K 线 → 服务端仓位 → 关注理由 →
/// 观察日志（含按行情打点）→ 下一步（转计划 / 作废 / 恢复 / 删除）。
struct WatchDetailView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var watchID: Int

    @State private var watch: Watch?
    @State private var state: LoadState = .loading
    @State private var notice: Notice?
    @State private var sheet: WatchSheet?
    @State private var pendingAlert: WatchAlert?
    @State private var busy = false
    @State private var busyLogID: Int?
    @State private var editTarget: WatchField?
    @State private var accountSizeError: String?
    @State private var scrollTargetDate: String?

    var body: some View {
        TJPage {
            switch state {
            case .loading:
                TJLoading(count: 2, height: 130)
            case .failed(let message):
                TJErrorState(message: message, retry: {
                    reload()
                })
            case .loaded:
                if let watch = watch {
                    loadedBody(watch)
                }
            }
        }
        .navigationBarTitle(watch?.symbol ?? "关注", displayMode: .inline)
        .background(theme.ground.ignoresSafeArea())
        .refreshable {
            await load()
        }
        .onAppear {
            if watch == nil {
                reload()
            }
        }
        .sheet(item: $sheet, onDismiss: {
            editTarget = nil
            reload()
        }) { which in
            if let watch = watch {
                switch which {
                case .addLog:
                    WatchLogEntryView(watchID: watch.id)
                        .environmentObject(session)
                case .editLog(let log):
                    WatchLogEntryView(watchID: watch.id, editing: log)
                        .environmentObject(session)
                case .editWatch:
                    WatchEditView(mode: .edit(watch), scrollTo: editTarget)
                        .environmentObject(session)
                case .convert:
                    PlanEditView(mode: .convert(watch))
                        .environmentObject(session)
                case .accountSize:
                    TJAccountSizeSheet(current: watch.accountSize, onSave: { value in
                        await saveAccountSize(value, watch: watch)
                    })
                }
            }
        }
        .navigationBarItems(trailing: Button(action: {
            sheet = .editWatch
            Haptics.tap()
        }) {
            Text("编辑")
                .foregroundColor(theme.accent)
        })
        .disabled(watch == nil || busy)
        .alert(item: $pendingAlert) { alert in
            alert.build(watch: watch,
                        onDrop: { reason in drop(reason) },
                        onRestore: { restore() },
                        onDelete: { deleteWatch() },
                        onDeleteLog: { log in deleteLog(log) })
        }
    }

    @ViewBuilder
    private func loadedBody(_ watch: Watch) -> some View {
        TJBand("关注", subtitle: watch.symbol, trailing: watch.statusLabel)
        headerCard(watch)

        TJBand("行情", subtitle: "实时报价")
        TJQuotePanel(quote: watch.quote)

        TJBand("K 线", subtitle: "8 周期 · 指标 · 全屏")
        KLineCard(symbol: watch.symbol, name: watch.name, market: watch.market,
                  overlays: KOverlays.forWatch(watch),
                  scrollToDate: scrollTargetDate,
                  onConsumeScroll: { scrollTargetDate = nil })

        if let size = watch.size {
            if size.ok || !size.reason.isEmpty {
                TJBand("仓位", subtitle: "服务端按本金 × 风险 ÷ 每股风险计算")
                TJSpan(padding: TJSpace.page, bottomRule: true) {
                    VStack(alignment: .leading, spacing: TJSpace.sm) {
                        TJPositionView(size: size,
                                       batches: size.batches,
                                       accountSize: watch.accountSize,
                                       riskPct: watch.riskPct,
                                       onEditAccountSize: {
                                           accountSizeError = nil
                                           sheet = .accountSize
                                       })
                        if let accountSizeError = accountSizeError {
                            Text(accountSizeError)
                                .font(TJType.caption())
                                .foregroundColor(theme.up)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            } else if !watch.watchBatches.isEmpty {
                TJBand("分批建仓", subtitle: "未计算股数，只记录计划")
                TJSpan(padding: TJSpace.page, bottomRule: true) {
                    VStack(alignment: .leading, spacing: TJSpace.sm) {
                        ForEach(Array(watch.watchBatches.enumerated()), id: \.offset) { pair in
                            TJKVRow("第 \(pair.offset + 1) 批 · \(TJFormat.pct(pair.element.ratio))",
                                    TJFormat.price(pair.element.price)
                                    + (pair.element.note.isEmpty ? "" : " · \(pair.element.note)"),
                                    mono: true)
                        }
                    }
                }
            }
        }

        if let notice = notice {
            TJNotice(notice.message, isError: notice.isError)
        }

        TJBand("关注理由", subtitle: "触发条件与备注")
        TJSpan(padding: TJSpace.page, bottomRule: true) {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                HStack(spacing: 0) {
                    Text("触发条件 / 备注")
                        .font(TJType.label())
                        .tracking(0.4)
                        .foregroundColor(theme.ink3)
                    Spacer(minLength: 0)
                    TJPencilButton(label: "编辑触发条件与备注", action: {
                        Haptics.tap()
                        editTarget = .trigger
                        sheet = .editWatch
                    })
                }
                Text(watch.thesis.isEmpty ? "未填写" : watch.thesis)
                    .font(TJType.reading())
                    .foregroundColor(watch.thesis.isEmpty ? theme.ink3 : theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if !watch.triggerCondition.isEmpty {
                    Text("触发条件")
                        .font(TJType.label())
                        .tracking(0.4)
                        .foregroundColor(theme.ink3)
                    Text(watch.triggerCondition)
                        .font(TJType.subhead())
                        .foregroundColor(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !watch.notes.isEmpty {
                    Text("备注")
                        .font(TJType.label())
                        .tracking(0.4)
                        .foregroundColor(theme.ink3)
                    Text(watch.notes)
                        .font(TJType.readingSmall())
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if watch.status == "dropped" && !watch.droppedReason.isEmpty {
                    Text("作废原因")
                        .font(TJType.label())
                        .tracking(0.4)
                        .foregroundColor(theme.ink3)
                    Text(watch.droppedReason)
                        .font(TJType.readingSmall())
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }

        TJBand("观察日志", subtitle: "点日期可在 K 线上定位", trailing: "\(watch.logs.count) 条")
        TJSpan(padding: TJSpace.page, bottomRule: true) {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                if watch.logs.isEmpty {
                    Text("还没有记录。每天或每次看盘后记一笔，回看时才知道当时是怎么判断的。")
                        .font(TJType.subhead())
                        .foregroundColor(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: TJSpace.sm) {
                        ForEach(Array(sortedLogs(watch.logs).enumerated()), id: \.element.id) { pair in
                            if pair.offset > 0 {
                                TJRule()
                            }
                            logRow(pair.element, editable: watch.status != "dropped")
                        }
                    }
                }
                if watch.status != "dropped" {
                    Button(action: {
                        sheet = .addLog
                        Haptics.tap()
                    }) {
                        Text("＋ 加日志")
                    }
                    .buttonStyle(TJSecondaryButtonStyle())

                    Button(action: {
                        syncWatchPrice()
                    }) {
                        Text("按行情打点")
                    }
                    .buttonStyle(TJSecondaryButtonStyle())
                    .disabled(busy)
                }
            }
        }

        TJBand("下一步")
        TJSpan(padding: TJSpace.page, bottomRule: true) {
            VStack(alignment: .leading, spacing: TJSpace.sm + 2) {
                if let planID = watch.planID {
                    NavigationLink(destination: PlanDetailView(planID: planID)) {
                        Text("查看已生成的计划")
                    }
                    .buttonStyle(TJSecondaryButtonStyle())
                } else if watch.status == "converted" {
                    Text("这条关注已转为计划，但记录里没有关联的计划编号。")
                        .font(TJType.subhead())
                        .foregroundColor(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                } else if watch.status == "watching" {
                    Button(action: {
                        sheet = .convert
                        Haptics.tap()
                    }) {
                        Text("转为计划")
                    }
                    .buttonStyle(TJPrimaryButtonStyle())
                }

                if watch.status == "dropped" {
                    Button(action: {
                        pendingAlert = .restore
                    }) {
                        Text("恢复关注")
                    }
                    .buttonStyle(TJSecondaryButtonStyle())
                    .disabled(busy)
                } else if watch.planID == nil {
                    Button(action: {
                        pendingAlert = .drop
                    }) {
                        Text("作废关注")
                    }
                    .buttonStyle(TJSecondaryButtonStyle())
                    .disabled(busy)
                }

                NavigationLink(destination: TimelineView(symbol: watch.symbol,
                                                         market: watch.market,
                                                         name: watch.name)
                    .environmentObject(session)) {
                    Text("查看这只票的时间线")
                }
                .buttonStyle(TJSecondaryButtonStyle())

                Button(action: {
                    pendingAlert = .delete
                }) {
                    Text("删除关注")
                }
                .buttonStyle(TJDangerButtonStyle())
                .disabled(busy)
            }
        }
    }

    // MARK: - Header

    private func headerCard(_ watch: Watch) -> some View {
        return TJSpan(padding: TJSpace.page, bottomRule: true) {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                HStack(alignment: .firstTextBaseline, spacing: TJSpace.sm) {
                    Text(watch.name)
                        .font(TJType.title())
                        .foregroundColor(theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(2)
                    Text(watch.symbol)
                        .font(TJType.number(15, weight: .semibold))
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    TJPill(watch.statusLabel,
                           tint: watch.status == "dropped" ? theme.ink3 : theme.accent)
                }

                if let signal = watch.signal, signal.isDisplayable, signal.state != "no_range" {
                    if signal.isInRange {
                        TJPill(signal.text, tint: theme.up, filled: true)
                    } else {
                        Text(signal.text)
                            .font(TJType.number(12, weight: .regular))
                            .foregroundColor(theme.ink3)
                    }
                }

                HStack(spacing: 6) {
                    if watch.direction == "short" {
                        TJPill(watch.directionLabel, tint: theme.down)
                    }
                    if watch.market != "fund" {
                        TJPill(watch.marketLabel, tint: theme.ink2)
                    }
                    if watch.isDayTrade {
                        TJPill("T+0", tint: theme.accent)
                    }
                    if let level = PriorityLevel(rawValue: watch.priority) {
                        StarRating(level: level, size: 12)
                    }
                    Spacer(minLength: 0)
                }

                if watch.isDayTrade {
                    Text("T+0 · 可当天平仓，不受隔夜限制")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                }

                HStack(spacing: 5) {
                    Text("想怎么做")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                    Text(watch.strategyName.isEmpty ? "未选策略" : watch.strategyName)
                        .font(TJType.subheadMedium())
                        .foregroundColor(watch.strategyName.isEmpty ? theme.ink3 : theme.accent)
                    Spacer(minLength: 0)
                    TJPencilButton(label: "编辑想怎么做", action: {
                        Haptics.tap()
                        editTarget = .thesis
                        sheet = .editWatch
                    })
                }

                TJRule()

                HStack(spacing: 0) {
                    TJStat("观察区间", watch.rangeText, color: theme.ink)
                        .padding(.horizontal, 8)
                    Rectangle().fill(theme.divider).frame(width: 1, height: 30)
                    TJStat("已观察", "\(watch.watchingDays) 天", color: theme.ink)
                        .padding(.horizontal, 8)
                    Rectangle().fill(theme.divider).frame(width: 1, height: 30)
                    TJStat("日志", "\(watch.logs.count) 条", color: theme.ink)
                        .padding(.horizontal, 8)
                }
            }
        }
    }

    // MARK: - Logs

    private func logRow(_ log: WatchLog, editable: Bool) -> some View {
        return HStack(alignment: .top, spacing: TJGrid.gutter) {
            Button(action: {
                Haptics.tap()
                scrollTargetDate = log.date
            }) {
                HStack(alignment: .top, spacing: TJGrid.gutter) {
                    VStack(alignment: .leading, spacing: TJSpace.xxs) {
                        Text(log.date)
                            .font(TJType.number(12, weight: .medium))
                            .foregroundColor(theme.ink)
                        if let price = log.price {
                            Text(TJFormat.price(price))
                                .font(TJType.number(12, weight: .regular))
                                .foregroundColor(theme.ink2)
                        }
                    }
                    .frame(width: TJGrid.date, alignment: .leading)

                    Text(log.note.isEmpty ? "（无备注）" : log.note)
                        .font(TJType.readingSmall())
                        .foregroundColor(log.note.isEmpty ? theme.ink3 : theme.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
            .accessibilityLabel("在 K 线上查看 \(log.date)")

            if !editable {
                EmptyView()
            } else if busyLogID != log.id {
                Menu {
                    Button(action: {
                        Haptics.tap()
                        sheet = .editLog(log)
                    }) {
                        Label("改", systemImage: "pencil")
                    }
                    Button(role: .destructive, action: {
                        Haptics.tap()
                        pendingAlert = .deleteLog(log)
                    }) {
                        Label("删", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(theme.ink3)
                        .frame(width: 28, height: 26)
                        .contentShape(Rectangle())
                }
            } else {
                ProgressView()
                    .scaleEffect(0.7)
                    .frame(width: 32, height: 28)
            }
        }
    }

    private func sortedLogs(_ logs: [WatchLog]) -> [WatchLog] {
        return logs.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            return lhs.id > rhs.id
        }
    }

    // MARK: - Actions

    private func saveAccountSize(_ value: Double, watch: Watch) async -> String? {
        busy = true
        accountSizeError = nil
        let body = WatchBody(symbol: watch.symbol,
                             name: watch.name,
                             market: watch.market,
                             direction: watch.direction,
                             thesis: watch.thesis,
                             watchLow: watch.watchLow,
                             watchHigh: watch.watchHigh,
                             triggerCondition: watch.triggerCondition,
                             priority: watch.priority,
                             notes: watch.notes,
                             strategyID: watch.strategyID,
                             watchStop: watch.watchStop,
                             accountSize: value,
                             riskPct: watch.riskPct,
                             watchBatches: watch.watchBatches)
        do {
            let updated = try await session.api.updateWatch(id: watch.id, body: body)
            await MainActor.run {
                self.watch = updated
                busy = false
                accountSizeError = nil
            }
            return nil
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                busy = false
                accountSizeError = "账户本金没保存成功：\(message)"
            }
            return "账户本金没保存成功：\(message)"
        }
    }

    private func syncWatchPrice() {
        busy = true
        Task {
            do {
                let updated = try await session.api.syncWatchPrice(watchID: watchID)
                await MainActor.run {
                    watch = updated
                    busy = false
                    notice = .info("已按行情记录一条观察日志")
                    Haptics.success()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    busy = false
                    notice = .error(message)
                }
            }
        }
    }

    private func reload() {
        Task {
            await load()
        }
    }

    private func load() async {
        do {
            let loaded = try await session.api.watch(id: watchID)
            await MainActor.run {
                watch = loaded
                state = .loaded
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                if watch == nil {
                    state = .failed(message)
                } else {
                    notice = .error(message)
                }
            }
        }
    }

    private func drop(_ reason: String) {
        busy = true
        Task {
            do {
                let updated = try await session.api.dropWatch(id: watchID, reason: reason)
                await MainActor.run {
                    watch = updated
                    busy = false
                    notice = .info("已作废")
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    busy = false
                    notice = .error(message)
                }
            }
        }
    }

    private func restore() {
        busy = true
        Task {
            do {
                let updated = try await session.api.restoreWatch(id: watchID)
                await MainActor.run {
                    watch = updated
                    busy = false
                    notice = .info("已恢复关注")
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    busy = false
                    notice = .error(message)
                }
            }
        }
    }

    private func deleteLog(_ log: WatchLog) {
        busyLogID = log.id
        Task {
            do {
                let updated = try await session.api.deleteWatchLog(watchID: watchID, logID: log.id)
                await MainActor.run {
                    watch = updated
                    busyLogID = nil
                    notice = .info("已删除这条日志")
                    Haptics.success()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    busyLogID = nil
                    notice = .error(message)
                    Haptics.error()
                }
            }
        }
    }

    private func deleteWatch() {
        busy = true
        Task {
            do {
                try await session.api.deleteWatch(id: watchID)
                await MainActor.run {
                    busy = false
                    presentationMode.wrappedValue.dismiss()
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    busy = false
                    notice = .error(message)
                }
            }
        }
    }
}

// MARK: - Confirmations

enum WatchSheet: Identifiable {
    case addLog
    case editLog(WatchLog)
    case editWatch
    case convert
    case accountSize

    var id: String {
        switch self {
        case .addLog: return "add-log"
        case .editLog(let log): return "edit-log-\(log.id)"
        case .editWatch: return "edit-watch"
        case .convert: return "convert"
        case .accountSize: return "account-size"
        }
    }
}

enum WatchAlert: Identifiable {
    case drop
    case restore
    case delete
    case deleteLog(WatchLog)

    var id: String {
        switch self {
        case .drop: return "drop"
        case .restore: return "restore"
        case .delete: return "delete"
        case .deleteLog(let log): return "delete-log-\(log.id)"
        }
    }

    func build(watch: Watch?,
               onDrop: @escaping (String) -> Void,
               onRestore: @escaping () -> Void,
               onDelete: @escaping () -> Void,
               onDeleteLog: @escaping (WatchLog) -> Void) -> Alert {
        switch self {
        case .drop:
            return Alert(title: Text("作废这条关注？"),
                         message: Text("作废后不再出现在关注列表，但记录和日志会保留，可以随时恢复。"),
                         primaryButton: .destructive(Text("作废"), action: {
                             onDrop("手动作废")
                         }),
                         secondaryButton: .cancel(Text("取消")))
        case .restore:
            return Alert(title: Text("恢复关注？"),
                         message: Text("恢复后会重新出现在关注列表里。"),
                         primaryButton: .default(Text("恢复"), action: onRestore),
                         secondaryButton: .cancel(Text("取消")))
        case .delete:
            let symbol = watch?.symbol ?? ""
            let logs = watch?.logs.count ?? 0
            return Alert(title: Text("删除关注 \(symbol)？"),
                         message: Text("将连同 \(logs) 条观察日志一起删除，不可恢复。"),
                         primaryButton: .destructive(Text("删除"), action: onDelete),
                         secondaryButton: .cancel(Text("取消")))
        case .deleteLog(let log):
            let what = log.price.map { "\(log.date) · \(TJFormat.price($0))" } ?? log.date
            return Alert(title: Text("删除这条日志？"),
                         message: Text("\(what)\n删除后不可恢复。"),
                         primaryButton: .destructive(Text("删除"), action: {
                             onDeleteLog(log)
                         }),
                         secondaryButton: .cancel(Text("取消")))
        }
    }
}
