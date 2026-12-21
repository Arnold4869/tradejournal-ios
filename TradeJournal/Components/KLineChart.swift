import SwiftUI

// MARK: - 图上叠加物
//
// 和网页端 `internal/chart.Level/Point` 一一对应：止损、买点、目标画横线，
// 成交和观察日志画点。价格没填的东西不画线——0 不是「未知」，画出来就是假的。

enum KLevelKind: String {
    case stop, entry, target, range
    /// 1.22.0：持仓成本线。中性色（ink2）——它既不是止损也不是目标，
    /// 不用涨跌色，避免被读成「这条线在预警什么」。
    case cost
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

// MARK: - 自动高低点
//
// 老板：「在 k 线上，一些高低点也显示出来，方便一眼看到……再画一个横线、虚线，
// 标明它的价格。范围的话，就是……同一个副图的最低点和一个阶段性的高点、低点这些」。
//
// 1.18.0：上面那句「横线、虚线」已被老板自己收回——「不要那个虚线横线了」。
// 主图高低点现在只有**三角 + 价格牌**（见 drawMarks），不再有横贯的虚线。
// 副图最低点那条短线是另一回事（它画在副图自己的坐标系里），保留。
//
// 三个来源，全部由 `bars` 直接算出来，不调服务端、不存状态：
//   1. 全局最高 / 最低：`max(high)` 与 `min(low)`，恒定标注；
//   2. 阶段性摆动点：分形判定（左右各 5 根），去重后按**摆动幅度**挑 3 高 3 低
//      （1.17.0 之前按价格绝对值挑，回撤低点会被更低的三个点挤掉，见 select()）；
//   3. 副图最低点：副图自己的坐标系里画，绝不进主图价格轴（量纲不同）。
//
// 为什么不在可视窗口内算：1.15.0 的教训是指标必须在全序列上算，否则窗口
// 一动、MA60 的前 29 根就变成 NaN；摆动点同理——只在窗口内判定的话，滚一下
// 标记就换一批，用户会以为行情变了。这里吃的永远是传入 `KLineChart` 的完整
// `bars`，与滚动、缩放无关，所以是 `bars` 的纯函数。

enum KMarkKind: String {
    case high, low
}

/// 一个自动识别出来的高低点。下标就是 `bars` 里的下标，价格取自那根的 high/low。
/// 1.17.0 起加 `Hashable`：`swingMagnitudes` 用 `KMark` 本身做幅度表的键。
/// 三个存储属性（Int / Double / String 枚举）本来就都是 Hashable，
/// 合成实现足够；不加的话 Dictionary 下标直接编译不过。
struct KMark: Equatable, Hashable {
    var index: Int
    var price: Double
    var kind: KMarkKind
}

/// 分形摆动点识别。**纯函数**：同样的 `bars` 永远得到同样的结果。
///
/// 参数为什么是这三个数（报告里有完整论证，这里只留结论）：
/// - `span = 5`：一个摆动点至少横跨 11 根，竖屏一屏约 40 根，正好是「一浪」
///   的尺度；3 会把 7 根的小回抽也当转折，8 在 40 根里挤不出几个候选。
/// - `limit = 3`（每侧）：一屏 6 个三角 + 6 个价格文字是肉眼能分辨的上限，
///   再多三角和文字互相压住，反而看不出是哪个点。
///   （1.18.0 之前还有 6 条贯穿的虚线，已删——那条横线才是真正压住行情的东西。）
/// - `dedupeRatio = 0.005` / `dedupeGap = 5`：价格差不到 0.5% 且相隔不到 5 根
///   的两个摆动点，在 9pt 字下就是同一个数字，中间也没有 K 线形成「一浪」。
///   **实测结论（必须写清楚，否则下一个人会以为它在干活）**：span=5 时两个
///   同类分形点天然相隔 ≥6 根——若相隔 k≤5，两者互为对方邻域，会同时要求
///   `A.high < B.high` 与 `B.high < A.high`，矛盾。同理全局极值与同类分形点
///   相隔也必 >5（否则那个分形点要高过全局最高）。所以这条规则在 span=5 下
///   **结构上不可能触发**，它是防御性的：真正把噪声挡在外面的是 span=5 本身
///   和下面的 `selectGap`。逻辑仍单独测过（`_out/swing_check_gen.py` 直接喂
///   构造好的候选表），将来若把 span 调小到 3，它会立刻开始生效。
enum SwingMath {
    /// 分形左右各看几根。
    static let span = 5
    /// 高、低各最多标几个（全局极值占其中各一个）。
    static let limit = 3
    /// 价格差小于 0.5% 且间隔小于 5 根时，视为同一个摆动。
    static let dedupeRatio = 0.005
    static let dedupeGap = 5
    /// 同类标注之间至少隔几根：挑「最极端」时会自然往同一段挤，
    /// 加一条最小间隔，3 个高点才分布在整屏上而不是挤在最后 10 根里。
    /// 这条才是 span=5 下真正控制密度的规则。
    static let selectGap = 8

    /// 主图上的高低点标注，按 index 升序。
    static func marks(_ bars: [KBar]) -> [KMark] {
        guard bars.count >= 2 else { return [] }
        // 全局极值：先出现的那根（`>` / `<` 严格比较，不取最后一个）。
        var hiIndex = 0
        var loIndex = 0
        for (i, b) in bars.enumerated() {
            if b.high > bars[hiIndex].high { hiIndex = i }
            if b.low < bars[loIndex].low { loIndex = i }
        }
        let top = KMark(index: hiIndex, price: bars[hiIndex].high, kind: .high)
        let bottom = KMark(index: loIndex, price: bars[loIndex].low, kind: .low)

        var rawHighs: [KMark] = [top]
        var rawLows: [KMark] = [bottom]

        // 分形：`index < span || index > count - span - 1` 的根没有完整邻域，
        // 一律不判定——用 clamp 出来的假邻域会把边界上的普通 K 线判成转折点。
        // 摆动幅度需要高低两侧一起做参照（见 swingMagnitudes 的注释），
        // 所以先收集完候选、再统一算幅度。
        if bars.count >= span * 2 + 1 {
            for i in span..<(bars.count - span) {
                var isHigh = true
                var isLow = true
                for j in (i - span)...(i + span) where j != i {
                    if bars[j].high >= bars[i].high { isHigh = false }
                    if bars[j].low <= bars[i].low { isLow = false }
                }
                if isHigh { rawHighs.append(KMark(index: i, price: bars[i].high, kind: .high)) }
                if isLow { rawLows.append(KMark(index: i, price: bars[i].low, kind: .low)) }
            }
        }

        let mags = swingMagnitudes(rawHighs, rawLows)

        // 全局极值在列表头部、分形点在其后（天然升序），两者顺序不保证升序，
        // 所以 dedupe 里先按 index 排一次再比相邻——否则「和 out.last 比」
        // 可能比到一个 index 更大的点，gap 变成负数。
        let highs = select(dedupe(rawHighs, keepHigher: true),
                           magnitudes: mags.high, keepHigher: true)
        let lows = select(dedupe(rawLows, keepHigher: false),
                          magnitudes: mags.low, keepHigher: false)
        return (highs + lows).sorted { $0.index < $1.index }
    }

