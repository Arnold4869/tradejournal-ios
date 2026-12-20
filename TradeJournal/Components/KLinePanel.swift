import SwiftUI

/// K 线卡片与全屏共用的一块内容：头部、周期切换、指标开关、蜡烛图、图例、脚注。
///
/// 状态不放在这里，全部由 `KLineCard` 以 Binding 传进来。这是刻意的：
/// 全屏和卡片必须是同一份状态——在全屏里捏出来的 `slotWidth`、切过的周期，
/// 退出全屏后卡片上要原样还在，否则「放大看一眼」就成了另开一个图。
struct KLinePanel: View {
    @Environment(\.theme) private var theme

    @Binding var period: KPeriod
    @Binding var series: BarsSeries?
    @Binding var state: LoadState
    @Binding var prefs: ChartPrefs?
    @Binding var savingSlot: String?
    @Binding var prefsError: String?
    @Binding var slotWidth: CGFloat

    var layout: ChartLayout
    var symbol: String
    var overlays: KOverlays
    /// 全屏：不画卡片标题、右上角换成关闭按钮、图占满剩余高度。
    var fullscreen: Bool

    var onSelectPeriod: (KPeriod) -> Void
    var onRefresh: () -> Void
    var onResetSlot: () -> Void
    var onToggleSlot: (String) -> Void
    var onOpenSettings: () -> Void
    /// 卡片态点图进全屏；全屏里为 nil（退出走关闭按钮或点图）。
    var onExpand: (() -> Void)?

    private var isBusy: Bool {
        if case .loading = state { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: fullscreen ? 8 : 10) {
            header
            periodSwitcher
            kindBar
            chart
            if !fullscreen {
                legend
            }
            footer
        }
    }

    // MARK: 头部

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(fullscreen ? "\(symbol) K线" : "K线")
                .font(.system(size: fullscreen ? 15 : 16, weight: .semibold))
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
            // 就只能反着捏回去，很难捏准。全屏里规则完全相同。
            if abs(slotWidth - KLineChart.defaultSlot) > 0.01 {
                Button(action: {
                    Haptics.tap()
                    onResetSlot()
                }) {
                    Image(systemName: "arrow.left.and.right.square")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(theme.ink3)
                }
                .buttonStyle(PlainButtonStyle())
                .accessibilityLabel("复位缩放")
            }
            Button(action: {
                Haptics.tap()
                onRefresh()
            }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(theme.accent)
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(isBusy)
            .accessibilityLabel("刷新 K 线")

            if fullscreen {
                // 全屏唯一的关闭出口：右上角 ×。
                Button(action: {
                    Haptics.tap()
                    onExpand?()
                }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(theme.ink2)
                }
                .buttonStyle(PlainButtonStyle())
                .accessibilityLabel("退出全屏")
            }
        }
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
            onSelectPeriod(item)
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

    private var kindBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                slotChip("ma")
                slotChip("boll")
                slotChip("sub")
                Spacer(minLength: 0)
                Button(action: {
                    Haptics.tap()
                    onOpenSettings()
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
            onToggleSlot(slot)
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
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.ground)
                .frame(height: fullscreen ? 260 : 220)
                .overlay(
                    Text("取 K 线…")
                        .font(.system(size: 12))
                        .foregroundColor(theme.ink3)
                )
                .frame(maxWidth: .infinity, maxHeight: fullscreen ? CGFloat.infinity : nil)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Button("重试") {
                    Haptics.tap()
                    onRefresh()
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
                    chartCanvas(series)
                }
                .frame(maxWidth: .infinity, maxHeight: fullscreen ? CGFloat.infinity : nil,
                       alignment: .topLeading)
            } else {
                Text("该周期暂无数据")
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink3)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
    }

    /// 蜡烛图本体。卡片态固定 260pt；全屏态不设高度，跟着可用空间走。
    ///
    /// 全屏时盖一层透明点击区用来「点一下退出」。只盖在图这块、不盖按钮，
    /// 所以切换周期、刷新、关闭都不会被这个手势吃掉。
    @ViewBuilder
    private func chartCanvas(_ series: BarsSeries) -> some View {
        let chart = KLineChart(bars: series.bars, period: period,
                               overlays: overlays, layout: layout,
                               compact: false, showVolume: true,
                               slotWidth: $slotWidth)
        if fullscreen {
            chart
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Haptics.tap()
                            onExpand?()
                        }
                )
        } else {
            chart
                .frame(height: 260)
                .contentShape(Rectangle())
                .onTapGesture {
                    Haptics.tap()
                    onExpand?()
                }
        }
    }

    /// 指标图例。和网页端一样画在图的紧上方：一行组名 + 「20:1.078」这样的 chip。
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

    /// 叠加线图例。只在图上真有对应东西时才出现，避免一堆空说明。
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
                    .lineLimit(fullscreen ? 1 : nil)
            }
        }
    }

    private func footParts(_ series: BarsSeries) -> [String] {
        var parts: [String] = []
        parts.append("\(series.bars.count) 根")
        let source = KLinePanel.sourceText(series.source)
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
        if fullscreen {
            parts.append("点图退出全屏")
        }
        return parts
    }

    /// 行情来源的中文名。全屏和卡片共用，别各写一份。
    static func sourceText(_ raw: String) -> String {
        switch raw {
        case "tencent": return "腾讯"
        case "sina": return "新浪"
        case "cache": return "本地缓存"
        default: return raw
        }
    }
}
