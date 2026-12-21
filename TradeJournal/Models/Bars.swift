import Foundation

// MARK: - K 线数据
//
// 服务端 `GET /api/v1/bars` 的镜像。App 只读这个接口，绝不自己连行情源，
// 这样网页和 App 画出来的是同一批蜡烛、同一套新鲜度规则（缓存命中、失败回退旧数据）。
//
// 时间戳 `date` 是服务端已经排好序的字符串：日线是 "2026-12-18"，
// 分钟线是 "2026-12-18 14:40"。App 只在画坐标轴时做字符串切分，
// 不用 Date 解析，避免时区把盘中时间挪到前一天。

/// 一根蜡烛。
struct KBar: Decodable, Equatable {
    var date: String
    var open: Double
    var high: Double
    var low: Double
    var close: Double
    var volume: Double

    init(date: String, open: Double, high: Double, low: Double, close: Double, volume: Double) {
        self.date = date
        self.open = open
        self.high = high
        self.low = low
        self.close = close
        self.volume = volume
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.date = c.tjValue(String.self, .date, "")
        self.open = c.tjValue(Double.self, .open, 0)
        self.high = c.tjValue(Double.self, .high, 0)
        self.low = c.tjValue(Double.self, .low, 0)
        self.close = c.tjValue(Double.self, .close, 0)
        self.volume = c.tjValue(Double.self, .volume, 0)
    }

    private enum CodingKeys: String, CodingKey {
        case date = "date"
        case open = "open"
        case high = "high"
        case low = "low"
        case close = "close"
        case volume = "volume"
    }

    /// 只有 "YYYY-MM-DD" 部分，用来把日级标记（成交、观察日志）钉到分钟图上。
    var day: String {
        return date.count >= 10 ? String(date.prefix(10)) : ""
    }
}

/// 一个周期的完整序列，含来源与新鲜度。
struct BarsSeries: Decodable, Equatable {
    var symbol: String
    var market: String
    var period: String
    var bars: [KBar]
    /// "tencent" | "sina" | "cache" —— 界面显示成 腾讯 / 新浪，不冒充权威。
    var source: String
    var fetchedAt: String?
    /// 上游失败时返回的旧数据：图照画，但要标出来，不能让用户以为是实时。
    var stale: Bool
    var note: String

    var isEmpty: Bool { return bars.isEmpty }

    /// 最新一根的收盘价；空序列是 nil，绝不用 0 顶替。
    var lastClose: Double? {
        return bars.last?.close
    }

    /// 服务端返回的 fetched_at 是 RFC3339，这里只做展示，解析失败就不显示。
    var fetchedText: String {
        guard let at = fetchedAt, !at.isEmpty else { return "" }
        guard let date = TJDate.parse(at) else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: date)
    }

    init(symbol: String, market: String, period: String, bars: [KBar],
         source: String, fetchedAt: String?, stale: Bool, note: String) {
        self.symbol = symbol
        self.market = market
        self.period = period
        self.bars = bars
        self.source = source
        self.fetchedAt = fetchedAt
        self.stale = stale
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.market = c.tjValue(String.self, .market, "")
        self.period = c.tjValue(String.self, .period, KPeriod.day.rawValue)
        self.bars = c.tjValue([KBar].self, .bars, [])
        self.source = c.tjValue(String.self, .source, "")
        self.fetchedAt = c.tjOptional(String.self, .fetchedAt)
        self.stale = c.tjValue(Bool.self, .stale, false)
        self.note = c.tjValue(String.self, .note, "")
    }

    private enum CodingKeys: String, CodingKey {
        case symbol = "symbol"
        case market = "market"
        case period = "period"
        case bars = "bars"
        case source = "source"
        case fetchedAt = "fetched_at"
        case stale = "stale"
        case note = "note"
    }
}

/// K 线周期。rawValue 必须和服务端 `bars.Period` 逐字一致，
/// 否则接口返回 400「period 只支持 m1/m5/...」。
///
/// 交易员真正会看的八个周期，不把上游支持的所有间隔都塞进来。
/// `min` 组的排前面：盯盘的人一天点它最多。
enum KPeriod: String, CaseIterable, Identifiable, Equatable {
    case m1, m5, m15, m30, m60, day, week, month

    var id: String { return rawValue }

    var label: String {
        switch self {
        case .m1: return "1分"
        case .m5: return "5分"
        case .m15: return "15分"
        case .m30: return "30分"
        case .m60: return "60分"
        case .day: return "日K"
        case .week: return "周K"
        case .month: return "月K"
        }
    }

    /// 分钟线要带时分，日线及以上只到天。影响坐标轴标签的切法。
    var isIntraday: Bool {
        switch self {
        case .m1, .m5, .m15, .m30, .m60: return true
        case .day, .week, .month: return false
        }
    }

    /// 分钟组与日线组之间画一条分隔，和服务端选择器同一套分组。
    var group: Int { return isIntraday ? 0 : 1 }

    /// 详情页取多少根：和服务端 `detailLimit` 同口径。
    var detailLimit: Int {
        switch self {
        case .m1: return 240
        case .m5, .m15, .m30: return 160
        case .m60: return 120
        case .day: return 120
        case .week: return 100
        case .month: return 60
        }
    }

    /// 列表缩略图固定 20 根：缩略图要的是形状，不是序列。
    ///
    /// 1.18.0：60 → 30。60 根画在约 330pt 宽的缩略图里，每根只有 5.5pt、
    /// 蜡烛身宽不到 3pt，密成一团，形状根本读不出来；30 根时每根 11pt、
    /// 身宽约 6pt，一屏半年的走势才看得出是涨还是横。
    /// 少取一半也顺带省了列表里每行一次的绘图量（几十行 × 60 根）。
    ///
    /// 1.19.0：老板要求再少些（「现在好像取的特别多，有的取一半就足够了」），
    /// 30 → 20。20 根 × 11pt = 220pt，缩略图留白更多，但「最近一段」
    /// 的走势形状仍然读得出来；再少到 10 根就只剩一根直线了。
    static let miniLimit = 20

    /// 默认周期：日 K。大多数人打开一只票先看日线。
    static let fallback = KPeriod.day

    /// 坐标轴上的日期写法：月线 "2026-12"、分钟线 "14:40"、其余 "12-18"。
    /// 分钟图若三个标签都印 "12-18" 就等于没标。
    ///
    /// `multiDay` 表示这一屏横跨多个交易日。5 分钟线常常一屏三天，只印时钟会得到
    /// 「13:45 / 10:55 / 15:00」——中间的比开头还早，也看不出各是哪天。跨日时带上
    /// 日期；同一交易日内保持只写时钟，不为常见情形加噪音。规则与服务端
    /// `chart.axisLabel` 完全一致，两端别各写一套。
    func axisLabel(_ stamp: String, multiDay: Bool = false) -> String {
        if stamp.count < 10 { return stamp }
        if self == .month { return String(stamp.prefix(7)) }
        if isIntraday && stamp.count >= 16 {
            let start = stamp.index(stamp.startIndex, offsetBy: 11)
            let end = stamp.index(stamp.startIndex, offsetBy: 16)
            let clock = String(stamp[start..<end])
            if multiDay {
                let dStart = stamp.index(stamp.startIndex, offsetBy: 5)
                let dEnd = stamp.index(stamp.startIndex, offsetBy: 10)
                return String(stamp[dStart..<dEnd]) + " " + clock
            }
            return clock
        }
        let start = stamp.index(stamp.startIndex, offsetBy: 5)
        let end = stamp.index(stamp.startIndex, offsetBy: 10)
        return String(stamp[start..<end])
    }
}
