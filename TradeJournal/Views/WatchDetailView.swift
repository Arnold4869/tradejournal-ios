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
    /// 1.18.0：小笔点进来时编辑页开在哪一块。nil = 从头开始。
    @State private var editTarget: WatchField?
    /// 1.18.0：本金 PATCH 失败时的可见提示（在仓位卡下方原地显示）。
    @State private var accountSizeError: String?
    /// 1.19.0：点日志行后要「联动」到的日期，透传给 K 线。
    ///
    /// nil = 没有待处理的定位请求。K 线消费掉之后会回调把它清回 nil
    /// （`KLineChart.onConsumeScroll`），否则同一个日期再点一次不会触发
    /// `onChange(of:)`——那是「点第二下没反应」的经典写法。
    @State private var scrollTargetDate: String?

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
            // 1.18.0：小笔目标只对「这一次打开」有效，关掉就清。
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
                    // 1.18.0：本金入口。和计划详情用同一个输入框组件，
                    // 同样走「等请求结束才关」的协议（见 PlanDetailView 注释）。
                    AccountSizeSheet(current: watch.accountSize, onSave: { value in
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
                        // 代码 17 semibold 等宽退回次要。
                        // 1.19.0：顺序改成「名在前、码在后」（老板要求，样式不动），
                        // 代码加 `fixedSize` 保证它总被完整显示。
                        Text(watch.name)
                            .font(.system(size: 24, weight: .bold))
                            .foregroundColor(theme.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .layoutPriority(2)
                        Text(watch.symbol)
                            .font(.system(size: 17, weight: .semibold, design: .monospaced))
                            .foregroundColor(theme.ink2)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                        Spacer(minLength: 4)
                        Pill(watch.statusLabel,
                             tint: watch.status == "dropped" ? theme.ink3 : theme.accent)
                    }
                    // 现价离区间多远（服务端算好的 signal）。和列表同一套规则：
                    // 到位用强调色胶囊，其余中性灰。1.20.0：区间没填时
                    // （no_range）详情页不再渲染「未设区间」那行灰字——
                    // 老板：「点开进入详情里，不要在上边有那行"未设区间"」。
                    // 区间没填不需要提醒；in_range / below / above 仍照常显示。
                    if let signal = watch.signal, signal.state != "no_range" {
                        SignalTag(signal, size: 12)
                    }
                    HStack(spacing: 6) {
                        // 1.19.0：做多是默认值，不再标出来；只有做空才显示
                        // （见 PlanDetailView.headerCard 的注释）。
                        if watch.direction == "short" {
                            Pill(watch.directionLabel, tint: theme.down)
                        }
                        // 1.19.0：同上——基金不标（见 PlanDetailView.headerCard）。
                        if watch.market != "fund" {
                            Pill(watch.marketLabel, tint: theme.ink2)
                        }
                        // 1.19.0：T+0（当天可平）。只在 true 时出现。
                        // 1.21.0：改读 isDayTrade —— 服务端字段缺失时用本地兜底。
                        if watch.isDayTrade {
                            Pill("T+0", tint: theme.accent)
                        }
                        // 1.19.0：优先级「高/中/低」文字 pill → 关注度星星
                        // （老板：「关注度高用三星，低的话用一星」）。
                        // 解析不出来（服务端给了 0 之类的脏值）就不渲染——
                        // fallback 成 1 星等于编造一个「低关注」。
                        if let level = PriorityLevel(rawValue: watch.priority) {
                            StarRating(level: level, size: 12)
                        }
                        Spacer(minLength: 0)
                    }
                    // 1.21.0（P1-5）：同 PlanDetailView——T+0 只在详情页补一句
                    // 「所以呢」；T+1 标的不显示，详情页不提醒 T+1。
                    if watch.isDayTrade {
                        Text("T+0 · 可当天平仓，不受隔夜限制")
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)
                    }
                    // The strategy is picked while it is still an idea, so it
                    // belongs up here with the identity, not buried in the form.
                    //
                    // 1.18.0：原来整行只在 `strategyName` 非空时渲染，于是
                    // 「还没选策略」时这一块根本不存在——小笔也就无处可挂。
                    // 现在恒定渲染：没选就写「未选」，小笔永远可达。
                    // 子视图数量恒定，不会因为选了策略而让卡片高度跳变。
                    HStack(spacing: 5) {
                        Text("想怎么做")
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)
                        Text(watch.strategyName.isEmpty ? "未选策略" : watch.strategyName)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(watch.strategyName.isEmpty ? theme.ink3 : theme.accent)
                        Spacer(minLength: 0)
                        editPencil(label: "编辑想怎么做") {
                            openEditor(.thesis)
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
        // 1.19.0：点下面任意一条日志 → 图跳到那一天（设光标，见 KLineChart）。
        TJSectionGroup {
            KLineCard(symbol: watch.symbol, name: watch.name, market: watch.market,
                      overlays: KOverlays.forWatch(watch),
                      scrollToDate: scrollTargetDate,
                      onConsumeScroll: { scrollTargetDate = nil })
        }

        // The size block, same view a plan uses. Rendered whenever the server
        // has an answer *or* a reason: "0 股" alone would read as "buy
        // nothing" instead of "tell me your capital first".
        if let size = watch.size {
            if size.ok || !size.reason.isEmpty {
                TJSectionGroup {
                    VStack(alignment: .leading, spacing: 8) {
                        PositionCard(size: PositionMath.from(size),
                                     batches: size.batches,
                                     accountSize: watch.accountSize,
                                     riskPct: watch.riskPct,
                                     // 1.18.0：缺本金时这里直接给「填本金」。
                                     onEditAccountSize: {
                                         accountSizeError = nil
                                         sheet = .accountSize
                                     })
                        // PATCH 失败的可见出口（与计划详情同一套做法）。
                        if let accountSizeError = accountSizeError {
                            Text(accountSizeError)
                                .font(.system(size: 11))
                                .foregroundColor(theme.up)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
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
                    // 1.18.0：触发条件 / 备注这块加小笔 → 编辑页「观察什么」。
                    // 放在这块最上面一行而不是塞在「触发条件」标签旁：
                    // 两者同属一个 section，一个入口够了，两个小笔只会让人
                    // 猜「它们是不是改不同的东西」。
                    HStack(spacing: 0) {
                        Text("触发条件 / 备注")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(theme.ink3)
                        Spacer(minLength: 0)
                        editPencil(label: "编辑触发条件与备注") {
                            openEditor(.trigger)
                        }
                    }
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

                        // 1.19.0：老板「现在那个观察日里边有个按行情这个快照
                        // 是不是有些是多余了，现在有 K 线」——「按行情记录
                        // 快照」那个按钮连同 syncTitle / syncPrice 一起删了。
                        // 日志的价格现在由 K 线直接画出来，再点一次快照只是
                        // 往列表里塞一行和昨天一样的数字。
                        // 服务端的 POST /watches/{id}/logs/sync 端点**不动**：
                        // 网页端还在用，App 只是不再调用它。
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

    /// `editable` mirrors the "＋ 加日志" rule: a dropped watch is a closed
    /// record, so its logs cannot be changed either.
    ///
    /// 1.19.0：左边「日期 + 价格 + 备注」那两列包成一个 Button，点一下让上面
    /// 的 K 线跳到这一天（`scrollTargetDate`）。**右侧的 Menu 必须留在
    /// Button 外面**：它自己消费点击，包进去就变成「点改/删之前先跳一次图」，
    /// 而且 Menu 的展开会被 Button 的 `PlainButtonStyle` 抢掉。
    private func logRow(_ log: WatchLog, editable: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: {
                Haptics.tap()
                scrollTargetDate = log.date
            }) {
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
                }
                // 命中区必须显式给：Button 里全是 Text，不加的话只有字形
                // 本身可点，两列之间的空隙和右侧空白都点不到。
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
            .accessibilityLabel("在 K 线上查看 \(log.date)")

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

    // MARK: 1.18.0 就地编辑 / 本金入口

    /// 卡片上的小笔：字形 13pt + 30×30 命中区 + 显式 contentShape。
    /// 和 `CardTitle.onEdit` 同一套尺寸，两处小笔在页面上看起来一样大。
    private func editPencil(label: String, action: @escaping () -> Void) -> some View {
        return Button(action: {
            Haptics.tap()
            action()
        }) {
            Image(systemName: "pencil")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(theme.ink3)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(label)
    }

    /// 打开编辑页并滚到指定区块。`editTarget` 必须先于 `sheet` 赋值。
    private func openEditor(_ field: WatchField) {
        editTarget = field
        sheet = .editWatch
    }

    /// 本金直接 PATCH 到服务端。
    ///
    /// 关注记录没有「局部字段」的 PATCH：`WatchBody` 是全量 body，
    /// 服务端对 `thesis` / `trigger` / `notes` 等文本字段是整条覆盖，
    /// 所以这里把关注记录里已有的值原样带上，只改 `accountSize`。
    /// 其余数字字段（区间 / 止损 / 风险 / 分批）也原样回传——
    /// 少传一个就会被服务端当成「清空」，那是比不改更糟的结果。
    ///
    /// 失败时写 `accountSizeError` + `Haptics.error()`，卡片下方原地可见。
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
    /// 1.18.0：账户本金输入框。合并进这个枚举而不是再挂一个 `.sheet`。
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
