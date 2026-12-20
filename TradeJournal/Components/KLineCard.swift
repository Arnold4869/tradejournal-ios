import SwiftUI

/// 详情页里的 K 线卡片：周期切换 + 指标开关 + 蜡烛图 + 来源与新鲜度说明。
///
/// 周期放在本地 `@State` 而不是导航参数：K 线是同一页里的一个视图，
/// 换周期不该改变页面身份，也不该在返回时重置。
///
/// 指标布局不放在本地：它存在服务端 `chart_prefs`，网页和 App 共用一份。
/// 在手机开的均线，回到电脑上打开就是同一个样子——这才是「多端一致」。
struct KLineCard: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    var symbol: String
    var market: String
    var overlays: KOverlays

    @State private var period: KPeriod
    @State private var series: BarsSeries?
    @State private var state: LoadState = .loading
    /// 每次切换/刷新自增，用来让 `task(id:)` 重新取数，
    /// 同时也丢掉上一周期的响应（换周期时旧请求可能后到）。
    @State private var token = 0

    /// 服务端布局。nil 表示还没取到（或取失败），此时只画蜡烛。
    @State private var prefs: ChartPrefs?
    /// 正在写的那一槽，用来禁掉重复点击；写失败要能看见原因。
    @State private var savingSlot: String?
    @State private var prefsError: String?
    @State private var showSettings = false
    /// 蜡烛宽度（双指捏合调整）。提到卡片这一层是因为头部要放复位按钮，
    /// 而这个状态在图里，卡片够不着。
    @State private var slotWidth: CGFloat = KLineChart.defaultSlot

    init(symbol: String, market: String, overlays: KOverlays = KOverlays(),
         period: KPeriod = .day) {
        self.symbol = symbol
        self.market = market
        self.overlays = overlays
        _period = State(initialValue: period)
    }

    private var layout: ChartLayout {
        return ChartLayout.resolve(prefs, bars: series?.bars ?? [])
    }

    var body: some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 10) {
                header
                periodSwitcher
                kindBar
                chart
                footer
            }
        }
        .task(id: token) {
            await load()
        }
        .task {
            await loadPrefs()
        }
        .sheet(isPresented: $showSettings) {
            IndicatorSettingsSheet(prefs: prefs, savingSlot: $savingSlot,
                                   error: $prefsError, onSave: saveSlot)
        }
    }

    // MARK: 头部

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("K线")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(theme.ink)
            if let last = series?.lastClose {
                Text(TJFormat.price(last))
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundColor(theme.ink2)
            }
            Spacer(minLength: 8)
            if series?.stale == true {
                Pill("旧数据", tint: theme.ink3)
            }
            // 捏合放大过之后给一个明确的回默认出口：没有它，用户捏到 26pt
            // 就只能反着捏回去，很难捏准。
            if abs(slotWidth - KLineChart.defaultSlot) > 0.01 {
                Button(action: {
                    Haptics.tap()
                    slotWidth = KLineChart.defaultSlot
                }) {
                    Image(systemName: "arrow.left.and.right.square")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(theme.ink3)
                }
                .buttonStyle(PlainButtonStyle())
            }
            Button(action: {
                Haptics.tap()
                state = .loading
                token += 1
                forceRefresh = true
            }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(theme.accent)
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(isBusy)
        }
    }

    /// 点刷新时置位，让下一次 load 带 `refresh=1` 跳过服务端缓存。
    @State private var forceRefresh = false

    private var isBusy: Bool {
        if case .loading = state { return true }
        return false
    }

    // MARK: 周期切换

    private var periodSwitcher: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(KPeriod.allCases) { item in
                    if item.group == 1 && item == .day {
                        // 分钟组与日线组之间的分隔：八个按钮一字排开
                        // 会让人分不清「60分」和「日」是两种东西。
                        Rectangle()
                            .fill(theme.divider)
                            .frame(width: 1, height: 16)
                            .padding(.horizontal, 3)
                    }
                    periodButton(item)
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(theme.ground)
            )
        }
    }

    private func periodButton(_ item: KPeriod) -> some View {
        let selected = item == period
        return Button(action: {
            guard !selected else { return }
            Haptics.select()
            period = item
            state = .loading
            series = nil
            token += 1
        }) {
            Text(item.label)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? theme.ink : theme.ink3)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(selected ? theme.card : Color.clear)
                )
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: 指标开关
    //
    // 三个开关、两块画布：均线和布林带都叠在蜡烛上（可以同时开），
    // 副图只有一个。和网页端 `.kind-row` 一一对应。

    private var kindBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                slotChip("ma")
                slotChip("boll")
                slotChip("sub")
                Spacer(minLength: 0)
                Button(action: {
                    Haptics.tap()
                    showSettings = true
                }) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(theme.ink3)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(theme.ground)
                        )
                }
                .buttonStyle(PlainButtonStyle())
                .disabled(prefs == nil)
            }
            if let message = prefsError {
                Text(message)
                    .font(.system(size: 10))
                    .foregroundColor(theme.ink3)
            }
        }
    }

    private func slotLabel(_ slot: String) -> String {
        guard let prefs = prefs else {
            // 布局还没取到时先显示默认名字，别闪一片空白。
            switch slot {
            case "ma": return "均线"
            case "boll": return "布林带"
            default: return "MACD"
            }
        }
        return prefs.kind(of: slot).label
    }

    private func slotChip(_ slot: String) -> some View {
        let on = prefs?.isOn(slot) ?? false
        let busy = savingSlot == slot
        return Button(action: {
            guard prefs != nil, savingSlot == nil else { return }
            Haptics.select()
            let next = !on
            var cfg = prefs?.config(of: slot) ?? IndConfig()
            cfg.kind = (prefs?.kind(of: slot) ?? .macd).rawValue
            saveSlot(slot, next, cfg)
        }) {
            HStack(spacing: 4) {
                if busy {
                    ProgressView()
                        .scaleEffect(0.6)
                        .frame(width: 8, height: 8)
                }
                Text(slotLabel(slot))
                    .font(.system(size: 11, weight: on ? .semibold : .regular))
            }
            .foregroundColor(on ? theme.ink : theme.ink3)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(on ? theme.accent.opacity(0.14) : theme.ground)
            )
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(prefs == nil || savingSlot != nil)
    }

    // MARK: 图

    @ViewBuilder
    private var chart: some View {
        switch state {
        case .loading:
            // 占位保持高度稳定：换周期时卡片不跳，视线不用重新找。
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.ground)
                .frame(height: 220)
                .overlay(
                    Text("取 K 线…")
                        .font(.system(size: 12))
                        .foregroundColor(theme.ink3)
                )
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Button("重试") {
                    Haptics.tap()
                    state = .loading
                    token += 1
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(theme.accent)
            }
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
            .padding(.vertical, 8)
        case .loaded:
            if let series = series, !series.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if !layout.isEmpty {
                        indicatorLegend
                    }
                    KLineChart(bars: series.bars, period: period,
                               overlays: overlays, layout: layout,
                               compact: false, showVolume: true,
                               slotWidth: $slotWidth)
                        .frame(height: 260)
                }
                legend
            } else {
                Text("该周期暂无数据")
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink3)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
    }

    /// 指标图例。和网页端一样画在图的紧上方：一行组名 + 「20:1.078」这样的 chip。
    /// 用 `ViewThatFits` 让放不下的一行自动换行，不靠猜宽度。
    private var indicatorLegend: some View {
        ViewThatFits(in: .horizontal) {
            legendLine(wrapped: false)
            legendLine(wrapped: true)
        }
    }

    private func legendLine(wrapped: Bool) -> some View {
        let groups = layout.legendGroups
        return Group {
            if wrapped {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(groups) { group in
                        legendGroupView(group)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ForEach(groups) { group in
                        legendGroupView(group)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func legendGroupView(_ group: LegendGroup) -> some View {
        HStack(spacing: 6) {
            Text(group.name)
                .font(.system(size: 10))
                .foregroundColor(theme.ink3)
            ForEach(group.chips) { chip in
                HStack(spacing: 3) {
                    // 短横线当色块：和网页端的 stroke chip 同一个样子。
                    RoundedRectangle(cornerRadius: 1)
                        .fill(indColor(chip.color))
                        .frame(width: 8, height: 2)
                    Text(chip.text)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(theme.ink2)
                }
            }
        }
    }

    /// 图例。只在图上真有对应东西时才出现，避免一堆空说明。
    @ViewBuilder
    private var legend: some View {
        if !overlays.isEmpty {
            HStack(spacing: 10) {
                if overlays.levels.contains(where: { $0.kind == .stop }) {
                    legendDot("止损", color: theme.down)
                }
                if overlays.levels.contains(where: { $0.kind == .entry }) {
                    legendDot("买点", color: theme.accent)
                }
                if overlays.levels.contains(where: { $0.kind == .target }) {
                    legendDot("目标", color: theme.up)
                }
                if overlays.levels.contains(where: { $0.kind == .range }) {
                    legendDot("观察区间", color: theme.ink3)
                }
                if overlays.points.contains(where: { $0.kind == .trade }) {
                    legendDot("成交", color: theme.ink)
                }
                if overlays.points.contains(where: { $0.kind == .log }) {
                    legendDot("日志", color: theme.accent)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func legendDot(_ text: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Circle()
                .fill(color)
                .frame(width: 4, height: 4)
            Text(text)
                .font(.system(size: 10))
                .foregroundColor(theme.ink3)
        }
    }

    // MARK: 脚注

    @ViewBuilder
    private var footer: some View {
        if case .loaded = state, let series = series, !series.isEmpty {
            let parts = footParts(series)
            if !parts.isEmpty {
                Text(parts.joined(separator: " · "))
                    .font(.system(size: 10))
                    .foregroundColor(theme.ink3)
            }
        }
    }

    private func footParts(_ series: BarsSeries) -> [String] {
        var parts: [String] = []
        parts.append("\(series.bars.count) 根")
        let source = sourceText(series.source)
        if !source.isEmpty { parts.append(source) }
        let at = series.fetchedText
        if !at.isEmpty { parts.append("更新于 \(at)") }
        if series.stale { parts.append("行情源暂不可用，显示本地缓存") }
        if !series.note.isEmpty && !series.stale { parts.append(series.note) }
        // 缩放提示只在还没捏过的时候说一次：常态下这句话是噪音，
        // 但它又是唯一能让人发现「这图能捏」的地方。
        if abs(slotWidth - KLineChart.defaultSlot) < 0.01 {
            parts.append("双指捏合可缩放")
        } else {
            parts.append("每根 \(Int(slotWidth.rounded()))pt")
        }
        return parts
    }

    private func sourceText(_ raw: String) -> String {
        switch raw {
        case "tencent": return "腾讯"
        case "sina": return "新浪"
        case "cache": return "本地缓存"
        default: return raw
        }
    }

    // MARK: 布局读写

    private func loadPrefs() async {
        do {
            let loaded = try await session.api.chartPrefs()
            await MainActor.run {
                prefs = loaded
                prefsError = nil
            }
        } catch {
            // 布局取不到不该让 K 线开不了：图照画，只是没有指标。
            // 但要说一句，否则用户会以为是自己没开。
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                prefsError = "指标设置暂不可用：\(message)"
            }
        }
    }

    private func saveSlot(_ slot: String, _ on: Bool, _ config: IndConfig) {
        savingSlot = slot
        Task {
            do {
                let updated = try await session.api.saveChartSlot(slot: slot, on: on, config: config)
                await MainActor.run {
                    prefs = updated
                    prefsError = nil
                    savingSlot = nil
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    prefsError = "保存失败：\(message)"
                    savingSlot = nil
                }
            }
        }
    }

    // MARK: 取数

    private func load() async {
        let wanted = period
        let force = forceRefresh
        forceRefresh = false
        do {
            let loaded = try await session.api.bars(symbol: symbol, market: market,
                                                    period: wanted,
                                                    limit: wanted.detailLimit,
                                                    refresh: force)
            await MainActor.run {
                // 换周期后旧请求可能后到：周期对不上就丢掉。
                guard wanted == period else { return }
                series = loaded
                state = loaded.isEmpty ? LoadState.failed("该周期暂无数据") : LoadState.loaded
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                guard wanted == period else { return }
                series = nil
                state = .failed(message)
            }
        }
    }
}
