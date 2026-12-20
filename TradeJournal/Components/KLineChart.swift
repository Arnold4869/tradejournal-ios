import SwiftUI

// MARK: - 图上叠加物
//
// 和网页端 `internal/chart.Level/Point` 一一对应：止损、买点、目标画横线，
// 成交和观察日志画点。价格没填的东西不画线——0 不是「未知」，画出来就是假的。

enum KLevelKind: String {
    case stop, entry, target, range
}

struct KLevel: Equatable {
    var price: Double
    var label: String
    var kind: KLevelKind
}

enum KPointKind: String {
    case trade, log
}

struct KPoint: Equatable {
    /// 日级时间戳（"2026-12-18"）。画在分钟图上时钉到当天最后一根。
    var date: String
    var price: Double
    var kind: KPointKind
}

struct KOverlays {
    var levels: [KLevel]
    var points: [KPoint]

    init(levels: [KLevel] = [], points: [KPoint] = []) {
        self.levels = levels
        self.points = points
    }

    var isEmpty: Bool { levels.isEmpty && points.isEmpty }
}

// MARK: - 从业务对象生成叠加物

extension KOverlays {
    /// 计划：止损线、买点线、各档目标线，外加每笔成交。
    ///
    /// 只画真正填过的价格：没设止损就没有止损线，买点是自由文本（"960-980"）
    /// 时取下界——那是真正会触发的位置。
    static func forPlan(_ plan: Plan) -> KOverlays {
        var levels: [KLevel] = []
        if let stop = plan.planStop, stop > 0 {
            levels.append(KLevel(price: stop, label: "止损 " + TJFormat.price(stop), kind: .stop))
        }
        if let entry = TJFormat.lowerPrice(plan.planEntry) {
            levels.append(KLevel(price: entry, label: "买点 " + TJFormat.price(entry), kind: .entry))
        }
        for (i, target) in plan.planTargets.enumerated() where target.price > 0 {
            levels.append(KLevel(price: target.price,
                                 label: "目标\(i + 1) " + TJFormat.price(target.price),
                                 kind: .target))
        }
        var points: [KPoint] = []
        for trade in plan.trades where trade.price > 0 {
            points.append(KPoint(date: String(trade.tradedAt.prefix(10)),
                                 price: trade.price, kind: .trade))
        }
        return KOverlays(levels: levels, points: points)
    }

    /// 关注：观察区间的上下限，加上每条带价格的观察日志。
    static func forWatch(_ watch: Watch) -> KOverlays {
        var levels: [KLevel] = []
        if let low = watch.watchLow, low > 0 {
            levels.append(KLevel(price: low, label: "下限 " + TJFormat.price(low), kind: .range))
        }
        if let high = watch.watchHigh, high > 0 {
            levels.append(KLevel(price: high, label: "上限 " + TJFormat.price(high), kind: .range))
        }
        var points: [KPoint] = []
        for log in watch.logs {
            guard let price = log.price, price > 0, log.date.count >= 10 else { continue }
            points.append(KPoint(date: String(log.date.prefix(10)), price: price, kind: .log))
        }
        return KOverlays(levels: levels, points: points)
    }
}

// MARK: - 画图

/// 蜡烛图。纯 SwiftUI Path 绘制，不引第三方图表库，也不塞 WebView：
/// 网页端那份是服务端内联 SVG，两端共用 `/api/v1/bars` 的数据和同一套规则，
/// 但各自用原生方式画，避免在 App 里跑一个隐藏的浏览器。
///
/// 颜色沿用全局「涨红跌绿」，取自 `theme.up` / `theme.down`，
/// 和上方行情报价永远是同一个方向。
struct KLineChart: View {
    @Environment(\.theme) private var theme

    var bars: [KBar]
    var period: KPeriod
    var overlays: KOverlays
    /// 列表缩略图：不要坐标轴、不要量能、不滚动。
    var compact: Bool
    var showVolume: Bool

    /// 每根蜡烛占多宽。固定值而不是按数量平铺：一根蜡烛 2pt 宽就只剩糊，
    /// 宁可横向滚动，让 120 根日 K 真的能看清单根的开高低收。
    private var slot: CGFloat { compact ? 3 : 7 }

