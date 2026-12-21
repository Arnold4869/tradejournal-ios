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
    /// 标的名称。卡片态与全屏态都显示（老板只提了全屏，但两处一致才不割裂）；
    /// 空串或与代码相同时不渲染。恒用 `theme.ink2`，不跟涨跌变色。
    var name: String = ""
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
    /// 卡片态点右下角放大按钮进全屏；全屏里由右上角 × 调用。
    var onExpand: (() -> Void)?
    /// 全屏里手动切横竖；卡片态为 nil（不显示按钮）。
    var onToggleOrientation: (() -> Void)?
    /// **双击**图本身的回调（1.18.0 是轻点，1.19.0 改成双击）。由 `KLineCard`
    /// 只在**卡片态**传 `{ setFullscreen(true) }`，全屏态传 nil——全屏里
    /// 双击不该退出，退出只走右上角 ×。
    ///
    /// 这里只是把回调透传给 `KLineChart(onTapCanvas:)`，**不在这一层挂
    /// 任何手势**：双击已经被图内部那个 TapGesture 认领，外层再挂一个
    /// 只会重演 1.15.0 的「同一轻点被内部吃掉」。
    /// 默认 nil，所有没传的调用点行为不变。
    var onTapChart: (() -> Void)? = nil

    /// 1.19.0：外部要求把图定位到某个日期（观察日志行被点的时候）。
    ///
    /// 和 `onTapChart` 一样只做透传，不在这一层做任何计算：找下标、设光标、
    /// 抬 `slotWidth` 全在 `KLineChart.focus(on:viewportWidth:)` 里，
    /// 因为只有它知道画布几何。默认 nil = 所有老调用点行为不变。
    var scrollToDate: String? = nil
    var onConsumeScroll: (() -> Void)? = nil

    private var isBusy: Bool {
        if case .loading = state { return true }
        return false
    }

    /// 卡片态图表高度。1.16.0 从 `chartCanvas` 里的字面量 260 提出来：
    /// 读数条恒定存在之后，「变大后的尺寸」就是基线，这个数只该有一处定义
    /// （按钮的 overlay 与图的高度共用它，才不会一处改了另一处忘）。
    static let cardChartHeight: CGFloat = 260

    var body: some View {
        VStack(alignment: .leading, spacing: fullscreen ? 8 : 10) {
            header
            periodSwitcher
            kindBar
            // 1.16.0：读数条**恒定存在**（光标不在时显示最后一根）。
            //
            // 老板：「详情会导致整个 K 线图突然变大一点，把它整个变大这个
            // 作为原来那个 K 线的大小」。根因是 1.15.0 的两处条件渲染——
            // 读数条只在 `cursor != nil` 时插进 VStack、图例只在
            // `cursor == nil` 时插，两者高度不同，上方内容一变图就被推，
            // 整块看起来在缩放。
            //
            // 现在 VStack 的子视图**数量与顺序固定**：header / periodSwitcher /
            // kindBar / readout / chart / legend / footer，一个都不增不减。
            // 光标从无到有，变的只是 readout 里的数字，高度必然不变。
            readout
            chart
            if !fullscreen {
                legend
            }
            footer
        }
    }

    // MARK: 读数条

    /// 读数条的完整读数：光标选中那根，没有光标时是最后一根。
    ///
    /// 字段顺序按交易时的阅读顺序：先知道是哪一根（日期），再是价格
    /// （开高低收 + 涨跌幅），最后是量能和各指标。指标值按 index 取，
    /// `values.count != bars.count` 或该位是 NaN 时显示「—」——
    /// 均线在未成形的前几根就是这样，显示 0 会让用户以为真有个 0。
    ///
    /// 1.16.0：不再是「有光标才渲染」，而是恒定渲染，`index = cursor ?? 最后一根`。
    /// 这样读数条的高度只由「指标条数」决定，与光标无关——指标布局固定，
    /// 高度就固定。指标开关时换行数是预期内的变化，不为它固定高度
    /// （固定会截断，违反「不缩字不截断」）。
    @ViewBuilder
    private var readout: some View {
        if let series = series, !series.bars.isEmpty {
            let selected = cursor != nil
            let index = cursor ?? (series.bars.count - 1)
            if index >= 0, index < series.bars.count {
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
                    // 第一行：状态词 + 日期 + 开高低收 + 涨跌幅 + 成交量。
                    // 用 itemSpacing 分组即可：换行后「开 5.60」是一个不可拆的
                    // HStack（readoutCell），不会被拆到两行去。
                    FlowLayout(itemSpacing: 10, lineSpacing: 3) {
                        // 1.16.0：读数条恒在，必须一眼看出这行数字是「光标那根」
                        // 还是「最新一根」，否则会被当成实时报价。
                        Text(selected ? "选中" : "最新")
                            .font(.system(size: 10))
                            .foregroundColor(theme.ink3)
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

    /// 标的名：空串或与代码相同时不渲染（避免「601988 K线 601988」）。
    ///
    /// 字号比代码小 2pt、不用等宽体——名称是「哪只票」的补充信息，
    /// 代码才是唯一标识。恒用 `ink2`，**不跟涨跌变色**（1.14.0 铁律）。
    private var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != symbol else { return "" }
        return trimmed
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            // 卡片态以前只写「K线」，标的代码要抬头看别处才知道是哪只；
            // 现在两种状态统一成「代码 + K线」，代码用等宽体，和列表里
            // 的标的名是同一套字形。字号卡片态反而更大一点：卡片态没有
            // 全屏那样一整屏的留白，字小了会被右边的现价压没。
            //
            // 1.17.0：代码后面接标的名（老板：「进入全屏之后，你光显示代码，
            // 不显示这个标的名字了」）。名称是「这是哪只票」的主信息，
            // 必须紧跟代码，不能推到行尾。挤的时候先截名称、再挤现价。
            headerTitle
                .foregroundColor(theme.ink)
                // 横向 fixedSize：宁可挤掉右边的现价，也绝不截断标的代码。
                // 代码是「这是哪只」的唯一标识，截一半等于换了一只股。
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(3)
            if !displayName.isEmpty {
                Text(displayName)
                    .font(.system(size: (fullscreen ? 17 : 18) - 2))
                    .foregroundColor(theme.ink2)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
            }
            if let last = series?.lastClose {
                Text(TJFormat.price(last))
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundColor(theme.ink2)
                    .lineLimit(1)
                    .layoutPriority(0)
            }
            Spacer(minLength: 8)
            if series?.stale == true {
                TJPill("旧数据", tint: theme.ink3)
            }
            // 捏合放大过之后给一个明确的回默认出口：没有它，用户捏到 26pt
            // 就只能反着捏回去，很难捏准。全屏里规则完全相同。
            //
            // 1.17.0 自查：这几个图标按钮原来只有字形本身可点（12–13pt），
            // 远小于 30pt 的最小命中区。统一套 `headerIconButton`，
            // 字形不变、命中区补到 30×30。
            if abs(slotWidth - KLineChart.defaultSlot) > 0.01 {
                headerIconButton("arrow.left.and.right.square", size: 12,
                                 tint: theme.ink3, label: "复位缩放") {
                    onResetSlot()
                }
            }
            headerIconButton("arrow.clockwise", size: 12, tint: theme.accent,
                             label: "刷新 K 线", disabled: isBusy) {
                onRefresh()
            }

            if fullscreen {
                // 横竖切换。图标表示「点下去会变成什么」，不是当前是什么：
                // 现在是横屏就显示「转到竖屏」的那个符号。让人猜图标含义
                // 是这类按钮最常见的失败。
                headerIconButton(isLandscape
                                 ? "rectangle.portrait.rotate"
                                 : "rectangle.landscape.rotate",
                                 size: 13, tint: theme.ink2,
                                 label: isLandscape ? "切到竖屏" : "切到横屏",
                                 disabled: onToggleOrientation == nil) {
                    onToggleOrientation?()
                }

                // 全屏唯一的关闭出口：右上角 ×。
                headerIconButton("xmark", size: 13, weight: .semibold,
                                 tint: theme.ink2, label: "退出全屏") {
                    onExpand?()
                }
            }
        }
    }

    /// 头部图标按钮：字形 + 30×30 命中区。
    ///
    /// 字形本身只有 12–13pt，直接当按钮的话手指点不准（HIG 的下限是 30pt）。
    /// 用 `.frame(width:height:)` 而不是 `contentShape` + padding：前者
    /// 参与布局，header 的横向空间按真实命中区算，不会被相邻按钮叠住。
    private func headerIconButton(_ symbol: String, size: CGFloat,
                                  weight: Font.Weight = .medium,
                                  tint: Color, label: String,
                                  disabled: Bool = false,
                                  action: @escaping () -> Void) -> some View {
        return Button(action: {
            Haptics.tap()
            action()
        }) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: weight))
                .foregroundColor(tint)
                .frame(width: 30, height: 30)
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(disabled)
        .accessibilityLabel(label)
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
            .padding(TJSpace.xs)
            .background(
                RoundedRectangle(cornerRadius: TJRadius.md, style: .continuous)
                    .fill(theme.ground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: TJRadius.md, style: .continuous)
                    .stroke(theme.divider, lineWidth: 0.5)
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
                .font(TJType.number(12, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? theme.card : theme.ink2)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(minHeight: 32)
                .background(
                    RoundedRectangle(cornerRadius: TJRadius.sm, style: .continuous)
                        .fill(selected ? theme.accent : Color.clear)
                )
        }
        .buttonStyle(PlainButtonStyle())
        .contentShape(Rectangle())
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
                    // 1.17.0 自查：命中区补到 30pt 高（同 periodButton / slotChip）。
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(theme.ink3)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .frame(minHeight: 30)
                        .background(
                            RoundedRectangle(cornerRadius: TJRadius.sm, style: .continuous)
                                .fill(theme.ground)
                        )
                }
                .buttonStyle(PlainButtonStyle())
                .contentShape(Rectangle())
                .disabled(prefs == nil)
            }
            if let message = prefsError {
                Text(message)
                    .font(TJType.micro())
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
            // 1.17.0 自查：`if busy { ProgressView() }` 是条件渲染，
            // 它插进 HStack 会让 chip 宽度在「保存中」跳一下（12pt），
            // 三个 chip 一起挤，kindBar 那一行会横向抖。改成 overlay：
            // 转圈叠在右侧、不占布局宽度，子视图数量恒定。
            //
            // 命中区：11pt 字 + 上下各 5pt ≈ 23pt 高，补 `minHeight: 30`。
            Text(slotLabel(slot))
                .font(.system(size: 11, weight: on ? .semibold : .regular))
                .foregroundColor(on ? theme.accent : theme.ink2)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .frame(minHeight: 30)
                .background(
                    RoundedRectangle(cornerRadius: TJRadius.sm, style: .continuous)
                        .fill(on ? theme.accent.opacity(0.14) : theme.ground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: TJRadius.sm, style: .continuous)
                        .stroke(on ? theme.accent.opacity(0.22) : theme.divider, lineWidth: 0.5)
                )
                .overlay(alignment: .trailing) {
                    // 转圈落在 chip 右侧那 8pt 内边距里（不压字、不加宽）。
                    if busy {
                        ProgressView()
                            .scaleEffect(0.6)
                            .frame(width: 8, height: 8)
                    }
                }
        }
        .buttonStyle(PlainButtonStyle())
        .contentShape(Rectangle())
        .disabled(prefs == nil || savingSlot != nil)
    }

    // MARK: 图

    @ViewBuilder
    private var chart: some View {
        switch state {
        case .loading:
            // 1.17.0 自查：卡片态的占位块原来写死 220，而真图是
            // `cardChartHeight`（260）——数据一到，整块往下跳 40pt，
            // 正是 1.16.0 修过的同一类「高度跳变」。占位块改用同一个常量。
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.ground)
                .frame(height: fullscreen ? 260 : Self.cardChartHeight)
                .overlay(
                    Text("取 K 线…")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                )
                .frame(maxWidth: .infinity, maxHeight: fullscreen ? CGFloat.infinity : nil)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(message)
                    .font(TJType.caption())
                    .foregroundColor(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                // 1.17.0 自查：裸 `Button("重试")` 的命中区就是 12pt 字本身，
                // 补内边距 + minHeight 30，并给明确的 contentShape。
                Button {
                    Haptics.tap()
                    onRefresh()
                } label: {
                    Text("重试")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(theme.accent)
                        .padding(.horizontal, 8)
                        .frame(minHeight: 30)
                }
                .buttonStyle(PlainButtonStyle())
                .contentShape(Rectangle())
            }
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
            .padding(.vertical, 8)
        case .loaded:
            if let series = series, !series.isEmpty {
                // 1.17.0：图上方那行 `indicatorLegend` 已删。1.16.0 把读数条改成
                // 恒定存在后，指标数值（`readoutIndicators`）已经全部列在读数条里，
                // 图上方那行渲染的是**同一批**「20:1.078」chip——老板说的
                // 「显示了两行均线的数据，重复了」。指标数值的唯一来源是读数条。
                // `ChartLayout.legendGroups` 保留不删（它是服务端布局的镜像，
                // 删字段会牵动解码），只是不再有视图引用它。
                //
                // 这里只剩 `chartCanvas`，外面仍包一层 VStack + frame：
                // 子视图数量与 1.16.0 一致（1 个），高度结论不变。
                VStack(alignment: .leading, spacing: 6) {
                    chartCanvas(series)
                }
                .frame(maxWidth: .infinity, maxHeight: fullscreen ? CGFloat.infinity : nil,
                       alignment: .topLeading)
            } else {
                Text("该周期暂无数据")
                    .font(TJType.caption())
                    .foregroundColor(theme.ink3)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
    }

    /// 蜡烛图本体。卡片态固定 260pt；全屏态不设高度，跟着可用空间走。
    ///
    /// 点击语义（1.19.0 起）：
    /// - **卡片态**：**双击图** = 进全屏（回调从图内部那个 TapGesture 出来，
    ///   见 `KLineChart.onTapCanvas`）。右下角放大按钮同时保留，两个入口并存。
    ///   双击若图上有光标，则只清光标、不进全屏（两段语义）。
    /// - **全屏态**：不传回调。双击只清光标，退出只走右上角 ×。
    /// - **单击**：什么都不做，只有 ScrollView 滚动（老板：「单击就进入容易
    ///   误碰，因为我在上下滑动时容易误碰」）。
    ///
    /// 历史：1.15.0 在 `KLineChart` body 末尾外层挂过 TapGesture，同一轻点被
    /// 内部吃掉，轻点进不了全屏；1.16.0 干脆删掉轻点入口、只留右下角按钮。
    /// 1.18.0 老板要「点图也能进全屏」，正确的修法是**复用内部那一个手势
    /// 做回调**，而不是在外层再挂一个——外层挂多少都不会被触发。
    /// 1.19.0 只把那个手势从单击改成双击，位置一个字没动。
    @ViewBuilder
    private func chartCanvas(_ series: BarsSeries) -> some View {
        // 显式标注类型：`fullscreen ? nil : onTapChart` 直接内联会让
        // 编译器去猜 nil 的泛型上下文（CI 上这类三元最容易报 ambiguous）。
        let tap: (() -> Void)? = fullscreen ? nil : onTapChart
        let chart = KLineChart(bars: series.bars, period: period,
                               overlays: overlays, layout: layout,
                               compact: false, showVolume: true,
                               slotWidth: $slotWidth, cursor: $cursor,
                               onTapCanvas: tap,
                               scrollToDate: scrollToDate,
                               onConsumeScroll: onConsumeScroll)
        if fullscreen {
            // 全屏里不再「点图退出」。v1.11.0 有过这个行为，但光标要长按
            // 拖动，两者共用一个点击区：手指在图上任何一次触摸都可能是
            // 光标的第一帧，松手时又会触发 onTapGesture，用户刚拖出来的
            // 光标会顺手把全屏关掉。全屏退出只留右上角 ×，语义唯一。
            // 1.18.0：这里传的是 nil（tap），点图仍然只清光标。
            chart
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // 卡片态：右下角放大按钮，叠在图上、不占布局高度。
            //
            // 为什么是 overlay 而不是 HStack / VStack 里多一行：多一行就
            // 把图的高度挤掉 34pt，而这一版正在修「整块高度跳变」，不能再
            // 添一个会动的尺寸。overlay 不参与父视图布局，图仍是 260pt。
            //
            // 按钮参数（老板要的「两个方括号」= arrow.up.left.and.arrow.down.right）：
            // - 12pt semibold 图标 + 30×30 命中区：手指点 12pt 图标点不准；
            // - 底色 theme.card 0.86 + 圆角 6：图表右下角可能有蜡烛和量能柱，
            //   纯图标压在上面看不清；不透明一点又太抢，0.86 刚好透出底下；
            // - padding 4：贴着图边缘会被当成滚动条；
            // - 宽 30 + padding 4 = 34pt。1.17.0 轴宽从 44 收到 32，34 > 32
            //   横向**已经压进轴内 2pt**，但不会遮住刻度：竖屏 390×260 下
            //   轴下端刻度底边在 y≈198、按钮顶边在 y=226，纵向差 28pt；
            //   全屏态根本没有这个按钮，而全屏才是横屏宽轴（44pt）的场景；
            // - 它在 overlay 层、自己消费点击，长按光标在图上其他区域照常工作；
            //   而它不消费长按，长按落在按钮上时按钮的点击判定会取消，
            //   事件照常往上传给 KLineChart 的 cursorGesture。
            chart
                .frame(height: Self.cardChartHeight)
                .overlay(alignment: .bottomTrailing) {
                    Button {
                        Haptics.tap()
                        onExpand?()
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(theme.ink2)
                            .frame(width: 30, height: 30)
                            .background(
                                RoundedRectangle(cornerRadius: TJRadius.sm)
                                    .fill(theme.card.opacity(0.90))
                            )
                    }
                    .buttonStyle(PlainButtonStyle())
                    .padding(.trailing, 4)
                    .padding(.bottom, 4)
                    .accessibilityLabel("全屏查看 K 线")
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
                // 1.22.0：持仓成本线（中性色）。图上真画了才出现。
                if overlays.levels.contains(where: { $0.kind == .cost }) {
                    legendDot("成本", color: theme.ink2)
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
                .font(TJType.micro())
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
                    .font(TJType.micro())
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
            // 1.16.0：原来写的是「点图退出全屏」——v1.11.0 就把那个行为删了
            // （退出只留右上角 ×），这句话一直是错的。这版统一改成事实描述。
            parts.append("右上角 × 退出全屏")
        } else if onTapChart != nil {
            // 1.18.0：卡片态多了「点图进全屏」这个入口，脚注只说一句。
            // 1.19.0：改成双击——单击只滚动，脚注必须说准，否则用户会一直
            // 单击然后以为按钮坏了。
            // 放在最后一个 part：脚注讲「这图怎么用」，不是数据。
            parts.append("双击图或右下角按钮进全屏")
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
