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

// MARK: - 调色板
//
// 与网页端 `--kc-0..5` 同一组颜色：均线 0/1/2/3、布林 1/0/2、MACD 0/1/2、RSI 3。
// 两端共用服务端存的布局，颜色也对齐，否则同一套指标在网页和手机上像两套东西。
private let indPalette: [UInt32] = [0xFF7F5B, 0x6D8FFD, 0xB07CF5, 0xE8B83C, 0x8A94A6, 0x4FB0C6]

func indColor(_ index: Int) -> Color {
    let hex = indPalette[((index % indPalette.count) + indPalette.count) % indPalette.count]
    return Color(hex: hex)
}

// MARK: - 画图

/// 只在允许时挂手势的修饰器。
///
/// `simultaneousGesture` 的参数不能是 optional，所以不能写
/// `.simultaneousGesture(compact ? nil : g)`。这里把「挂不挂」变成一个
/// 类型层面的分支，缩略图走空分支，一行代价都没有。
private struct ZoomGestureModifier<G: Gesture>: ViewModifier {
    let enabled: Bool
    let gesture: G

    func body(content: Content) -> some View {
        if enabled {
            content.simultaneousGesture(gesture)
        } else {
            content
        }
    }
}

/// 蜡烛图。纯 SwiftUI Path 绘制，不引第三方图表库，也不塞 WebView：
/// 网页端那份是服务端内联 SVG，两端共用 `/api/v1/bars` 的数据和同一套规则，
/// 但各自用原生方式画，避免在 App 里跑一个隐藏的浏览器。
///
/// 颜色沿用全局「涨红跌绿」，取自 `theme.up` / `theme.down`，
/// 和上方行情报价永远是同一个方向。
///
/// 指标布局（`layout`）来自服务端 `chart_prefs`：均线和布林带叠在蜡烛上、
/// 可以同时开，副图只有一个。几何计算逐条对应 `internal/chart/chart.go`，
/// 包括副图高度取「扣掉量能后剩下的 26%」这条——两边各算一套就一定会漂移。
struct KLineChart: View {
    @Environment(\.theme) private var theme

    var bars: [KBar]
    var period: KPeriod
    var overlays: KOverlays
    var layout: ChartLayout
    /// 列表缩略图：不要坐标轴、不要量能、不要指标、不滚动。
    var compact: Bool
    var showVolume: Bool

    init(bars: [KBar], period: KPeriod, overlays: KOverlays = KOverlays(),
         layout: ChartLayout = ChartLayout(), compact: Bool = false, showVolume: Bool = true,
         slotWidth: Binding<CGFloat> = .constant(KLineChart.defaultSlot),
         cursor: Binding<Int?> = .constant(nil)) {
        self.bars = bars
        self.period = period
        self.overlays = overlays
        self.layout = compact ? ChartLayout() : layout
        self.compact = compact
        self.showVolume = showVolume
        _slotWidth = slotWidth
        _cursor = cursor
    }

    /// 默认蜡烛宽度。列表缩略图和详情图共用一个数，复位按钮也回到它。
    static let defaultSlot: CGFloat = 7
    /// 缩放上下限：再窄就看不清涨跌，再宽一屏放不下几根。
    static let minSlot: CGFloat = 2.5
    static let maxSlot: CGFloat = 26

    /// 每根蜡烛占多宽。默认 7pt，双指捏合在 [2.5, 26] 之间调：
    /// 放大到 26pt 能看清单根的开高低收，缩到 2.5pt 一屏能塞下一整年。
    ///
    /// 不按「根数」缩：蜡烛宽度才是眼睛真正感知的东西，而且它同时决定了
    /// 一屏能放多少根（宽度 = 根数 × slot），调一个量就够。
    ///
    /// 由外部传入而不是内部 @State：卡片头部要能放一个「复位」按钮，
    /// 捏到 26pt 之后用户需要一个明确的回到默认的出口。
    @Binding var slotWidth: CGFloat

    /// 光标选中的那根的下标，nil = 未选中（回到「只看图」）。
    ///
    /// 必须由外部持有：Canvas 外面包着 ScrollView，缩放或滚动都会让
    /// 图重建，写在内部的 @State 会被冲掉；而读数条又要读同一个下标，
    /// 两处各算一遍位置一定会漂移（v1.11.0 在 padBottom 上踩过同类的坑）。
    @Binding var cursor: Int?