    var body: some View {
        GeometryReader { geo in
            let count = max(bars.count, 1)
            let width = compact ? geo.size.width : max(geo.size.width, CGFloat(count) * slot)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        Canvas { ctx, size in
                            draw(ctx, size: size)
                        }
                        .frame(width: width, height: geo.size.height)
                        Color.clear
                            .frame(width: 1, height: 1)
                            .id("tail")
                    }
                }
                .onAppear { scrollToTail(proxy) }
                .onChange(of: bars.count) { _ in scrollToTail(proxy) }
            }
            .overlay(
                axisOverlay(height: geo.size.height),
                alignment: .trailing
            )
        }
        .accessibilityLabel("\(period.label) K 线图，\(bars.count) 根")
    }

    /// 打开就停在最新一根，左边是历史。
    private func scrollToTail(_ proxy: ScrollViewProxy) {
        guard !compact, !bars.isEmpty else { return }
        proxy.scrollTo("tail", anchor: .trailing)
    }

    // MARK: 价格刻度

    /// 价格轴范围：蜡烛的高低点，并且必须包含所有叠加价格——
    /// 止损在最低点下方时不能被裁掉，否则用户以为止损在图上。
    private func priceRange() -> (lo: Double, hi: Double)? {
        guard !bars.isEmpty else { return nil }
        var lo = bars[0].low
        var hi = bars[0].high
        for b in bars {
            lo = min(lo, b.low)
            hi = max(hi, b.high)
        }
        for level in overlays.levels where level.price > 0 {
            lo = min(lo, level.price)
            hi = max(hi, level.price)
        }
        for point in overlays.points where point.price > 0 {
            lo = min(lo, point.price)
            hi = max(hi, point.price)
        }
        guard lo.isFinite, hi.isFinite, hi > 0 else { return nil }
        if hi == lo {
            // 一条平线也要有个带子可以画。
            let pad = max(hi * 0.01, 0.0001)
            return (lo - pad, hi + pad)
        }
        let pad = (hi - lo) * 0.04
        return (lo - pad, hi + pad)
    }

    // MARK: 绘制

    /// `GraphicsContext` 按值传：Canvas 闭包给的参数是 `let`，写 `inout` 编译不过，
    /// 而且它的绘制方法本身不改结构，直接传值即可。
    private func draw(_ ctx: GraphicsContext, size: CGSize) {
        guard let range = priceRange(), size.width > 1 else { return }
        let axisW: CGFloat = compact ? 0 : 44
        let padTop: CGFloat = compact ? 2 : 6
        let padBottom: CGFloat = compact ? 1 : 14
        let volH = (showVolume && !compact) ? size.height * 0.18 : 0
        let plotW = size.width - axisW
        let plotBottom = size.height - padBottom - (volH > 0 ? volH + 4 : 0)
        let plotH = max(plotBottom - padTop, 1)
        let lo = range.lo
        let hi = range.hi
        let step = plotW / CGFloat(bars.count)
        let bodyW = max(min(step * 0.66, 12), 0.8)

        func y(_ price: Double) -> CGFloat {
            return padTop + CGFloat((hi - price) / (hi - lo)) * plotH
        }
        func x(_ index: Int) -> CGFloat {
            return step * (CGFloat(index) + 0.5)
        }

        // 网格：四条横线，给价格一个参照。
        let gridLines = compact ? 2 : 4
        for i in 0...gridLines {
            let gy = padTop + plotH * CGFloat(i) / CGFloat(gridLines)
            var path = Path()
            path.move(to: CGPoint(x: 0, y: gy))
            path.addLine(to: CGPoint(x: plotW, y: gy))
            ctx.stroke(path, with: .color(theme.divider.opacity(0.55)),
                       lineWidth: compact ? 0.5 : 0.6)
        }

        // 量能：独立的一条带子，颜色跟随当日涨跌。
        if volH > 0 {
            var maxVol = 0.0
            for b in bars where b.volume > maxVol { maxVol = b.volume }
            if maxVol > 0 {
                let volTop = plotBottom + 4
                for (i, b) in bars.enumerated() {
                    var h = CGFloat(b.volume / maxVol) * (volH - 1)
                    if h < 0.5 && b.volume > 0 { h = 0.5 }
                    let rect = CGRect(x: x(i) - bodyW / 2, y: volTop + (volH - 1) - h,
                                      width: bodyW, height: h)
                    ctx.fill(Path(rect), with: .color(volColor(i).opacity(0.55)))
                }
            }
        }

        // 蜡烛。涨跌口径与网页端一致：收在前收之上为红，否则为绿。
        for (i, b) in bars.enumerated() {
            let color = candleColor(i)
            var wick = Path()
            wick.move(to: CGPoint(x: x(i), y: y(b.high)))
            wick.addLine(to: CGPoint(x: x(i), y: y(b.low)))
            ctx.stroke(wick, with: .color(color), lineWidth: compact ? 0.6 : 1)

            let top = y(max(b.open, b.close))
            var bottom = y(min(b.open, b.close))
            if bottom - top < 0.8 { bottom = top + 0.8 }
            let rect = CGRect(x: x(i) - bodyW / 2, y: top, width: bodyW, height: bottom - top)
            ctx.fill(Path(rect), with: .color(color))
        }

        // 叠加横线：止损 / 买点 / 目标 / 区间。
        for level in overlays.levels where level.price > 0 {
            let ly = y(level.price)
            guard ly >= padTop - 1, ly <= plotBottom + 1 else { continue }
            var path = Path()
            path.move(to: CGPoint(x: 0, y: ly))
            path.addLine(to: CGPoint(x: plotW, y: ly))
            ctx.stroke(path, with: .color(levelColor(level.kind).opacity(0.85)),
                       style: StrokeStyle(lineWidth: 1, dash: level.kind == .target ? [1, 3] : [4, 3]))
        }

        // 叠加点：成交与观察日志。日级日期落到当天最后一根上，
        // 否则画在分钟图上时一个点都出现不了。
        if !overlays.points.isEmpty {
            var exact: [String: Int] = [:]
            var lastOfDay: [String: Int] = [:]
            for (i, b) in bars.enumerated() {
                exact[b.date] = i
                if !b.day.isEmpty { lastOfDay[b.day] = i }
            }
            for point in overlays.points where point.price > 0 {
                var index = exact[point.date]
                if index == nil { index = lastOfDay[String(point.date.prefix(10))] }
                guard let i = index else { continue }
                let r: CGFloat = compact ? 1.6 : 2.6
                let rect = CGRect(x: x(i) - r, y: y(point.price) - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: rect), with: .color(pointColor(point.kind)))
            }
        }

        // 日期轴：首、中、尾三个，缩略图不画。
        if !compact {
            let marks = bars.count > 4 ? [0, bars.count / 2, bars.count - 1] : [0, bars.count - 1]
            // 一屏跨了交易日，分钟线的标签就得带日期（同服务端 chart.axisLabel）。
            let multiDay = bars.count > 1
                && String(bars[0].date.prefix(10)) != String(bars[bars.count - 1].date.prefix(10))
            for (k, i) in marks.enumerated() {
                let label = period.axisLabel(bars[i].date, multiDay: multiDay)
                var tx = x(i)
                var anchor: UnitPoint = .center
                if k == 0 {
                    tx = 1
                    anchor = .leading
                } else if k == marks.count - 1 {
                    tx = plotW - 1
                    anchor = .trailing
                }
                ctx.draw(axisTextValue(label), at: CGPoint(x: tx, y: size.height - 2), anchor: anchor)
            }
        }
    }

    /// 右侧价格轴。单独一层、不随横向滚动走，否则往左滑就看不到刻度了。
    @ViewBuilder
    private func axisOverlay(height: CGFloat) -> some View {
        if compact {
            EmptyView()
        } else if let range = priceRange() {
            let padTop: CGFloat = 6
            let padBottom: CGFloat = 14
            let volH = showVolume ? height * 0.18 : 0
            let plotBottom = height - padBottom - (volH > 0 ? volH + 4 : 0)
            let plotH = max(plotBottom - padTop, 1)
            ZStack(alignment: .topTrailing) {
                Rectangle()
                    .fill(theme.card.opacity(0.92))
                    .frame(width: 44)
                VStack(alignment: .trailing, spacing: 0) {
                    axisText(TJFormat.price(range.hi))
                        .padding(.top, padTop - 6)
                    Spacer(minLength: 0)
                    axisText(TJFormat.price(range.lo))
                        .padding(.bottom, padBottom - 8)
                }
                .frame(width: 44, alignment: .trailing)
                // 叠加线的价格，画在它自己的高度上：止损在哪一眼可见。
                ForEach(Array(overlays.levels.enumerated()), id: \.offset) { pair in
                    if pair.element.price > 0 {
                        let ly = padTop + CGFloat((range.hi - pair.element.price) / (range.hi - range.lo)) * plotH
                        if ly >= 0 && ly <= plotBottom {
                            axisText(TJFormat.price(pair.element.price),
                                     color: levelColor(pair.element.kind))
                                .offset(x: -4, y: ly - 6)
                        }
                    }
                }
            }
            .frame(width: 44, height: height)
        }
    }

    /// Canvas 只能画 `Text`，不能画 `some View`，所以轴的文字有两条出口：
    /// 一条给 Canvas，一条给 SwiftUI 布局层。
    private func axisTextValue(_ text: String) -> Text {
        return Text(text).font(.system(size: 9, design: .monospaced))
    }

    private func axisText(_ text: String, color: Color? = nil) -> some View {
        Text(text)
            .font(.system(size: 9, design: .monospaced))
            .foregroundColor(color ?? theme.ink3)
    }

    private func candleColor(_ i: Int) -> Color {
        let b = bars[i]
        if i > 0 && b.close < bars[i - 1].close { return theme.down }
        if i == 0 && b.close < b.open { return theme.down }
        return theme.up
    }

    private func volColor(_ i: Int) -> Color {
        return candleColor(i)
    }

    private func levelColor(_ kind: KLevelKind) -> Color {
        switch kind {
        case .stop: return theme.down
        case .entry: return theme.accent
        case .target: return theme.up
        case .range: return theme.ink3
        }
    }

    private func pointColor(_ kind: KPointKind) -> Color {
        switch kind {
        case .trade: return theme.ink
        case .log: return theme.accent
        }
    }
}