    /// 高、低候选**分开**算，再按 index 对齐合并成一条带 kind 的时间线，
    /// 返回每个候选到同侧最近反向候选的价差百分比（取较大一侧）。
    ///
    /// 返回 `(high: [KMark: Double], low: [KMark: Double])`，键是候选本身——
    /// 同一个 index 的高、低候选是两个不同的点，不能共用一把幅度表。
    static func swingMagnitudes(_ rawHighs: [KMark], _ rawLows: [KMark])
        -> (high: [KMark: Double], low: [KMark: Double]) {
        struct Slot {
            var index: Int
            var price: Double
            var kind: KMarkKind
        }
        let merged = rawHighs.map { Slot(index: $0.index, price: $0.price, kind: $0.kind) }
            + rawLows.map { Slot(index: $0.index, price: $0.price, kind: $0.kind) }
        let timeline = merged.sorted { $0.index < $1.index }
        var outHigh: [KMark: Double] = [:]
        var outLow: [KMark: Double] = [:]
        for (k, slot) in timeline.enumerated() {
            // 向两侧找第一个反向候选，取价差百分比较大的一侧；
            // 首尾没有一侧时只算另一侧，两侧都没有记 0。
            var best = 0.0
            for j in (k - 1)...(k + 1) where j >= 0 && j < timeline.count {
                guard timeline[j].kind != slot.kind else { continue }
                let a = abs(slot.price)
                let b = abs(timeline[j].price)
                let base = min(a, b)
                if base > 0 {
                    best = max(best, abs(slot.price - timeline[j].price) / base * 100)
                }
            }
            if slot.kind == .high {
                outHigh[KMark(index: slot.index, price: slot.price, kind: .high)] = best
            } else {
                outLow[KMark(index: slot.index, price: slot.price, kind: .low)] = best
            }
        }
        return (outHigh, outLow)
    }

    /// 副图最低点：只在该副图存在时算，取所有线里 `isFinite` 的最小值。
    ///
    /// 全 NaN 时返回 nil——**绝不画 0**：均线未成形、副图刚开的那一段就是
    /// 全 NaN，画一条 0 的水平线会被读成「指标跌到 0」。
    ///
    /// 顺带带回那条线的调色板色号：虚线与折线同色，读者才分得清这是
    /// MACD 的低点还是 RSI 的低点。两件事一起遍历，也免得两处各算一遍
    /// 而给出不一致的结果。
    static func panelLow(_ ind: Indicator?) -> (index: Int, value: Double, color: Int)? {
        guard let ind = ind else { return nil }
        var best: Double?
        var bestIndex = -1
        var bestColor = 0
        for line in ind.lines {
            for (i, v) in line.values.enumerated() where v.isFinite {
                if best == nil || v < (best ?? 0) {
                    best = v
                    bestIndex = i
                    bestColor = line.color
                }
            }
        }
        guard let value = best, bestIndex >= 0, value.isFinite else { return nil }
        return (bestIndex, value, bestColor)
    }

    /// 相邻两个摆动点：价格差 < 0.5% 且间隔 < 5 根 → 只留更极端的那个。
    ///
    /// **必须先按 index 升序排**：调用方把全局极值放在列表头部、分形点接在后面，
    /// 两段各自有序但拼起来不一定有序（全局最高可能在倒数第三根）。不排就
    /// 「和 out.last 比」，gap 可能是负数，`gap < dedupeGap` 恒成立，相邻判断
    /// 直接失真。排序是 O(k log k)，k 最多几十个，可忽略。
    ///
    /// 不设 `private`：`_out/swing_check_gen.py` 要把候选表直接喂进来验证这条
    /// 规则本身（span=5 时它在真实数据上结构上不可能触发，只能这样测）。
    static func dedupe(_ raw: [KMark], keepHigher: Bool) -> [KMark] {
        let sorted = raw.sorted { $0.index < $1.index }
        var out: [KMark] = []
        for item in sorted {
            guard let last = out.last else {
                out.append(item)
                continue
            }
            let gap = item.index - last.index
            let base = max(abs(last.price), abs(item.price))
            let diff = base > 0 ? abs(item.price - last.price) / base : 0
            if gap < dedupeGap && diff < dedupeRatio {
                let better = keepHigher ? item.price > last.price : item.price < last.price
                if better { out[out.count - 1] = item }
            } else {
                out.append(item)
            }
        }
        return out
    }

    /// 从候选里挑最多 `limit` 个：**摆动幅度**大的优先，幅度相同再按价格
    /// 更极端（高点取更高、低点取更低），同类之间至少隔 `selectGap` 根。
    ///
    /// 1.17.0 之前排序键是价格绝对值：一屏里全局最低 + 两个更低的点就把
    /// `limit` 个名额占满，中间那些「踩一下又涨出来」的回撤低点（幅度大、
    /// 绝对价格不极端）全被砍掉——老板原话「向下踩到一个低点，然后又往
    /// 上涨出来，这个低点也没显示出来」。改成幅度才是「哪个转折值得看」
    /// 的正确度量，也是主流行情软件的做法。
    ///
    /// 幅度表由调用方用 `swingMagnitudes` 算好传入：它需要高低两侧一起做
    /// 参照，分开挑之前必须统一算一遍。`KMark` 是 `Hashable`（1.17.0 加的），
    /// 直接当字典键。`dedupe` 的输出项一定来自它的输入，所以查不到只可能是
    /// 编程错误；`?? 0` 让那种情况排到最后，不会把真候选挤掉。
    private static func select(_ raw: [KMark], magnitudes: [KMark: Double],
                               keepHigher: Bool) -> [KMark] {
        let ranked = raw.sorted { a, b in
            let ma = magnitudes[a] ?? 0
            let mb = magnitudes[b] ?? 0
            if ma == mb {
                if a.price == b.price { return a.index < b.index }
                return keepHigher ? a.price > b.price : a.price < b.price
            }
            return ma > mb
        }
        var out: [KMark] = []
        for item in ranked {
            if out.count >= limit { break }
            var tooClose = false
            for picked in out where abs(picked.index - item.index) < selectGap {
                tooClose = true
            }
            if !tooClose { out.append(item) }
        }
        return out
    }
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