    /// 画图时用的宽度，紧凑缩略图固定 3pt 不受缩放影响。
    private var slot: CGFloat { compact ? 3 : slotWidth }

    /// 画布在全局坐标系里的左边缘（会随滚动变化）。
    ///
    /// 换算 bar 下标必须用它：`DragGesture` 的 location 是全局坐标，而蜡烛
    /// 按「画布坐标」画——画布比视口宽（`max(geo.width, count*slot)`）且能
    /// 横向滚动。直接拿视口坐标除 slot，滚到中段时整条光标会偏一个屏宽。
    @State private var canvasMinX: CGFloat = 0

    /// 光标是否已激活（长按成立、手指还没松）。
    ///
    /// 放在图内部而不是 KLineCard：它只影响这一个 ScrollView 能不能滚，
    /// 读数条不读它，外部没有任何一处需要知道。放进 Panel 反而会破坏
    /// 「Panel 零 @State」的约定。
    ///
    /// 为什么需要它：`simultaneousGesture` 的语义是「两个手势一起认」，
    /// 长按成立后 ScrollView 依然在吃同一根手指的拖动，于是光标和图一起动，
    /// 读数对不上。光标激活期间把滚动关掉，两者才真正分工。
    @State private var cursorActive = false

    /// 是否已经做过「打开就对齐到最新」这一次滚动。
    ///
    /// 配合 onAppear 用：scrollDisabled 切换若触发 ScrollView 重建，
    /// onAppear 会再来一遍，图会跳回最右。用这个标记保证只对齐一次。
    @State private var didScrollToTail = false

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
                        .background(
                            // Canvas 的尺寸就是画布尺寸；记下它在全局坐标里的
                            // 左边缘，滚动时这个值会变，正好就是换算需要的量。
                            GeometryReader { inner in
                                Color.clear.preference(
                                    key: CanvasOriginKey.self,
                                    value: inner.frame(in: .global).minX
                                )
                            }
                        )
                        Color.clear
                            .frame(width: 1, height: 1)
                            .id("tail")
                    }
                }
                // 光标激活期间关掉滚动：单指按住后拖 = 只移光标，图完全不动。
                // 时序上是安全的——长按成立的瞬间手指还没移动，ScrollView
                // 尚未开始滚；松手立刻恢复，下一次轻扫照常滚动。
                //
                // 缩略图不参与：compact 下 cursorActive 永远为 false，
                // 写成一个 Bool 表达式而不是分支，免得类型推断多一处岔路。
                .scrollDisabled(!compact && cursorActive)
                .onPreferenceChange(CanvasOriginKey.self) { value in
                    if abs(value - canvasMinX) > 0.5 {
                        canvasMinX = value
                    }
                }
                .onAppear {
                    // 只在对这张图的「第一次出现」滚到最新。
                    //
                    // 本项最大的风险是：scrollDisabled 一变化，SwiftUI 若把
                    // ScrollView 当成新视图重建，onAppear 会再触发一次，
                    // 长按的瞬间图会「跳回最新」——用户看到的就是光标乱飞。
                    // 没有真机无法确认重建会不会发生，但可以把这个后果
                    // 从根上掐掉：位置只在首次出现时对齐一次，之后任何
                    // 重建都不会再动滚动位置。数据到齐走 onChange 那条路。
                    if !didScrollToTail {
                        didScrollToTail = true
                        scrollToTail(proxy)
                    }
                }
                .onChange(of: bars.count) { _ in scrollToTail(proxy) }
            }
            .overlay(
                axisOverlay(size: geo.size),
                alignment: .trailing
            )
            // 双指捏合缩放。放在 ScrollView 外层：ScrollView 自己吃单指拖动
            // （平移），捏合是双指，两者不冲突。缩略图不需要缩放。
            .modifier(ZoomGestureModifier(enabled: !compact, gesture: zoomGesture))
            // 长按后拖动出光标。simultaneousGesture 让 ScrollView 继续拿得到
            // 单指平移：两个手势并行，但只有长按先成立才会进入
            // `.second(true, …)` 分支，单纯左右滑永远到不了那里。
            //
            // 缩略图不挂：compact 下 cursor 恒为 nil（外部传 .constant），
            // 手势即使触发也写不进去，所以不必在类型层面再分支一次——
            // 多一个 `including:` 三元表达式，只会多一处推断风险。
            .simultaneousGesture(cursorGesture)
        }
        // 兜底：手势被系统打断（来电、切后台、全屏 cover 被关）时
        // SwiftUI 不保证回调 onEnded。若不在离场时复位，ScrollView 会
        // 带着 scrollDisabled(true) 回来——下次进全屏图就滚不动了。
        .onDisappear { cursorActive = false }
        .accessibilityLabel("\(period.label) K 线图，\(bars.count) 根")
    }

    /// 画布左边缘的 preference key。
    private struct CanvasOriginKey: PreferenceKey {
        static var defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
            value = nextValue()
        }
    }

    /// 长按 0.25s → 拖动，选中手指下那一根。
    ///
    /// 用 sequenced 而不是裸 DragGesture：裸拖动会和横向滚动抢同一个
    /// 单指手势，ScrollView 一定赢，光标就永远出不来；反过来若强行
    /// 高优先级，图就没法滚了。sequenced 把「长按成立」作为前置条件，
    /// 于是两者的分工是确定的：先按住不动 0.25s → 光标模式；
    /// 直接滑动 → 滚动。
    private var cursorGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.25)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { value in
                switch value {
                case .second(true, let drag):
                    // 长按已成立：先锁住滚动，再算下标。
                    // 顺序不重要（同一帧内一起提交），但先锁更贴合语义。
                    if !compact && !cursorActive {
                        cursorActive = true
                    }
                    guard let drag = drag else { return }
                    let next = barIndex(atGlobalX: drag.location.x)
                    // 只在跨到另一根时给一次触感：onChanged 每帧都来，
                    // 每次都震就是持续震动，反而没法用。
                    if next != cursor {
                        cursor = next
                        Haptics.select()
                    }
                default:
                    break
                }
            }
            .onEnded { _ in
                // 松手就消失，回到「只看图」，并立刻把滚动还回去。
                cursor = nil
                if cursorActive {
                    cursorActive = false
                }
            }
    }

    /// 全局横坐标 → bar 下标。
    ///
    /// `canvasMinX` 已经包含滚动偏移（它是画布在全局里的左边缘），
    /// 所以这里不需要再单独加一次 offset——多加一次正是本项最容易写错的地方。
    private func barIndex(atGlobalX x: CGFloat) -> Int? {
        guard !bars.isEmpty, slot > 0 else { return nil }
        let canvasX = x - canvasMinX
        let raw = Int((canvasX / slot).rounded(.down))
        return min(max(raw, 0), bars.count - 1)
    }

    /// 捏合缩放：手势开始时记下当前宽度，过程中按倍率算并写回 binding，
    /// 结束时把基准更新成当前宽度（否则下一轮 pinch 会从上次的倍率继续放大）。
    @State private var pinchBase: CGFloat = 0

    private var zoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                if pinchBase == 0 { pinchBase = slotWidth }
                slotWidth = clampSlot(pinchBase * value)
            }
            .onEnded { _ in
                slotWidth = clampSlot(slotWidth)
                pinchBase = 0
                Haptics.tap()
            }
    }

    private func clampSlot(_ w: CGFloat) -> CGFloat {
        return min(max(w, KLineChart.minSlot), KLineChart.maxSlot)
    }

    /// 打开就停在最新一根，左边是历史。
    private func scrollToTail(_ proxy: ScrollViewProxy) {
        guard !compact, !bars.isEmpty else { return }
        proxy.scrollTo("tail", anchor: .trailing)
    }

    // MARK: 几何
    //
    // 一块算出来的布局，绘制和右侧价格轴共用：各算一遍是两端数字对不上的根源
    // （网页端 legendRows/drawLegend 踩过同一个坑）。

    private struct Geom {
        var axisW: CGFloat
        var padTop: CGFloat
        var padBottom: CGFloat
        var plotW: CGFloat
        var plotTop: CGFloat
        var plotBottom: CGFloat
        var volTop: CGFloat
        var volH: CGFloat
        var panelTop: CGFloat
        var panelBot: CGFloat
    }

    /// 日期标签的字高。9pt 等宽字的一行约 11pt（含降部），
    /// 底部留白按它算，不能再凭感觉给 14。
    private static let axisLabelH: CGFloat = 11
    /// 日期标签基线距底边：留 5pt，字的下沿不会贴到卡片边。
    private static let axisLabelInset: CGFloat = 5

    private func geometry(_ size: CGSize) -> Geom? {
        guard !bars.isEmpty, size.width > 1 else { return nil }
        // 右轴宽跟着画布走：44pt 是按 390pt 竖屏定的，全屏横屏 ~800pt 时
        // 价格数字（9pt 等宽，"1,234.56" 约 9 字宽 ≈ 49pt）挤在一条里会贴边。
        // 按宽度 7% 放大并封顶 72：竖屏 390 → 44（不变），横屏 800 → 56。
        let axis = compact ? 0 : min(max(44, size.width * 0.07), 72)
        var g = Geom(axisW: axis,
                     padTop: compact ? 2 : 6,
                     // 底部 = 标签下沿留白 + 字高 + 字顶与量能柱的缝。
                     // 14 装不下 11pt 的字（旧值把基线画在 height-2 且
                     // anchor .center，下半截整块出界）。
                     padBottom: compact ? 1 : (Self.axisLabelInset + Self.axisLabelH + 3),
                     plotW: 0, plotTop: 0, plotBottom: 0,
                     volTop: 0, volH: 0, panelTop: 0, panelBot: 0)
        g.plotW = size.width - g.axisW
        g.plotTop = g.padTop
        g.plotBottom = size.height - g.padBottom

        // 量能先扣，再从剩下的空间里给副图。两边都按整图高度扣会把蜡烛压到 38%，
        // 副图比它解释的行情还高。
        if showVolume && !compact {
            g.volH = size.height * 0.18
            g.volTop = g.plotBottom - g.volH
            g.plotBottom = g.volTop - 4
        }
        if !compact, layout.sub != nil {
            let avail = g.plotBottom - g.plotTop
            var ph = avail * 0.26
            if ph > 140 { ph = 140 }
            // 副图至少要有 40pt 才看得出柱状图，但矮图上这个下限会让它反超蜡烛，
            // 所以再夹到可用高度的三分之一。
            let floor = min(40, avail / 3)
            if ph < floor { ph = floor }
            g.panelBot = g.plotBottom - 2
            g.panelTop = g.panelBot - ph
            g.plotBottom = g.panelTop - 6
        }
        return g
    }

    // MARK: 价格刻度

    /// 价格轴范围：蜡烛的高低点，并且必须包含所有叠加价格——
    /// 止损在最低点下方时不能被裁掉，否则用户以为止损在图上。
    ///
    /// 主图上的指标也要算进去：250 日均线在一段上涨里可能远高于可见蜡烛，
    /// 漏掉它这条线就被推到图外，看起来像数据没了。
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
        for ind in layout.main {
            for line in ind.lines {
                for v in line.values where v.isFinite {
                    lo = min(lo, v)
                    hi = max(hi, v)
                }
            }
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
        guard let range = priceRange(), let g = geometry(size) else { return }
        let lo = range.lo
        let hi = range.hi
        let step = g.plotW / CGFloat(bars.count)
        let bodyW = max(min(step * 0.86, 16), 0.8)
        let plotH = max(g.plotBottom - g.plotTop, 1)

        func y(_ price: Double) -> CGFloat {
            return g.plotTop + CGFloat((hi - price) / (hi - lo)) * plotH
        }
        func x(_ index: Int) -> CGFloat {
            return step * (CGFloat(index) + 0.5)
        }

        // 网格：四条横线，给价格一个参照。
        let gridLines = compact ? 2 : 4
        for i in 0...gridLines {
            let gy = g.plotTop + plotH * CGFloat(i) / CGFloat(gridLines)
            var path = Path()
            path.move(to: CGPoint(x: 0, y: gy))
            path.addLine(to: CGPoint(x: g.plotW, y: gy))
            ctx.stroke(path, with: .color(theme.divider.opacity(0.55)),
                       lineWidth: compact ? 0.5 : 0.6)
        }

        // 量能：独立的一条带子，颜色跟随当日涨跌。
        if g.volH > 0 {
            var maxVol = 0.0
            for b in bars where b.volume > maxVol { maxVol = b.volume }
            if maxVol > 0 {
                for (i, b) in bars.enumerated() {
                    var h = CGFloat(b.volume / maxVol) * (g.volH - 2)
                    if h < 0.4 && b.volume > 0 { h = 0.4 }
                    let rect = CGRect(x: x(i) - bodyW / 2, y: g.volTop + (g.volH - 1) - h,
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

        // 主图指标：均线 / 布林带，画在蜡烛之上。
        for ind in layout.main {
            drawLines(ctx, ind: ind, x: x, y: y)
        }

        // 叠加横线：止损 / 买点 / 目标 / 区间。
        for level in overlays.levels where level.price > 0 {
            let ly = y(level.price)
            guard ly >= g.plotTop - 1, ly <= g.plotBottom + 1 else { continue }
            var path = Path()
            path.move(to: CGPoint(x: 0, y: ly))
            path.addLine(to: CGPoint(x: g.plotW, y: ly))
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

        // 副图：MACD / RSI / 均线 / 布林之一。
        if let sub = layout.sub, g.panelBot - g.panelTop >= 8 {
            drawPanel(ctx, ind: sub, geom: g, x: x, width: size.width)
        }

        // 日期轴：首、中、尾三个，缩略图不画。
        if !compact {
            let marks = bars.count > 4 ? [0, bars.count / 2, bars.count - 1] : [0, bars.count - 1]
            // 一屏跨了交易日，分钟线的标签就得带日期（同服务端 chart.axisLabel）。
            let multiDay = bars.count > 1
                && String(bars[0].date.prefix(10)) != String(bars[bars.count - 1].date.prefix(10))
            // anchor.y = 1（.bottom）让 y 变成字的底边，而不是中心——
            // 旧代码 y = height-2 且 anchor .center，9pt 字的下半截出界。
            // 字底距画布底 axisLabelInset，字顶与量能带之间还剩 3pt。
            let labelY = size.height - Self.axisLabelInset
            for (k, i) in marks.enumerated() {
                let label = period.axisLabel(bars[i].date, multiDay: multiDay)
                var tx = x(i)
                var anchor: UnitPoint = .center
                if k == 0 {
                    tx = 1
                    anchor = .leading
                } else if k == marks.count - 1 {
                    tx = g.plotW - 1
                    anchor = .trailing
                }
                // 水平方向沿用 .leading / .center / .trailing，首尾标签
                // 才不会跑出图外；只把纵向改成贴底。
                ctx.draw(axisTextValue(label),
                         at: CGPoint(x: tx, y: labelY),
                         anchor: UnitPoint(x: anchor.x, y: 1))
            }
        }

        // 十字光标：最后画，压在网格、蜡烛、指标、叠加线之上——
        // 它是「我现在在看这一根」的指示，必须最清楚。
        if let index = cursor, index >= 0, index < bars.count, !compact {
            drawCursor(ctx, index: index, g: g, size: size, x: x, y: y)
        }
    }

    /// 十字光标：一条竖虚线 + 一条横虚线（对齐收盘价）+ 轴上的价格标签。
    ///
    /// 竖线画在选中那根的中心，与蜡烛共用同一个 `x(i)`：另算一遍位置
    /// 迟早会和蜡烛错开半根（读数条同理，所以下标只由 KLineCard 持有）。
    private func drawCursor(_ ctx: GraphicsContext, index: Int, g: Geom, size: CGSize,
                            x: (Int) -> CGFloat, y: (Double) -> CGFloat) {
        let bar = bars[index]
        let cx = x(index)
        let cy = y(bar.close)
        let dash = StrokeStyle(lineWidth: 1, dash: [3, 3])
        let lineColor = theme.ink3

        // 竖虚线：从绘图区顶到量能带底（含量能，让用户能对上成交量）。
        var vLine = Path()
        vLine.move(to: CGPoint(x: cx, y: g.plotTop))
        vLine.addLine(to: CGPoint(x: cx, y: g.volH > 0 ? g.volTop + g.volH : g.plotBottom))
        ctx.stroke(vLine, with: .color(lineColor), style: dash)

        // 横虚线：对齐选中那根的收盘价，只在主图范围内。
        var hLine = Path()
        hLine.move(to: CGPoint(x: 0, y: cy))
        hLine.addLine(to: CGPoint(x: g.plotW, y: cy))
        ctx.stroke(hLine, with: .color(lineColor), style: dash)

        // 右侧轴上的实心价格标签：不让用户自己去轴上找那个数字。
        // 位置在 axisW 之内、水平居中，纵向以 cy 为中心并夹在图内，
        // 否则最上/最下那根的价格标签会有一半跑到画布外。
        let labelText = TJFormat.price(bar.close)
        let labelH: CGFloat = 14
        let labelW = max(g.axisW - 4, 34)
        let labelY = min(max(cy - labelH / 2, g.plotTop), size.height - labelH - 1)
        let labelRect = CGRect(x: g.plotW + 2, y: labelY, width: labelW, height: labelH)
        ctx.fill(Path(roundedRect: labelRect, cornerRadius: 3),
                 with: .color(theme.ink))
        ctx.draw(Text(labelText)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundColor(theme.card),
                 at: CGPoint(x: labelRect.midX, y: labelRect.midY),
                 anchor: .center)

        // 选中那根的日期：贴在图上方，避免和底部日期轴打架。
        // 用和轴标签同一套 period.axisLabel，跨日规则与服务端一致。
        let multiDay = bars.count > 1
            && String(bars[0].date.prefix(10)) != String(bars[bars.count - 1].date.prefix(10))
        let dateText = period.axisLabel(bar.date, multiDay: multiDay)
        let dateH: CGFloat = 14
        // 三个参数必须同为 CGFloat：`dateText.count` 是 Int，直接乘 6 再和
        // 字面量 46 一起放进 min/max，编译器推不出泛型类型（CI 报
        // "type of expression is ambiguous without a type annotation"）。
        let dateW = min(max(CGFloat(dateText.count) * 6 + 10, 46), g.plotW)
        // 竖线靠右时把日期牌放到左边，否则会顶出绘图区右缘。
        let dateX = min(max(cx - dateW / 2, 1), g.plotW - dateW - 1)
        let dateRect = CGRect(x: dateX, y: g.plotTop + 1, width: dateW, height: dateH)
        ctx.fill(Path(roundedRect: dateRect, cornerRadius: 3),
                 with: .color(theme.ink))
        ctx.draw(Text(dateText)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundColor(theme.card),
                 at: CGPoint(x: dateRect.midX, y: dateRect.midY),
                 anchor: .center)
    }

    /// 一条指标里的所有折线。NaN 处断笔——连着画下去会画出一条到地板上的线，
    /// 那是「均线从三月开始」和「股票崩了」的区别。
    private func drawLines(_ ctx: GraphicsContext, ind: Indicator,
                           x: (Int) -> CGFloat, y: (Double) -> CGFloat) {
        for line in ind.lines where line.kind != .hist {
            var path = Path()
            var started = false
            for (i, v) in line.values.enumerated() {
                guard i < bars.count else { break }
                guard v.isFinite else {
                    started = false
                    continue
                }
                let pt = CGPoint(x: x(i), y: y(v))
                if started {
                    path.addLine(to: pt)
                } else {
                    path.move(to: pt)
                    started = true
                }
            }
            guard !path.isEmpty else { continue }
            ctx.stroke(path, with: .color(indColor(line.color)), lineWidth: 1)
        }
    }

    /// 副图：一条分界线、一个可选的零轴、柱状图、折线、标题和右边缘刻度。
    private func drawPanel(_ ctx: GraphicsContext, ind: Indicator, geom g: Geom,
                           x: (Int) -> CGFloat, width: CGFloat) {
        var lo = ind.fixedLo
        var hi = ind.fixedHi
        if !ind.hasFixed {
            lo = .infinity
            hi = -.infinity
            for line in ind.lines {
                for v in line.values where v.isFinite {
                    lo = min(lo, v)
                    hi = max(hi, v)
                }
            }
            if !lo.isFinite || !hi.isFinite {
                lo = 0
                hi = 1
            }
            if ind.zero {
                // 柱状图永远不碰零就会看起来一直为正，把轴锚到 0 才诚实。
                lo = min(lo, 0)
                hi = max(hi, 0)
            }
            if hi == lo {
                let pad = max(abs(hi) * 0.01, 0.0001)
                lo -= pad
                hi += pad
            } else {
                let pad = (hi - lo) * 0.08
                lo -= pad
                hi += pad
            }
        }
        let top = g.panelTop
        let bot = g.panelBot
        let h = max(bot - top, 1)
        func yOf(_ v: Double) -> CGFloat {
            return top + CGFloat((hi - v) / (hi - lo)) * h
        }

        var edge = Path()
        edge.move(to: CGPoint(x: 0, y: top))
        edge.addLine(to: CGPoint(x: g.plotW, y: top))
        ctx.stroke(edge, with: .color(theme.divider), lineWidth: 0.6)

        if ind.zero && lo < 0 && hi > 0 {
            let z = yOf(0)
            var zl = Path()
            zl.move(to: CGPoint(x: 0, y: z))
            zl.addLine(to: CGPoint(x: g.plotW, y: z))
            ctx.stroke(zl, with: .color(theme.divider.opacity(0.7)),
                       style: StrokeStyle(lineWidth: 0.6, dash: [2, 3]))
        }

        // 柱状图先画，DIF/DEA 压在它上面。
        for line in ind.lines where line.kind == .hist {
            let zero = yOf(0)
            for (i, v) in line.values.enumerated() {
                guard i < bars.count, v.isFinite else { continue }
                let y = yOf(v)
                var topY = y
                var hgt = zero - y
                if hgt < 0 {
                    topY = zero
                    hgt = -hgt
                }
                if hgt < 0.4 { hgt = 0.4 }
                let rect = CGRect(x: x(i) - 0.8, y: topY, width: 1.6, height: hgt)
                ctx.fill(Path(rect), with: .color(indColor(line.color)))
            }
        }
        drawLines(ctx, ind: ind, x: x, y: yOf)

        // 标题：「MACD: -0.01」。标签本身已带参数，最新值加冒号分隔，
        // 否则一串数字眼睛分不开。
        var title = ind.label
        if let last = IndMath.lastValue(ind) {
            title += ": " + String(format: "%.2f", last)
        }
        ctx.draw(Text(title).font(.system(size: 9)).foregroundColor(theme.ink3),
                 at: CGPoint(x: 2, y: top + 9), anchor: .leading)

        // 右边缘刻度只留两个，40pt 的带子里塞更多就挤成一团。
        if !ind.ratio {
            ctx.draw(axisTextValue(TJFormat.price(hi)), at: CGPoint(x: width - 1, y: top + 9), anchor: .trailing)
        }
        if ind.hasFixed {
            ctx.draw(axisTextValue(String(format: "%.0f", lo)),
                     at: CGPoint(x: width - 1, y: bot - 1), anchor: .trailing)
        }
    }

    /// 右侧价格轴。单独一层、不随横向滚动走，否则往左滑就看不到刻度了。
    ///
    /// 宽度取 `g.axisW`（不再是写死的 44）：全屏横屏时按画布宽度放大，
    /// 价格数字才不贴边。文字统一留 3pt 右内边距，否则最右一位数字会压到
    /// 卡片边缘。
    @ViewBuilder
    private func axisOverlay(size: CGSize) -> some View {
        if compact {
            EmptyView()
        } else if let range = priceRange(), let g = geometry(size) {
            let plotH = max(g.plotBottom - g.plotTop, 1)
            ZStack(alignment: .topTrailing) {
                Rectangle()
                    .fill(theme.card.opacity(0.92))
                    .frame(width: g.axisW)
                VStack(alignment: .trailing, spacing: 0) {
                    axisText(TJFormat.price(range.hi))
                        // 顶部留 2pt：padTop 只有 6，减完是 0，字会顶到画布上沿。
                        .padding(.top, max(g.padTop - 6, 2))
                        .padding(.trailing, 3)
                    Spacer(minLength: 0)
                    axisText(TJFormat.price(range.lo))
                        .padding(.bottom, size.height - g.plotBottom - 8)
                        .padding(.trailing, 3)
                }
                .frame(width: g.axisW, alignment: .trailing)
                // 叠加线的价格，画在它自己的高度上：止损在哪一眼可见。
                ForEach(Array(overlays.levels.enumerated()), id: \.offset) { pair in
                    if pair.element.price > 0 {
                        let ly = g.plotTop + CGFloat((range.hi - pair.element.price) / (range.hi - range.lo)) * plotH
                        if ly >= 0 && ly <= g.plotBottom {
                            axisText(TJFormat.price(pair.element.price),
                                     color: levelColor(pair.element.kind))
                                .offset(x: -4, y: ly - 6)
                        }
                    }
                }
            }
            .frame(width: g.axisW, height: size.height)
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
