import SwiftUI

/// Watch detail: observation-log timeline, add-log sheet, convert-to-plan and
/// drop / restore actions.
struct WatchDetailView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.presentationMode) private var presentationMode

    var watchID: Int

    @State private var watch: Watch?
    @State private var state: LoadState = .loading
    @State private var notice: Notice?
    /// Every sheet on this screen goes through ONE binding. Stacking several
    /// `.sheet` modifiers on the same view is the same class of bug as stacking
    /// `.alert`s: SwiftUI keeps only the last one and the others silently stop
    /// presenting.
    @State private var sheet: WatchSheet?
    @State private var pendingAlert: WatchAlert?
    @State private var busy = false
    /// Which log row is mid-delete, so only that row shows a spinner.
    @State private var busyLogID: Int?

    var body: some View {
        PageScroll {
            switch state {
            case .loading:
                LoadingCards(count: 2, height: 130)
            case .failed(let message):
                ErrorBanner(message: message, retry: {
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
                    WatchEditView(mode: .edit(watch))
                        .environmentObject(session)
                case .convert:
                    PlanEditView(mode: .convert(watch))
                        .environmentObject(session)
                }
            }
        }
        .navigationBarItems(trailing: Button(action: {
            sheet = .editWatch
            Haptics.tap()
        }) {
            Text("编辑")
                .foregroundColor(theme.accent)
        }
        .disabled(watch == nil || busy))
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
        TJSectionGroup {
            FloatingCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        // 1.15.0：与列表行同一套层次——名称 24 bold 是主信息，
                        // 代码 17 semibold 等宽退回次要。顺序仍是「代码 → 名称」。
                        Text(watch.symbol)
                            .font(.system(size: 17, weight: .semibold, design: .monospaced))
                            .foregroundColor(theme.ink2)
                            .layoutPriority(1)
                        Text(watch.name)
                            .font(.system(size: 24, weight: .bold))
                            .foregroundColor(theme.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .layoutPriority(2)
                        Spacer(minLength: 4)
                        Pill(watch.statusLabel,
                             tint: watch.status == "dropped" ? theme.ink3 : theme.accent)
                    }
                    // 现价离区间多远（服务端算好的 signal）。和列表同一套规则：
                    // 到位用强调色胶囊，其余中性灰，空占位不画。
                    SignalTag(watch.signal, size: 12)
                    HStack(spacing: 6) {
                        Pill(watch.directionLabel, tint: watch.direction == "long" ? theme.up : theme.down)
                        Pill(watch.marketLabel, tint: theme.ink2)
                        if PriorityLevel(rawValue: watch.priority) != nil {
                            Pill(watch.priorityLabel, tint: theme.up)
                        }
                        Spacer(minLength: 0)
                    }
                    // The strategy is picked while it is still an idea, so it
                    // belongs up here with the identity, not buried in the form.
                    if !watch.strategyName.isEmpty {
                        HStack(spacing: 5) {
                            Text("想怎么做")
                                .font(.system(size: 11))
                                .foregroundColor(theme.ink3)
                            Text(watch.strategyName)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(theme.accent)
                        }
                    }
                    Hairline()
                    HStack(alignment: .top, spacing: 8) {
                        MetricCell("观察区间", watch.rangeText, color: theme.ink)
                        MetricCell("已观察", "\(watch.watchingDays) 天", color: theme.ink)
                        MetricCell("日志", "\(watch.logs.count) 条", color: theme.ink)
                    }
                }
            }
        }

        TJSectionGroup {
            QuotePanel(quote: watch.quote)
        }

        // 观察区间和带价格的日志直接画在 K 线上：
        // 「等它跌到 1480」这种判断，看一眼图上离得多远比读日志清楚。
        TJSectionGroup {
            KLineCard(symbol: watch.symbol, name: watch.name, market: watch.market,
                      overlays: KOverlays.forWatch(watch))
        }

        // The size block, same view a plan uses. Rendered whenever the server
        // has an answer *or* a reason: "0 股" alone would read as "buy
        // nothing" instead of "tell me your capital first".
        if let size = watch.size {
            if size.ok || !size.reason.isEmpty {
                TJSectionGroup {
                    PositionCard(size: PositionMath.from(size),
                                 batches: size.batches,
                                 accountSize: watch.accountSize,
                                 riskPct: watch.riskPct)
                }
            } else if !watch.watchBatches.isEmpty {
                // Older server: no size block, but the staged entries are still
                // worth showing as the user entered them.
                TJSectionGroup {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("分批建仓")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(theme.ink3)
                            ForEach(Array(watch.watchBatches.enumerated()), id: \.offset) { pair in
                                KeyValueRow("第 \(pair.offset + 1) 批 · \(TJFormat.pct(pair.element.ratio))",
                                            TJFormat.price(pair.element.price)
                                            + (pair.element.note.isEmpty ? "" : " · \(pair.element.note)"),
                                            mono: true)
                            }
                        }
                    }
                }
            }
        }

        if let notice = notice {
            TJSectionGroup {
                InlineNotice(notice.message, isError: notice.isError)
                    .padding(.horizontal, 4)
            }
        }

        TJSection(SectionHeader(1, "关注理由")) {
            FloatingCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(watch.thesis.isEmpty ? "未填写" : watch.thesis)
                        .font(.system(size: 13, design: .serif))
                        .foregroundColor(watch.thesis.isEmpty ? theme.ink3 : theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !watch.triggerCondition.isEmpty {
                        Text("触发条件")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(theme.ink3)
                        Text(watch.triggerCondition)
                            .font(.system(size: 13))
                            .foregroundColor(theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !watch.notes.isEmpty {
                        Text("备注")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(theme.ink3)
                        Text(watch.notes)
                            .font(.system(size: 12, design: .serif))
                            .foregroundColor(theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if watch.status == "dropped" && !watch.droppedReason.isEmpty {
                        Text("作废原因")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(theme.ink3)
                        Text(watch.droppedReason)
                            .font(.system(size: 12, design: .serif))
                            .foregroundColor(theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }

        TJSection(SectionHeader(2, "观察日志", subtitle: "\(watch.logs.count) 条")) {
            FloatingCard {
                VStack(alignment: .leading, spacing: 12) {
                    if watch.logs.isEmpty {
                        Text("还没有记录。每天或每次看盘后记一笔，回看时才知道当时是怎么判断的。")
                            .font(.system(size: 12))
                            .foregroundColor(theme.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        // Keyed by log id, not enumeration offset: after a
                        // delete every later row would otherwise renumber and
                        // SwiftUI animates the wrong ones.
                        ForEach(Array(sortedLogs(watch.logs).enumerated()), id: \.element.id) { pair in
                            if pair.offset > 0 {
                                Hairline()
                            }
                            logRow(pair.element, editable: watch.status != "dropped")
                        }
                    }
                    if watch.status != "dropped" {
                        Button(action: {
                            sheet = .addLog
                            Haptics.tap()
                        }) {
                            Text("＋ 加日志")
                        }
                        .buttonStyle(SecondaryButtonStyle())

                        // One tap appends a log entry carrying the live price,
                        // written server-side so the app never guesses a number.
                        Button(action: {
                            syncPrice(watch)
                        }) {
                            Text(syncTitle(watch))
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(busy || !(watch.quote?.hasPrice ?? false))
                    }
                }
            }
        }

        TJSection(SectionHeader(3, "下一步")) {
            FloatingCard {
                VStack(alignment: .leading, spacing: 10) {
                    if let planID = watch.planID {
                        NavigationLink(destination: PlanDetailView(planID: planID)) {
                            Text("查看已生成的计划")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    } else if watch.status == "converted" {
                        // 已立项但记录里没有 plan_id：正常不该发生（服务端转计划时
                        // 会写回 plan_id），真遇到就是数据不一致。这里明确说一句，
                        // 而不是让两个按钮一起消失、页面看起来像坏了。
                        // 不提供「再转一次」的入口——那会在服务端造出第二个计划。
                        Text("这条关注已转为计划，但记录里没有关联的计划编号。")
                            .font(.system(size: 12))
                            .foregroundColor(theme.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if watch.status == "watching" {
                        Button(action: {
                            sheet = .convert
                            Haptics.tap()
                        }) {
                            Text("转为计划")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }

                    if watch.status == "dropped" {
                        Button(action: {
                            pendingAlert = .restore
                        }) {
                            Text("恢复关注")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(busy)
                    } else if watch.planID == nil {
                        Button(action: {
                            pendingAlert = .drop
                        }) {
                            Text("作废关注")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(busy)
                    }

                    Button(action: {
                        pendingAlert = .delete
                    }) {
                        Text("删除关注")
                    }
                    .buttonStyle(DestructiveButtonStyle())
                    .disabled(busy)
                }
            }
        }
    }

    private func syncTitle(_ watch: Watch) -> String {
        if let quote = watch.quote, quote.hasPrice {
            return "按行情记录快照（\(TJFormat.price(quote.last))）"
        }
        return "暂无行情，快照不可用"
    }

    private func syncPrice(_ watch: Watch) {
        busy = true
        Task {
            do {
                let updated = try await session.api.syncWatchPrice(watchID: watch.id)
                await MainActor.run {
                    self.watch = updated
                    busy = false
                    notice = .info("已按行情记录一条快照")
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

    /// `editable` mirrors the "＋ 加日志" rule: a dropped watch is a closed
    /// record, so its logs cannot be changed either.
    private func logRow(_ log: WatchLog, editable: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(log.date)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundColor(theme.ink)
                if let price = log.price {
                    Text(TJFormat.price(price))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(theme.ink2)
                }
            }
            .frame(width: 86, alignment: .leading)

            Text(log.note.isEmpty ? "（无备注）" : log.note)
                .font(.system(size: 12, design: .serif))
                .foregroundColor(log.note.isEmpty ? theme.ink3 : theme.ink)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            // Logs were append-only: a typo in the price or the date was
            // permanent. Edit reuses the same form; delete asks first.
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
                        .frame(width: 32, height: 28)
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

/// Everything this screen can present, in one enum, because only one `.sheet`
/// is allowed per view.
enum WatchSheet: Identifiable {
    case addLog
    case editLog(WatchLog)
    case editWatch
    case convert

    var id: String {
        switch self {
        case .addLog: return "add-log"
        case .editLog(let log): return "edit-log-\(log.id)"
        case .editWatch: return "edit-watch"
        case .convert: return "convert"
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