    /// 1.22.0 持仓详情：成本线 + 该标的的每笔成交点。
    ///
    /// 持仓没有计划里的止损/买点/目标价，成本线是这张图上最重要的参考——
    /// 现价离成本多远，一眼可见。`avgCost <= 0` 不画线（0 不是「未知」，
    /// 画出来就是假的，与 `forPlan` 同一条规矩）。
    ///
    /// 成交点照 `forPlan` 的写法：`price > 0` 且 `tradedAt` 至少有日期
    /// （≥10 位）才画，钉到当天最后一根 K 上。传入的 `fills` 必须是
    /// **已经按 symbol+market 过滤过**的该标的成交（调用方负责，
    /// HoldingDetailView 里过滤——旧服务端会忽略 `?symbol=`）。
    static func forHolding(_ holding: Holding, fills: [AccountFill]) -> KOverlays {
        var levels: [KLevel] = []
        if holding.avgCost > 0 {
            levels.append(KLevel(price: holding.avgCost,
                                 label: "成本 " + TJFormat.price(holding.avgCost),
                                 kind: .cost))
        }
        var points: [KPoint] = []
        for fill in fills where fill.price > 0 && fill.tradedAt.count >= 10 {
            points.append(KPoint(date: String(fill.tradedAt.prefix(10)),
                                 price: fill.price, kind: .trade))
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

    /// **双击**画布的回调（1.18.0 是轻点，1.19.0 改成双击）。
    ///
    /// 默认 nil：缩略图、全屏、以及所有没传这个参数的调用点行为完全不变。
    ///
    /// **为什么回调要挂在内部那个 TapGesture 里，而不是外层再加一个
    /// `onTapGesture`**：内部挂在 `ScrollView` 上的那个双击手势先认领，
    /// 外层再挂一个就永远收不到回调——这正是 1.15.0「轻点图进不了全屏」的
    /// 真正原因。所以这里只是把已经成立的那一个手势**顺带通知出去**，
    /// 全程只有一个识别器。
    ///
    /// 1.19.0 老板：「单击就进入容易误碰，因为我在上下滑动时容易误碰」——
    /// 单击什么都不做（只有 ScrollView 滚动），双击才有语义，而且是两段：
    /// 有光标先清光标，没光标才进全屏（见手势那段注释）。
    var onTapCanvas: (() -> Void)? = nil

    /// 外部要求把视图「定位」到某个日期（观察日志行被点的时候）。
    ///
    /// 1.19.0：老板「我那个观察日志应该可以跟那个 K 线联动一下」。
    /// 用 `date` 而不是下标：调用方手里只有日志日期，算下标要再复制一遍
    /// 「日期怎么对齐到 bar」的规则，两端一定会漂移。
    /// 消费一次就清空（`onConsumeScroll`），否则同一日期不会再触发。
    ///
    /// **为什么是「设光标」而不是「滚动画布」**：画布是一整块 `Canvas`，
    /// SwiftUI 没有「滚到画布内某像素」的 API；要给每根蜡烛挂 `.id()`
    /// 就得把画布拆成几百个子视图，风险远大于收益。光标机制从 1.12.0
    /// 一路修到现在已经验证可用，设它就等于「图上出现十字线 + 读数条
    /// 显示那天的价格和指标」，这正是「联动」要的效果。
    var scrollToDate: String? = nil
    var onConsumeScroll: (() -> Void)? = nil

    init(bars: [KBar], period: KPeriod, overlays: KOverlays = KOverlays(),
         layout: ChartLayout = ChartLayout(), compact: Bool = false, showVolume: Bool = true,
         slotWidth: Binding<CGFloat> = .constant(KLineChart.defaultSlot),
         cursor: Binding<Int?> = .constant(nil),
         onTapCanvas: (() -> Void)? = nil,
         scrollToDate: String? = nil,
         onConsumeScroll: (() -> Void)? = nil) {
        self.bars = bars
        self.period = period
        self.overlays = overlays
        self.layout = compact ? ChartLayout() : layout
        self.compact = compact
        self.showVolume = showVolume
        _slotWidth = slotWidth
        _cursor = cursor
        self.onTapCanvas = onTapCanvas
        self.scrollToDate = scrollToDate
        self.onConsumeScroll = onConsumeScroll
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

    /// 画布的几何事实：全局原点、画布宽、每根间距。
    ///
    /// 为什么是「一个结构体、一次赋值」而不是几个各自带死区的 @State：
    /// 1.14.0 的 `canvasMinX` 只在变化超过 0.5pt 时才更新（`if abs(...) > 0.5`），
    /// 长按成立前若图被推了一点点，光标就整体偏半根。现在**每个布局周期
    /// 无条件覆盖**，不再有「拿旧值算新手指」的窗口。
    ///
    /// `step` 是绘制与命中**共用的那一个数**（都由 `plotW / count` 得来），
    /// 任何一处另算一遍间距都会让光标和蜡烛错开——这正是 1.14.0 的病根。
    private struct CanvasMetrics: Equatable {
        /// 画布在全局坐标系里的位置与尺寸（随滚动变化）。
        var frame: CGRect = .zero
        /// 每根蜡烛的横向间距，等于 `plotW / count`，与 `draw` 里同一个公式。
        var step: CGFloat = 0
    }

    @State private var canvasMetrics = CanvasMetrics()

    /// 每次长按成立自增，用来强制重新量一次画布。
    ///
    /// `GeometryReader` 只在几何真的变化时才重新上报；滚动刚停下、长按刚成立
    /// 的那一帧，手里可能是上一次布局的值。换一个 `.id` 会让它重建并重新
    /// 上报，等价于任务书要的「长按成立的那一刻主动重取一次画布原点」，
    /// 而且量的是**画布**（Canvas 自己的 frame），不是视口。
    @State private var measureNonce = 0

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

    /// 光标手势最后一次活动的时刻（`Date.timeIntervalSinceReferenceDate`）。
    ///
    /// 用来区分「长按拖光标后抬指」和「真轻点」。`UITapGestureRecognizer`
    /// 理论上不会把长按识别成 tap，但 SwiftUI 组合手势的边界不可靠——
    /// 一旦误判，长按松手会**同时**清掉光标（破坏 1.15.0「松手保留光标」）
    /// 并跳进全屏（1.18.0 新增的点图进全屏）。
    ///
    /// **在拖动过程中（onChanged）就写**，不只写在 onEnded：两个手势的
    /// `onEnded` 谁先触发没有保证，只靠 onEnded 会让守卫随机失效。
    /// 拖动期间每帧都刷新，抬指那一刻离它只有几毫秒，两种顺序都挡得住。
    ///
    /// 为什么允许这一个 @State：`cursorActive` 就是同类先例。约定里禁止的
    /// 是「把 bars 派生出来的东西存进 @State」（滚动/缩放会重建视图把它冲掉），
    /// 手势时序不属于那一类。
    @State private var cursorEndedAt: TimeInterval = 0

    var body: some View {
        GeometryReader { geo in
            let count = max(bars.count, 1)
            // 画布宽 = 视口宽 与 根数×间距 的较大者。这里只用 `slot` 定**画布有多宽**，
            // 每根的**实际间距**一律由 `plotW / count` 反算（`canvasMetrics` 与
            // `draw` 用同一个公式）——两处各自除一遍，正是 1.14.0 累积偏差的根源。
            let width = compact ? geo.size.width : max(geo.size.width, CGFloat(count) * slot)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        Canvas { ctx, size in
                            draw(ctx, size: size, viewportWidth: geo.size.width)
                        }
                        .frame(width: width, height: geo.size.height)
                        // 1.20.0 缩放锚点的视觉补偿：捏合时布局（ScrollView 的滚动
                        // 基准）不动，画布整体平移 zoomOffset，让中点下的那根蜡烛
                        // 停在两指中间。手势结束后保留——复位会让图跳回去；
                        // 「回到最新」等重新对齐的路径（scrollToTail）会把它归零。
                        .offset(x: zoomOffset)
                        Color.clear
                            .frame(width: 1, height: 1)
                            .id("tail")
                    }
                    .background(
                        // 量的是**内容行**的 frame：画布是它的第一个子视图，布局
                        // 原点与画布相同，宽度多出尾部那 1pt（canvasMetricsValue
                        // 里减回）。1.20.0：从 Canvas 的 background 挪到这里——
                        // 画布挂了 .offset 之后，挂在它下面的 GeometryReader 读到
                        // 的全局 frame 可能被视觉平移污染（offset 是渲染期变换）；
                        // 量在 offset 子树**外面**，两种实现下读数都只会是布局值。
                        // 不是外层 geo（那是视口，不含滚动偏移）。
                        // 1.15.0：不再用 0.5pt 死区——每个布局周期无条件覆盖，
                        // 免得「图被推了 0.4pt 而原点还是旧值」累积成半根偏差。
                        GeometryReader { inner in
                            Color.clear.preference(
                                key: CanvasMetricsKey.self,
                                value: canvasMetricsValue(inner: inner, viewport: geo.size)
                            )
                        }
                        // 长按成立时 measureNonce 变一次，这里的 id 跟着变，
                        // GeometryReader 重建 → 立刻再上报一次真实 frame。
                        .id(measureNonce)
                    )
                }
                // 光标激活期间关掉滚动：单指按住后拖 = 只移光标，图完全不动。
                // 时序上是安全的——长按成立的瞬间手指还没移动，ScrollView
                // 尚未开始滚；松手立刻恢复，下一次轻扫照常滚动。
                //
                // 缩略图不参与：compact 下 cursorActive 永远为 false，
                // 写成一个 Bool 表达式而不是分支，免得类型推断多一处岔路。
                .scrollDisabled(!compact && cursorActive)
                .onPreferenceChange(CanvasMetricsKey.self) { value in
                    // 无条件覆盖：旧值在这里没有价值，只会制造偏差。
                    if value != canvasMetrics {
                        canvasMetrics = value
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
                // 1.19.0：观察日志 → K 线联动。见 `focus(on:viewportWidth:)`。
                // 挂在 ScrollView 上、和上面两条并列：它只读 `geo.size.width`
                // 和 `bars`，不碰 proxy——「不精确滚动」是任务书定的方案，
                // 精确滚动要把画布拆成逐根子视图，风险不成比例。
                .onChange(of: scrollToDate) { value in
                    guard let value = value else { return }
                    focus(on: value, viewportWidth: geo.size.width)
                }
                // 1.16.0：轻点图只做一件事——收起光标。
                // 1.19.0：**单击什么都不做**，改成双击，且双击有两段语义
                // （见下面手势里的注释）。
                //
                // 用 simultaneousGesture 而不是 `.gesture`：`.gesture` 会抢占
                // ScrollView 的单指手势，图就滚不动了；simultaneous 让两者并存——
                // 双击时 ScrollView 判定为「没有位移的触摸」，TapGesture 也同时成立。
                //
                // 位置：直接挂在 ScrollView 上（不是 body 最外层）。
                // 1.15.0 这条手势挂在 GeometryReader 内容链的最末尾，和捏合、
                // 长按并列，同一次轻点被它整个吃掉，外层（KLinePanel）的
                // onTapGesture 收不到回调——「轻点图进全屏」因此失效。
                // 1.16.0 起进全屏改走右下角按钮，图外面不再有任何点击语义，
                // 这里也就只留下「清光标」一件事；挂在 ScrollView 上还顺带
                // 让右侧价格轴那一条不参与清光标（轴不是图）。
                //
                // 缩略图不挂：compact 下 cursor 是 .constant(nil)，`cursor != nil`
                // 恒为 false，写入是空操作；`onTapCanvas` 也不传（缩略图整块
                // `.allowsHitTesting(false)`，而且它不该有「进全屏」这种语义）。
                //
                // 1.18.0：一次轻点做两件事——先清光标（保持 1.16.0 的行为），
                // 再回调 `onTapCanvas`（详情页卡片态用它进全屏）。
                //
                // 1.19.0：老板「单击就进入容易误碰，因为我在上下滑动时容易
                // 误碰」。改成 `TapGesture(count: 2)`，并且**两段语义**：
                //   - 双击时 `cursor != nil` → 只清光标，不进全屏；
                //   - 双击时没有光标 → 进全屏。
                // 这样「松手保留光标」之后仍然有一个明确的清除出口，
                // 不必再加一个 × 按钮（任务书选的就是这个方案）。
                // 单击现在什么都不做（只有 ScrollView 滚动），
                // 上下滑动时再也不会误触发全屏。
                // 这里**没有**新增任何手势，只是把已有的这一个改成了双击——
                // 外层（KLinePanel / KLineCard）仍然不挂任何 onTapGesture。
                .simultaneousGesture(
                    TapGesture(count: 2).onEnded {
                        // 长按拖光标刚结束（300ms 内）→ 这是抬指，不是双击：
                        // 既不清光标（1.15.0 定的「松手保留」），也不进全屏。
                        let sinceCursor = Date().timeIntervalSinceReferenceDate - cursorEndedAt
                        if sinceCursor < 0.3 {
                            return
                        }
                        if cursor != nil {
                            // 第一段：有光标 → 只清光标，留在本页。
                            cursor = nil
                            return
                        }
                        // 第二段：没有光标 → 进全屏（仅卡片态传了回调）。
                        onTapCanvas?()
                    }
                )
            }
            .overlay(
                axisOverlay(size: geo.size),
                alignment: .trailing
            )
            // 双指捏合缩放。放在 ScrollView 外层：ScrollView 自己吃单指拖动
            // （平移），捏合是双指，两者不冲突。缩略图不需要缩放。
            .modifier(ZoomGestureModifier(enabled: !compact, gesture: zoomGesture(viewportWidth: geo.size.width)))
            // 长按后拖动出光标。simultaneousGesture 让 ScrollView 继续拿得到
            // 单指平移：两个手势并行，但只有长按先成立才会进入
            // `.second(true, …)` 分支，单纯左右滑永远到不了那里。
            //
            // 缩略图不挂：compact 下 cursor 恒为 nil（外部传 .constant），
            // 手势即使触发也写不进去，所以不必在类型层面再分支一次——
            // 多一个 `including:` 三元表达式，只会多一处推断风险。
            .simultaneousGesture(cursorGesture)
            // 1.16.0：原来挂在这里的 TapGesture（1.15.0 加的「清光标」）已删。
            // 它和捏合、长按并列挂在 GeometryReader 内容链的末尾，同一次轻点
            // 被它整个吃掉，外层收不到回调——「轻点图进全屏」失效的根因就在这。
            // 清光标现在只由 ScrollView 上那一个 simultaneousGesture 负责。
        }
        // 兜底：手势被系统打断（来电、切后台、全屏 cover 被关）时
        // SwiftUI 不保证回调 onEnded。若不在离场时复位，ScrollView 会
        // 带着 scrollDisabled(true) 回来——下次进全屏图就滚不动了。
        //
        // 1.15.0：光标本身也要清。cursor 由 KLineCard 持有、跨全屏 cover
        // 复用同一份状态，不清就会「下次进来带着上次那根」。
        .onDisappear {
            cursorActive = false
            cursor = nil
        }
        .accessibilityLabel("\(period.label) K 线图，\(bars.count) 根")
    }

    /// 量一次画布几何，打包成 `CanvasMetrics`。
    ///
    /// `viewport` 是外层 geo 的 size（视口，含右侧轴），`frame` 是画布在全局坐标里的框。
    /// 轴宽只由视口宽决定（`geometry()` 用的是画布宽，这里必须换成视口宽，
    /// 因为轴贴在视口右缘、不随画布滚动）——见 `axisWidth(viewportWidth:)`。
    ///
    /// 轴宽只参与算 `step`，**不进 `CanvasMetrics`**：轴在右边，
    /// 它只让绘图区变窄，不把绘图区整体右移，所以命中换算里没有它。
    private func canvasMetricsValue(inner: GeometryProxy,
                                    viewport: CGSize) -> CanvasMetrics {
        let frame = inner.frame(in: .global)
        // 内容行宽 = 画布宽 + 尾部 1pt 占位（"tail"）。画布永远是第一个子视图、
        // 原点相同，宽度减回这 1pt，step 才和 draw() 严格一致——差 1pt 会让
        // 光标在画布右端偏出将近一根（1.14.0 的病根同款）。
        let canvasWidth = max(frame.width - 1, 1)
        let axis = compact ? 0 : axisWidth(viewportWidth: viewport.width)
        // 与 draw() 完全同一个公式：plotW = 画布宽 - 轴宽，step = plotW / 根数。
        let plotW = max(canvasWidth - axis, 1)
        let step = plotW / CGFloat(max(bars.count, 1))
        return CanvasMetrics(frame: frame, step: step)
    }

    /// 画布几何的 preference key。
    ///
    /// 用 `!=` 而不是「差 0.5 才更新」：`reduce` 只取最后一个值（画布只有一个，
    /// 不存在多个子视图竞争），所以直接赋值即可，不必比较。
    private struct CanvasMetricsKey: PreferenceKey {
        static var defaultValue = CanvasMetrics()
        static func reduce(value: inout CanvasMetrics, nextValue: () -> CanvasMetrics) {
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
                    // 1.18.0：每次活动都刷新抬指守卫的时间戳（见 cursorEndedAt）。
                    cursorEndedAt = Date().timeIntervalSinceReferenceDate
                    if !compact && !cursorActive {
                        cursorActive = true
                        // 主动重测画布：preference 只会在「几何变了」时来，
                        // 长按这一帧手里可能是滚动刚开始时的旧原点。
                        // 换 id 让测量用的 GeometryReader 重建并立刻再上报一次。
                        measureNonce &+= 1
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
                // 1.15.0：松手**不**清 cursor——光标和读数条留着，用户能继续看。
                // 只把滚动还回去；清除交给双击 / onDisappear / 换周期。
                // （1.19.0：单击不再清光标，清除出口是「双击」的第一段。）
                if cursorActive {
                    cursorActive = false
                }
                // 1.18.0：记下抬指时刻，让紧跟其后的 TapGesture 识别出
                // 「这是长按的收尾，不是轻点」。见 `cursorEndedAt`。
                cursorEndedAt = Date().timeIntervalSinceReferenceDate
            }
    }

    /// 全局横坐标 → bar 下标。
    ///
    /// 坐标链条（每一环都必须对得上，错一环就「不跟手」）：
    ///   x（手指，全局） − frame.minX（画布，全局）= 画布内 x
    ///   ÷ step（= plotW / count，与 draw 同一个数）= 第几根
    ///
    /// **不要减轴宽**：右侧价格轴是贴在视口右缘的一层 overlay（`axisOverlay`
    /// + `alignment: .trailing`），它只是把绘图区宽度**让**出来
    /// （`plotW = 画布宽 − 轴宽`），绘图区本身仍从画布 x=0 起画——
    /// `draw` 里 `x(index) = step * (index + 0.5)`、十字横线从 `x: 0` 到
    /// `x: g.plotW`，都证实了这一点。第一版草稿在这里减了 `axisW`，
    /// 数值复算立刻暴露「光标整体左偏一整屏的 44pt」——轴在右边，不是左边。
    ///
    /// 1.14.0 的两处偏差都在这里：减的是 `canvasMinX`（有 0.5pt 死区的旧值）、
    /// 除以的是 `slot` 而不是实际 `step`。后者才是主因：画布宽取
    /// `max(视口宽, count*slot)`，一旦视口比 `count*slot` 宽，画布被**拉伸**，
    /// 每根实际间距是 `plotW/count` 而不是 `slot`，旧算法仍按 `slot` 除，
    /// 下标就一路偏大，手指在右半边时光标早已顶到最后一根。
    private func barIndex(atGlobalX x: CGFloat) -> Int? {
        let m = canvasMetrics
        guard !bars.isEmpty, m.step > 0.5 else { return nil }
        // 1.20.0：指尖命中的是**平移后**的画面，布局 x 要减掉缩放留下的
        // 视觉补偿 zoomOffset，光标才不会在捏合之后整体错位。
        let canvasX = x - m.frame.minX - zoomOffset
        guard canvasX >= 0, canvasX <= m.frame.width else { return nil }
        let raw = Int((canvasX / m.step).rounded(.down))
        return min(max(raw, 0), bars.count - 1)
    }

    /// 捏合缩放：手势开始时记下当前宽度，过程中按倍率算并写回 binding，
    /// 结束时把基准更新成当前宽度（否则下一轮 pinch 会从上次的倍率继续放大）。
    @State private var pinchBase: CGFloat = 0

    // 1.20.0 缩放锚点——老板：「双指缩放，最后应该是以两指中间为焦点吧？」
    // 旧实现只改宽度、滚动位置不动，视觉上以左边缘为锚：按住某根蜡烛捏合，
    // 那根会往左跑。现在捏合开始时记下两指中点下的那根蜡烛（下标 + 根内
    // 比例），整个捏合期间让它停在中点下面。
    /// 中点的全局 x：锚点蜡烛在视觉上必须钉住的位置。
    @State private var anchorX: CGFloat = 0
    /// 中点下的蜡烛下标。
    @State private var anchorIndex: Int = 0
    /// 中点在该根蜡烛内的比例（0~1）。
    @State private var anchorFrac: CGFloat = 0
    /// 捏合期间的视觉补偿（挂在 Canvas 的 .offset 上）。
    ///
    /// 为什么手势结束**不清零**：清零需要把同样的偏移写进 ScrollView 的
    /// 滚动位置，而 iOS 16 没有 `scrollPosition(id:)`（17+）、逐根挂 id 又
    /// 要把画布拆成几百个子视图——都超出本项的风险预算。保留 offset 的
    /// 代价只有两个补偿点：`barIndex` 命中换算减掉它，`scrollToTail`
    /// 重新对齐时清零它。视觉与命中始终一致，图不会跳。
    @State private var zoomOffset: CGFloat = 0

    /// 由 slot 预推绘制步长：与 `canvasMetricsValue` / `draw` 完全同一个公式
    /// （画布宽 = max(视口宽, 根数 × slot)，绘图区 = 画布宽 − 轴宽）。
    /// 捏合每一帧都要用「落地之后」的 step 算锚点补偿，等 preference 回来
    /// 再算就晚了一帧。
    private func step(forSlot slotValue: CGFloat, viewportWidth: CGFloat) -> CGFloat {
        let count = CGFloat(max(bars.count, 1))
        let canvasWidth = compact ? viewportWidth : max(viewportWidth, count * slotValue)
        let axis = compact ? 0 : axisWidth(viewportWidth: viewportWidth)
        return max(canvasWidth - axis, 1) / count
    }

    private func zoomGesture(viewportWidth: CGFloat) -> some Gesture {
        return SimultaneousGesture(
            MagnificationGesture(),
            // MagnificationGesture 不给坐标；同时挂一个零距离拖动，捏合时它
            // 也收到手指位置，.location.x 就是两指中点。拿不到（极端时序）
            // 退化为画布可视中心，见 onChanged 里的 `??` 分支。
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
        )
        .onChanged { value in
            // 单指滚动只更新 second：first 为 nil 时不动缩放。
            guard let magnification = value.first else { return }
            let m = canvasMetrics
            if pinchBase == 0 {
                // 手势第一帧：记基准宽度与锚点。
                pinchBase = slotWidth
                guard !bars.isEmpty else { pinchBase = 0; return }
                let midX: CGFloat = value.second?.location.x
                    ?? (m.frame.minX + zoomOffset + m.frame.width / 2)
                anchorX = midX
                // 中点 → 「第几根 + 根内比例」。与 barIndex 同一套换算：
                // 布局 x = 全局 x − 画布原点 − 视觉补偿，÷ step（同一个数）。
                let layoutX: CGFloat = midX - m.frame.minX - zoomOffset
                var pos: CGFloat = 0
                if m.step > 0 {
                    pos = min(max(layoutX / m.step, 0), CGFloat(bars.count))
                } else {
                    // 画布还没量出来（极端时序）：退化为正中间那根。
                    pos = CGFloat(bars.count) / 2
                }
                anchorIndex = min(Int(pos), bars.count - 1)
                anchorFrac = pos - CGFloat(anchorIndex)
            }
            let newSlot = clampSlot(pinchBase * magnification)
            slotWidth = newSlot
            // 补偿 = 锚点目标位置 − 它在新 step 下会被摆到的位置。
            // frame.minX 用当下读数：捏合途中若滚动被夹（内容变窄触发 clamp），
            // preference 会带新原点回来，下一帧自动修正。
            let newStep: CGFloat = step(forSlot: newSlot, viewportWidth: viewportWidth)
            let anchorLayout: CGFloat = (CGFloat(anchorIndex) + anchorFrac) * newStep
            zoomOffset = anchorX - m.frame.minX - anchorLayout
        }
        .onEnded { _ in
            if pinchBase != 0 {
                slotWidth = clampSlot(slotWidth)
                // 收尾前用最新几何再校一次补偿：最后一帧 onChanged 之后布局
                // 可能又动过（比如内容变窄触发滚动夹取），这里补上最后一拍。
                let newStep: CGFloat = step(forSlot: slotWidth, viewportWidth: viewportWidth)
                let anchorLayout: CGFloat = (CGFloat(anchorIndex) + anchorFrac) * newStep
                zoomOffset = anchorX - canvasMetrics.frame.minX - anchorLayout
            }
            pinchBase = 0
            anchorX = 0
            anchorIndex = 0
            anchorFrac = 0
            // zoomOffset 故意不清零，见它的注释。
            Haptics.tap()
        }
    }

    private func clampSlot(_ w: CGFloat) -> CGFloat {
        return min(max(w, KLineChart.minSlot), KLineChart.maxSlot)
    }

    /// 打开就停在最新一根，左边是历史。
    private func scrollToTail(_ proxy: ScrollViewProxy) {
        guard !compact, !bars.isEmpty else { return }
        // 1.20.0：重新对齐尾部时把缩放的视觉补偿一并归零——尾部对齐的是
        // 布局位置，补偿不清零的话，最后一根蜡烛会停在离右缘 zoomOffset 的地方。
        zoomOffset = 0
        proxy.scrollTo("tail", anchor: .trailing)
    }

    /// 把光标定位到某个日期（1.19.0 观察日志 → K 线联动）。
    ///
    /// 找的是**最后一个 `date.prefix(10) <= 目标日` 的下标**：日志日期可能
    /// 落在周末/停牌日，那天根本没有蜡烛，退到「不晚于它的最后一根」才是
    /// 用户心里的「那一天」。日期是服务端排好序的字符串，`yyyy-MM-dd` 前缀
    /// 直接可比，不需要 Date 解析（时区会把盘中时间挪到前一天）。
    ///
    /// 找到后：
    ///   1. 设 `cursor`（图上出现十字线，读数条显示那天的开高低收与指标）；
    ///   2. 把 `slotWidth` 抬到「一屏刚好放得下 `bars.count - index` 根」的
    ///      宽度，目标点因此**大概率**落在可视窗口里——不精确滚动，但足够。
    ///      只在比当前值大时才抬：不把用户已经捏好的图反向压窄。
    ///
    /// 找不到（目标日早于序列第一根）就什么都不做，但仍然消费掉这次请求：
    /// 否则同一个日期再点一次不会触发 `onChange`。
    ///
    /// 显式标注每一个中间量的类型：`min`/`max` 里混 Int 与 CGFloat 是
    /// CI 上最常见的报错形态（见任务书第 12 项）。
    private func focus(on date: String, viewportWidth: CGFloat) {
        let target: String = String(date.prefix(10))
        var found: Int? = nil
        for (i, bar) in bars.enumerated() {
            let day: String = String(bar.date.prefix(10))
            if day <= target {
                found = i
            } else {
                break
            }
        }
        if let index = found {
            cursor = index
            let remaining: Int = max(bars.count - index, 1)
            let needed: CGFloat = viewportWidth / CGFloat(remaining)
            if needed > slotWidth {
                slotWidth = min(max(needed, KLineChart.minSlot), KLineChart.maxSlot)
            }
            Haptics.select()
        }
        onConsumeScroll?()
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

    /// 右轴宽度。**只由视口宽决定**：轴贴在视口右缘、不随画布滚动，
    /// 若按画布宽算（1.14.0 的做法），捏合放大画布后轴会跟着变宽变窄，
    /// 同一个价格刻度在两次缩放之间宽度都不一样。
    ///
    /// 1.17.0：从 44/72 收窄到 32/56。A 股价格 4–5 个字符（"5.95" / "4.078"），
    /// 9pt 等宽约 22–28pt 就够，44 有一半是空白——老板说的「竖着的长方形
    /// 太宽了」。竖屏 390 → 32，横屏 800 → 44。
    ///
    /// `axisW - 4` 在 32pt 下是 28pt，装得下 `5.95` / `4.078`；`1234.56`
    /// （7 字符）会略挤，由轴文字的 `minimumScaleFactor(0.8)` 兜住，
    /// **不换行**——价格换行比缩字更糟。
    private func axisWidth(viewportWidth: CGFloat) -> CGFloat {
        return min(max(32, viewportWidth * 0.055), 56)
    }

    /// `viewportWidth` 是**视口**宽度（外层 geo），不是画布宽度：
    /// 轴宽只跟视口走，绘图区宽 = 画布宽 − 轴宽。
    private func geometry(_ size: CGSize, viewportWidth: CGFloat) -> Geom? {
        guard !bars.isEmpty, size.width > 1 else { return nil }
        let axis = compact ? 0 : axisWidth(viewportWidth: viewportWidth)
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
    /// `viewportWidth` 只用于算轴宽（轴跟视口走，不跟画布走）；
    /// `size` 是画布自己的尺寸。
    private func draw(_ ctx: GraphicsContext, size: CGSize, viewportWidth: CGFloat) {
        guard let range = priceRange(), let g = geometry(size, viewportWidth: viewportWidth) else { return }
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

        // 自动高低点：**先于**叠加线画，线型与颜色都更淡。
        // 止损 / 买点 / 目标 / 成交点优先级更高，压在它上面才不会被看混。
        // 缩略图不画：3pt 的蜡烛上标任何东西都是噪点。
        if !compact {
            drawMarks(ctx, g: g, x: x, y: y)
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
            drawPanel(ctx, ind: sub, geom: g, x: x)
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

    /// 自动高低点标注：一个三角标记 + 一个价格文字。
    ///
    /// 1.18.0：老板「不要那个虚线横线了」——原来每个点还画一条贯穿到
    /// `plotW` 的水平虚线，删掉。横贯全屏的线一多，图上全是虚线，
    /// 反而看不出哪个是哪个；三角 + 价格已经能定位，横线是多余的。
    /// 三角与价格的几何**一个字没动**（结果必须与 1.17.0 一致）。
    ///
    /// 三个约束写在代码里而不是靠记性：
    /// 1. **标记不画圆点**——圆点已经被 `overlays.points`（成交 / 观察日志）
    ///    占用了，混在一起就分不清「这是自动算的」还是「这是用户记的」。
    ///    高点画朝下的实心三角（尖贴着 high），低点画朝上的。
    /// 2. **价格只标一处**：贴在**三角旁边**（高点在上、低点在下的外侧 3pt），
    ///    水平夹在图内。放一起才叫「标出是哪个点」。
    /// 3. **颜色有语义**：高点用 `theme.up`（涨红）、低点用 `theme.down`（跌绿）——
    ///    顶/底和涨红跌绿是同一套语言，一眼就能分辨，也不会和灰色说明文字混在
    ///    一起。以前统一用最淡的 `ink3`，纸色底上几乎看不见。
    ///    三角与文字都是不透明度 1.0：叠加线是 0.85 起，层次仍分得出来。
    private func drawMarks(_ ctx: GraphicsContext, g: Geom,
                           x: (Int) -> CGFloat, y: (Double) -> CGFloat) {
        // 纯函数，每次 draw 重算：bars 最多几百根，分形是 O(n)。
        // 绝不放进 @State——滚动 / 缩放都会重建视图，存下来的会过期。
        let marks = SwingMath.marks(bars)
        let tri: CGFloat = 4.0
        for mark in marks {
            let my = y(mark.price)
            guard my >= g.plotTop - 1, my <= g.plotBottom + 1 else { continue }
            let mx = x(mark.index)
            // 高低点各自有语义色，不再共用 ink3。
            let color = mark.kind == .high ? theme.up : theme.down

            // 三角：高点尖朝下贴在 high 上方，低点尖朝上贴在 low 下方。
            // 纵向留 1pt 缝，免得和影线端点黏成一团。
            var shape = Path()
            if mark.kind == .high {
                shape.move(to: CGPoint(x: mx, y: my - 1))
                shape.addLine(to: CGPoint(x: mx - tri, y: my - 1 - tri))
                shape.addLine(to: CGPoint(x: mx + tri, y: my - 1 - tri))
            } else {
                shape.move(to: CGPoint(x: mx, y: my + 1))
                shape.addLine(to: CGPoint(x: mx - tri, y: my + 1 + tri))
                shape.addLine(to: CGPoint(x: mx + tri, y: my + 1 + tri))
            }
            shape.closeSubpath()
            ctx.fill(shape, with: .color(color))

            // 价格文字：贴在三角外侧 3pt（高点在上、低点在下的外侧），
            // 与标记同色、10pt semibold 等宽，衬一层极淡 card 底让字压在
            // 蜡烛上也能读——衬底必须小且半透明，不能做成色块盖住行情。
            let text = TJFormat.price(mark.price)
            let textW = CGFloat(text.count) * 6 + 4
            let textH: CGFloat = 14
            let ty = mark.kind == .high ? my - 1 - tri - 3 - textH / 2
                                        : my + 1 + tri + 3 + textH / 2
            // 水平夹在图内：文字中心离左右边缘至少半个牌宽，否则贴边被裁。
            let tx = min(max(mx, textW / 2 + 1), max(g.plotW - textW / 2 - 1, textW / 2 + 1))
            let rect = CGRect(x: tx - textW / 2, y: ty - textH / 2, width: textW, height: textH)
            ctx.fill(Path(roundedRect: rect, cornerRadius: 2),
                     with: .color(theme.card.opacity(0.88)))
            ctx.draw(Text(text)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundColor(color),
                     at: CGPoint(x: tx, y: ty), anchor: .center)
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
        // 下限 34 **不能动**：光标读数牌比刻度字重要，宁可溢出轴宽。
        // 但 1.17.0 轴宽收到 32 后 `plotW + 2 + 34` 会超出画布右缘 4pt，
        // 牌子的右半截被裁掉——所以 x 再夹一次到画布内（牌宽优先于右内边距）。
        let labelW = max(g.axisW - 4, 34)
        let labelY = min(max(cy - labelH / 2, g.plotTop), size.height - labelH - 1)
        let labelX = min(g.plotW + 2, max(size.width - labelW - 1, g.plotW))
        let labelRect = CGRect(x: labelX, y: labelY, width: labelW, height: labelH)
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
                           x: (Int) -> CGFloat) {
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
        //
        // 1.17.0 自查：原来画在 `width - 1`（画布右缘），而右侧价格轴是
        // 贴视口右缘的 overlay、压在上面——副图刻度会钻到轴文字底下，
        // 两者叠成一团。改画在 `g.plotW - 1`（绘图区右缘），与轴分居。
        if !ind.ratio {
            ctx.draw(axisTextValue(TJFormat.price(hi)), at: CGPoint(x: g.plotW - 1, y: top + 9), anchor: .trailing)
        }
        if ind.hasFixed {
            ctx.draw(axisTextValue(String(format: "%.0f", lo)),
                     at: CGPoint(x: g.plotW - 1, y: bot - 1), anchor: .trailing)
        }

        // 1.16.0：副图自己的最低点。**画在副图的坐标系里**（yOf），
        // 与主图的 priceRange() 完全无关——MACD 的 -0.42 和股价的 5.60
        // 是两套量纲，塞进主图价格轴会直接把主图压扁。
        // 全 NaN 时 SwingMath.panelLow 返回 nil，这里什么都不画（不画 0）。
        if let low = SwingMath.panelLow(ind) {
            let ly = yOf(low.value)
            if ly >= top + 1 && ly <= bot - 1 {
                let color = indColor(low.color)
                var path = Path()
                path.move(to: CGPoint(x: 0, y: ly))
                path.addLine(to: CGPoint(x: g.plotW, y: ly))
                ctx.stroke(path, with: .color(color.opacity(0.5)),
                           style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))

                // 价格文字贴右端：`ratio` 的副图（MACD / RSI）不是价格，
                // 用与标题同一个 %.2f；价格类副图（均线 / 布林）才用 TJFormat.price。
                let text = ind.ratio ? String(format: "%.2f", low.value) : TJFormat.price(low.value)
                ctx.draw(Text(text)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundColor(color.opacity(0.8)),
                         at: CGPoint(x: g.plotW - 4, y: ly - 7), anchor: .trailing)
            }
        }
    }

    /// 右侧价格轴。单独一层、不随横向滚动走，否则往左滑就看不到刻度了。
    ///
    /// 宽度取 `g.axisW`（`axisWidth(viewportWidth:)`）：轴贴在视口右缘，
    /// 跟视口宽走、不跟画布滚动。
    ///
    /// 1.17.0：删掉了铺满整条右缘的 `Rectangle` 底板（`card` 0.92，
    /// 竖 32~72pt、横 800pt）——老板看到的「一直有一个竖着的长方形」
    /// 就是它。轴文字直接压在纸色底上，`ink3` 的对比度本来就够；
    /// 只给文字自己加极淡衬底（`card` 0.75 + 圆角 2 + 水平 1.5pt 内边距），
    /// 压在蜡烛上也不会糊。
    @ViewBuilder
    private func axisOverlay(size: CGSize) -> some View {
        if compact {
            EmptyView()
        } else if let range = priceRange(), let g = geometry(size, viewportWidth: size.width) {
            let plotH = max(g.plotBottom - g.plotTop, 1)
            ZStack(alignment: .topTrailing) {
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
                // 每项先被 ZStack 的 `.topTrailing` 对齐到顶（y=0），
                // 再由 `.offset(y: ly - 6)` 下移到自己的高度——`offset` 是
                // 布局之后的平移，所以这里的 y 确实是「离画布顶多远」。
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
            .frame(width: g.axisW, height: size.height, alignment: .topTrailing)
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
            // 字号 32pt 轴下可用宽度 28pt，`1234.56` 这类 7 字符价格会略挤：
            // 缩到 0.8 倍兜住，不换行（价格换行比缩字更糟）。
            .minimumScaleFactor(0.8)
            .lineLimit(1)
            .padding(.horizontal, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 2)
                    .fill(theme.card.opacity(0.75))
            )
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
        case .cost: return theme.ink2
        }
    }

    private func pointColor(_ kind: KPointKind) -> Color {
        switch kind {
        case .trade: return theme.ink
        case .log: return theme.accent
        }
    }
}
