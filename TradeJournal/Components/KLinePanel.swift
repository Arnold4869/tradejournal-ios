import SwiftUI

/// K 线卡片与全屏共用的一块内容：头部、周期切换、指标开关、蜡烛图、图例、脚注。
///
/// 状态不放在这里，全部由 `KLineCard` 以 Binding 传进来。这是刻意的：
/// 全屏和卡片必须是同一份状态——在全屏里捏出来的 `slotWidth`、切过的周期，
/// 退出全屏后卡片上要原样还在，否则「放大看一眼」就成了另开一个图。
/// 读数条里的一个指标 chip。与 `LegendChip` 分开定义：
/// 图例那个是「最后一根」，这个是「光标那一根」，混用会让以后改一处
/// 悄悄影响另一处。
private struct ReadoutChip: Identifiable {
    var id: String
    var color: Int
    var text: String
}

struct KLinePanel: View {
    @Environment(\.theme) private var theme

    @Binding var period: KPeriod
    @Binding var series: BarsSeries?
    @Binding var state: LoadState
    @Binding var prefs: ChartPrefs?
    @Binding var savingSlot: String?
    @Binding var prefsError: String?
    @Binding var slotWidth: CGFloat

    /// 光标选中的那根，nil = 未选中。由 KLineCard 持有，
    /// 图与读数条读的是同一个下标——两处各算一遍一定会漂移。
    @Binding var cursor: Int?

    var layout: ChartLayout
    var symbol: String
    var overlays: KOverlays
    /// 全屏：不画卡片标题、右上角换成关闭按钮、图占满剩余高度。
    var fullscreen: Bool
    /// 当前是否横屏。只用来决定按钮图标与字号，不参与方向切换本身。
    var isLandscape: Bool

    var onSelectPeriod: (KPeriod) -> Void
    var onRefresh: () -> Void
    var onResetSlot: () -> Void
    var onToggleSlot: (String) -> Void
    var onOpenSettings: () -> Void
    /// 卡片态点图进全屏；全屏里由右上角 × 调用。
    var onExpand: (() -> Void)?
    /// 全屏里手动切横竖；卡片态为 nil（不显示按钮）。
    var onToggleOrientation: (() -> Void)?

    private var isBusy: Bool {
        if case .loading = state { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: fullscreen ? 8 : 10) {
            header
            periodSwitcher
            kindBar
            // 读数条：有光标时显示选中那根，没有时保持 v1.11.0 的行为
            // （图例显示最后一根）。放在图上方，手指不会盖住它。
            if cursor != nil {
                readout
            }
            chart
            if !fullscreen && cursor == nil {
                legend
            }
            footer
        }
    }

    // MARK: 读数条

    /// 光标选中那根的完整读数。
    ///
    /// 字段顺序按交易时的阅读顺序：先知道是哪一根（日期），再是价格
    /// （开高低收 + 涨跌幅），最后是量能和各指标。指标值按 index 取，
    /// `values.count != bars.count` 或该位是 NaN 时显示「—」——
    /// 均线在未成形的前几根就是这样，显示 0 会让用户以为真有个 0。
    @ViewBuilder
    private var readout: some View {
        if let index = cursor, let series = series, index >= 0, index < series.bars.count {
            let bar = series.bars[index]
            let prev = index > 0 ? series.bars[index - 1].close : bar.open
            let change = prev > 0 ? (bar.close - prev) / prev * 100 : 0
            let tint = bar.close >= prev ? theme.up : theme.down
            let size: CGFloat = fullscreen && isLandscape ? 12 : 11

            // 1.15.0：两行都换成流式换行，并删掉 `.lineLimit(1)` +
            // `.minimumScaleFactor(0.85)`——字保持原尺寸，放不下就换行。
            // 读数条整体垫一层 ground 色的圆角底：换行后行数会变，
            // 没有底色的话下面那张图会跟着上下跳，看不出这是一整块。
            VStack(alignment: .leading, spacing: 3) {
                // 第一行：日期 + 开高低收 + 涨跌幅 + 成交量。
                // 用 itemSpacing 分组即可：换行后「开 5.60」是一个不可拆的
                // HStack（readoutCell），不会被拆到两行去。
                FlowLayout(itemSpacing: 10, lineSpacing: 3) {
                    Text(readoutDate(series.bars[index].date))
                        .font(.system(size: size, weight: .medium, design: .monospaced))
                        .foregroundColor(theme.ink)
                    readoutCell("开", TJFormat.price(bar.open), size: size, tint: theme.ink2)
                    readoutCell("高", TJFormat.price(bar.high), size: size, tint: theme.ink2)
                    readoutCell("低", TJFormat.price(bar.low), size: size, tint: theme.ink2)
                    readoutCell("收", TJFormat.price(bar.close), size: size, tint: tint)
                    Text(TJFormat.signedPct(change))
                        .font(.system(size: size, design: .monospaced))
                        .foregroundColor(tint)
                    Text("量 " + TJFormat.volume(bar.volume))
                        .font(.system(size: size, design: .monospaced))
                        .foregroundColor(theme.ink3)
                }
                // 第二行：每个已开指标在该根的值。指标多时自动折成多行。
                // 先算一次再判断，别在 if 和 ForEach 里各调一次：
                // 那是两次独立遍历，纯属浪费，也给了两者不一致的机会。
                let chips = readoutIndicators(index: index, bars: series.bars)
                if !chips.isEmpty {
                    FlowLayout(itemSpacing: 10, lineSpacing: 3) {
                        ForEach(chips) { chip in
                            HStack(spacing: 3) {
                                RoundedRectangle(cornerRadius: 1)
                                    .fill(indColor(chip.color))
                                    .frame(width: 8, height: 2)
                                Text(chip.text)
                                    .font(.system(size: size, design: .monospaced))
                                    .foregroundColor(theme.ink2)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 4).fill(theme.ground)
            )
        }
    }

    private func readoutCell(_ name: String, _ value: String,
                             size: CGFloat, tint: Color) -> some View {
        return HStack(spacing: 2) {
            Text(name)
                .font(.system(size: size - 1))
                .foregroundColor(theme.ink3)
            Text(value)
                .font(.system(size: size, design: .monospaced))
                .foregroundColor(tint)
        }
    }

    /// 读数条里的日期：分钟线要带日，否则「14:05」看不出是哪天。
    private func readoutDate(_ stamp: String) -> String {
        let multiDay = (series?.bars.count ?? 0) > 1
            && String((series?.bars.first?.date ?? "").prefix(10))
                != String((series?.bars.last?.date ?? "").prefix(10))
        return period.axisLabel(stamp, multiDay: multiDay)
    }

    /// 已开指标在该根的数值。
    ///
    /// 三条规则：`values.count` 必须等于 `bars.count`（指标在全序列上算），
    /// 下标必须合法，值必须不是 NaN——任一条不满足就显示「—」。
    /// 绝不显示 0：均线未成形时的 0 会被当成真值读。
    private func readoutIndicators(index: Int, bars: [KBar]) -> [ReadoutChip] {
        var out: [ReadoutChip] = []
        for ind in layout.main + (layout.sub.map { [$0] } ?? []) {
            for (i, line) in ind.lines.enumerated() where line.kind != .hist {
                let text: String
                if line.values.count == bars.count, index < line.values.count {
                    let v = line.values[index]
                    text = v.isFinite ? String(format: "%.3f", v) : "—"
                } else {
                    text = "—"
                }
                var name = line.label
                if name.hasPrefix("BOLL ") { name = String(name.dropFirst(5)) }
                if name.hasPrefix("MA") { name = String(name.dropFirst(2)) }
                out.append(ReadoutChip(id: ind.id + "-\(i)", color: line.color,
                                       text: name + ":" + text))
            }
        }
        return out
    }



    // MARK: 头部

    /// 标题：「代码 K线」。
    ///
    /// 用 `Text + Text` 拼接而不是 HStack：拼接后的整串是同一个文本节点，
    /// 缩放/截断行为一致，也不会因为两个 Text 的基线对齐差半像素而抖动。
    /// 代码用 monospaced、正文用默认字形，正是「标识文字」和「说明文字」
    /// 的层次差。
    ///
    /// 字号：卡片态 18pt、全屏态 17pt（任务书指定）。全屏在横屏下右侧
    /// 还有一排按钮，字号略小一点反而让那一行更稳。
    private var headerTitle: Text {
        let size: CGFloat = fullscreen ? 17 : 18
        let code = Text(symbol)
            .font(.system(size: size, weight: .bold, design: .monospaced))
        let tail = Text(" K线")
            .font(.system(size: size, weight: .bold))
        return code + tail
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            // 卡片态以前只写「K线」，标的代码要抬头看别处才知道是哪只；
            // 现在两种状态统一成「代码 + K线」，代码用等宽体，和列表里
            // 的标的名是同一套字形。字号卡片态反而更大一点：卡片态没有
            // 全屏那样一整屏的留白，字小了会被右边的现价压没。
            headerTitle
                .foregroundColor(theme.ink)
                // 横向 fixedSize：宁可挤掉右边的现价，也绝不截断标的代码。
                // 代码是「这是哪只」的唯一标识，截一半等于换了一只股。
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(2)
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
                // 横竖切换。图标表示「点下去会变成什么」，不是当前是什么：
                // 现在是横屏就显示「转到竖屏」的那个符号。让人猜图标含义
                // 是这类按钮最常见的失败。
                Button(action: {
                    Haptics.tap()
                    onToggleOrientation?()
                }) {
                    Image(systemName: isLandscape
                          ? "rectangle.portrait.rotate"
                          : "rectangle.landscape.rotate")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(theme.ink2)
                }
                .buttonStyle(PlainButtonStyle())
                .disabled(onToggleOrientation == nil)
                .accessibilityLabel(isLandscape ? "切到竖屏" : "切到横屏")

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
                               slotWidth: $slotWidth, cursor: $cursor)
        if fullscreen {
            // 全屏里不再「点图退出」。v1.11.0 有过这个行为，但光标要长按
            // 拖动，两者共用一个点击区：手指在图上任何一次触摸都可能是
            // 光标的第一帧，松手时又会触发 onTapGesture，用户刚拖出来的
            // 光标会顺手把全屏关掉。全屏退出只留右上角 ×，语义唯一。
            chart
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // 卡片态保留「点图进全屏」：这里没有长按光标之外的点击语义，
            // 轻点一下放大是详情页最自然的动作。光标由长按触发，
            // 轻点（<0.25s）不会被 LongPressGesture 认领，两者不冲突。
            //
            // 1.15.0：光标现在松手后**保持**，图内部也给单击挂了「清光标」。
            // 两者都挂在同一次轻点上，所以这里要定优先级：光标在场时，
            // 这一下点击先用来收起读数条，不进全屏——否则用户想看数字，
            // 却把整张图放大成全屏。再点一次（此时 cursor 已 nil）才进全屏。
            chart
                .frame(height: 260)
                .contentShape(Rectangle())
                .onTapGesture {
                    if cursor != nil {
                        cursor = nil
                        Haptics.tap()
                        return
                    }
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
