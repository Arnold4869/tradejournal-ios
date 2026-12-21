import Foundation

enum WatchStatus: String, CaseIterable {
    case watching, converted, dropped

    var label: String {
        switch self {
        case .watching: return "关注中"
        case .converted: return "已立项"
        case .dropped: return "已作废"
        }
    }
}

/// The three priorities the server knows (1=高 2=中 3=低). Declared once so the
/// edit form and the labels cannot drift apart again.
enum PriorityLevel: Int, CaseIterable, Identifiable {
    case high = 1
    case medium = 2
    case low = 3

    var id: Int { return rawValue }

    var value: Int { return rawValue }

    var label: String {
        switch self {
        case .high: return "高"
        case .medium: return "中"
        case .low: return "低"
        }
    }

    /// 关注度的星数：高 3 星、中 2 星、低 1 星。
    /// 老板 1.19.0 原话：「关注度高用三星，低的话用一星」——
    /// 原来的「高/中/低」文字容易被误读成「优先级」（任务的紧急程度），
    /// 而这个字段记的是「我有多关注它」。星数把这两件事分开。
    var stars: Int {
        switch self {
        case .high: return 3
        case .medium: return 2
        case .low: return 1
        }
    }

    /// 编辑页按钮上的文案：「★★★ 高」「★★☆ 中」「★☆☆ 低」。
    ///
    /// 星数与文字一起出现，而不是只给星星：编辑页是**选择**的场合，
    /// 只给星星会让「哪一颗对应哪一档」变成要试一下才知道的事。
    /// 详情/列表里则只画星星（那里是**读**的场合，文字是噪音）。
    ///
    /// 用 ★/☆ 字符而不是 SF Symbol：编辑页这三档是**文字按钮**，
    /// 同一行里的 `Text` 才对齐得整齐；`StarRating` 那个是 Image 版，
    /// 两处不共用同一段字符串是刻意的——一个是「选择」，一个是「展示」。
    var starLabel: String {
        let filled: String = String(repeating: "★", count: stars)
        let empty: String = String(repeating: "☆", count: max(3 - stars, 0))
        return filled + empty + " " + label
    }

    static func label(for value: Int) -> String {
        return PriorityLevel(rawValue: value)?.label ?? "未设"
    }
}

/// 服务端算好的「现价相对观察区间」的位置（0.12.0 起返回）。
///
/// 全部字段都有默认值，并且 `Watch.signal` 本身是 optional：
/// 0.11.0 的服务端根本不返回这个 key，解码时走 `tjOptional` 得到 nil，
/// 界面就当作「没有信号」处理，不会崩。**App 不自己算这个值**——
/// 现价、区间、距离都由服务端给，两端各算一遍一定漂移。
struct Signal: Codable, Equatable {
    /// in_range / below / above / no_range
    var state: String
    /// 服务端已经写好的中文短语，例如「距区间 2.3%」「已到位」「未设区间」
    var text: String
    /// 距区间边界的百分比；拿不到现价或没设区间时为 nil
    var gapPct: Double?

    init(state: String, text: String, gapPct: Double?) {
        self.state = state
        self.text = text
        self.gapPct = gapPct
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.state = c.tjValue(String.self, .state, "")
        self.text = c.tjValue(String.self, .text, "")
        self.gapPct = c.tjOptional(Double.self, .gapPct)
    }

    /// 必须显式实现：`Watch` 是 `Codable`，而上面已经写了自定义
    /// `init(from:)`，一旦只实现 Decodable 半边，外层 struct 就编不过
    /// （v1.11.0 的 `PlanSize` 就栽在这里，CI 报的是外层类型不满足 Encodable）。
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(state, forKey: .state)
        try c.encode(text, forKey: .text)
        try c.encodeIfPresent(gapPct, forKey: .gapPct)
    }

    private enum CodingKeys: String, CodingKey {
        case state = "state"
        case text = "text"
        case gapPct = "gap_pct"
    }

    /// 是否已经进到区间里——界面据此换成显眼样式。
    var isInRange: Bool { return state == "in_range" }

    /// 这条信号值不值得画出来。
    ///
    /// 服务端在「没有区间也没有现价」时给的是 `no_range` + `—`，
    /// 那是一个占位符而不是信息。1.20.0：`no_range` 的其余形态
    /// （例如「未设区间」）也不再显示——老板：「点开进入详情里，不要
    /// 在上边有那行"未设区间"」，列表页同样去掉。区间没填不需要提醒；
    /// `in_range` / `below` / `above` 是真信号，照常显示。
    var isDisplayable: Bool {
        if text.isEmpty { return false }
        if state == "no_range" { return false }
        return true
    }
}

struct WatchLog: Codable, Identifiable, Equatable {
    var id: Int
    var date: String
    var price: Double?
    var note: String

    init(id: Int, date: String, price: Double?, note: String) {
        self.id = id
        self.date = date
        self.price = price
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.tjValue(Int.self, .id, 0)
        self.date = c.tjValue(String.self, .date, "")
        self.price = c.tjOptional(Double.self, .price)
        self.note = c.tjValue(String.self, .note, "")
    }

    private enum CodingKeys: String, CodingKey {
        case id = "id"
        case date = "date"
        case price = "price"
        case note = "note"
    }
}

struct Watch: Codable, Identifiable, Equatable {
    var id: Int
    var symbol: String
    var name: String
    var market: String
    var direction: String
    var thesis: String
    var watchLow: Double?
    var watchHigh: Double?
    var triggerCondition: String
    var status: String
    /// 0-3, higher is more urgent.
    var priority: Int
    var createdAt: String
    var droppedReason: String
    var notes: String
    var planID: Int?
    var logs: [WatchLog]
    /// The strategy chosen while this was still an idea. The plan created from
    /// this record inherits it unless the convert form picks another one.
    var strategyID: Int?
    /// Joined name for `strategyID`, so no client-side id → name lookup.
    var strategyName: String

    /// Live price snapshot for this watch's symbol; nil when unavailable.
    var quote: Quote?

    /// 1.19.0：T+0（当天可平）。服务端 `day_trade`，缺字段按 false。
    /// 老板：「在这再加上一个，如果是 T 加 0 的话，标注上 T 加 0。」
    /// 只影响**显示**（列表/详情加一个 T+0 pill）与表单回填；
    /// 是否真能当天平仓由服务端/券商决定，App 不参与判断。
    var dayTrade: Bool

    /// 现价相对观察区间的位置，服务端算好给。nil = 服务端版本早于 0.12.0。
    var signal: Signal?

    // Position sizing — the same four numbers a plan carries, because a record
    // you are still watching is where the "how big would this be" question
    // actually comes up. All optional: an idea with no capital number is still
    // a complete idea.
    var watchStop: Double?
    var accountSize: Double?
    var riskPct: Double?
    /// Staged entries as the user entered them (price/ratio/note), not the
    /// shares: those are computed server-side and come back in `size`.
    var watchBatches: [PlanTarget]
    /// Server-computed position; nil only if the server predates the feature.
    var size: PlanSize?

    var statusEnum: WatchStatus? { return WatchStatus(rawValue: status) }
    var statusLabel: String { return statusEnum?.label ?? status }
    var marketLabel: String { return Market(rawValue: market)?.label ?? market }
    var directionLabel: String { return TradeDirection(rawValue: direction)?.label ?? direction }

    /// 1.21.0 展示用：服务端给了（true）就以服务端为准；字段缺失（旧服务端）
    /// 才用本地兜底。不要在解码处替换 `dayTrade` —— 那会用本地猜测掩盖
    /// 服务端 bug（见 DayTrade.swift 注释）。列表/详情的 T+0 标注一律读这里。
    var isDayTrade: Bool {
        return dayTrade || (symbol.isEmpty ? false : DayTrade.fallback(symbol: symbol, market: market))
    }

    /// Mirrors the server's vocabulary exactly (internal/web/format.go
    /// priorityText + ORDER BY priority ASC): 1=高, 2=中, 3=低. The App used to
    /// number them the other way round, so the same record read "急" here and
    /// "低" on the web page — one scale, one meaning.
    var priorityLabel: String { return PriorityLevel.label(for: priority) }

    /// Sort key: 未设置 sinks below 低 instead of sorting first like a raw 0.
    var priorityRank: Int {
        return priority >= 1 && priority <= 3 ? priority : 9
    }

    /// Days spent on the watch list (created_at → today, at least 1).
    var watchingDays: Int {
        guard let created = TJDate.parse(createdAt) else { return 0 }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: created),
                                                   to: Calendar.current.startOfDay(for: Date())).day ?? 0
        return max(days, 0) + 1
    }

    var rangeText: String {
        if let low = watchLow, let high = watchHigh {
            return "\(TJFormat.num(low)) – \(TJFormat.num(high))"
        }
        if let low = watchLow {
            return "≥ \(TJFormat.num(low))"
        }
        if let high = watchHigh {
            return "≤ \(TJFormat.num(high))"
        }
        return "—"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.tjValue(Int.self, .id, 0)
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.name = c.tjValue(String.self, .name, "")
        self.market = c.tjValue(String.self, .market, "stock")
        self.direction = c.tjValue(String.self, .direction, "long")
        self.thesis = c.tjValue(String.self, .thesis, "")
        self.watchLow = c.tjOptional(Double.self, .watchLow)
        self.watchHigh = c.tjOptional(Double.self, .watchHigh)
        self.triggerCondition = c.tjValue(String.self, .triggerCondition, "")
        self.status = c.tjValue(String.self, .status, "watching")
        self.priority = c.tjValue(Int.self, .priority, 0)
        self.createdAt = c.tjValue(String.self, .createdAt, "")
        self.droppedReason = c.tjValue(String.self, .droppedReason, "")
        self.notes = c.tjValue(String.self, .notes, "")
        self.planID = c.tjOptional(Int.self, .planID)
        self.logs = c.tjValue([WatchLog].self, .logs, [])
        self.strategyID = c.tjOptional(Int.self, .strategyID)
        self.strategyName = c.tjValue(String.self, .strategyName, "")
        self.quote = c.tjOptional(Quote.self, .quote)
        // 1.19.0：`day_trade` 是并行任务新加的字段，服务端还没上线时
        // 整个 key 缺失——`tjValue` 给 false，界面就当作「不是 T+0」。
        self.dayTrade = c.tjValue(Bool.self, .dayTrade, false)
        self.signal = c.tjOptional(Signal.self, .signal)
        self.watchStop = c.tjOptional(Double.self, .watchStop)
        self.accountSize = c.tjOptional(Double.self, .accountSize)
        self.riskPct = c.tjOptional(Double.self, .riskPct)
        self.watchBatches = c.tjValue([PlanTarget].self, .watchBatches, [])
        self.size = c.tjOptional(PlanSize.self, .size)
    }

    private enum CodingKeys: String, CodingKey {
        case id = "id"
        case symbol = "symbol"
        case name = "name"
        case market = "market"
        case direction = "direction"
        case thesis = "thesis"
        case watchLow = "watch_low"
        case watchHigh = "watch_high"
        case triggerCondition = "trigger_condition"
        case status = "status"
        case priority = "priority"
        case createdAt = "created_at"
        case droppedReason = "dropped_reason"
        case notes = "notes"
        case planID = "plan_id"
        case logs = "logs"
        case strategyID = "strategy_id"
        case strategyName = "strategy_name"
        case quote = "quote"
        case dayTrade = "day_trade"
        case signal = "signal"
        case watchStop = "watch_stop"
        case accountSize = "account_size"
        case riskPct = "risk_pct"
        case watchBatches = "watch_batches"
        case size = "size"
    }
}

struct WatchBody: Encodable {
    var symbol: String
    var name: String
    var market: String
    var direction: String
    var thesis: String
    var watchLow: Double?
    var watchHigh: Double?
    var triggerCondition: String
    var priority: Int
    var notes: String
    /// The strategy chosen for this idea. Always encoded (null when cleared) so
    /// "no strategy" is distinguishable from "field not sent": the server
    /// treats an absent field as "leave it alone".
    var strategyID: Int?
    /// Position sizing, identical in meaning to a plan's (see Plan.accountSize).
    var watchStop: Double?
    var accountSize: Double?
    var riskPct: Double?
    var watchBatches: [PlanTarget]
    /// 1.19.0：T+0（当天可平）。nil = 这次不改这一列（PATCH 语义），
    /// 新建时调用方总会给一个值。
    var dayTrade: Bool?

    /// Explicit because every caller sets the sizing by hand; the synthesised
    /// memberwise init would otherwise require the new fields at every old call
    /// site, which is exactly the sort of churn that hides a dropped field.
    init(symbol: String, name: String, market: String, direction: String,
         thesis: String, watchLow: Double?, watchHigh: Double?,
         triggerCondition: String, priority: Int, notes: String, strategyID: Int?,
         watchStop: Double? = nil, accountSize: Double? = nil, riskPct: Double? = nil,
         watchBatches: [PlanTarget] = [], dayTrade: Bool? = nil) {
        self.symbol = symbol
        self.name = name
        self.market = market
        self.direction = direction
        self.thesis = thesis
        self.watchLow = watchLow
        self.watchHigh = watchHigh
        self.triggerCondition = triggerCondition
        self.priority = priority
        self.notes = notes
        self.strategyID = strategyID
        self.watchStop = watchStop
        self.accountSize = accountSize
        self.riskPct = riskPct
        self.watchBatches = watchBatches
        self.dayTrade = dayTrade
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(symbol, forKey: .symbol)
        try c.encode(name, forKey: .name)
        try c.encode(market, forKey: .market)
        try c.encode(direction, forKey: .direction)
        try c.encode(thesis, forKey: .thesis)
        if let watchLow = watchLow {
            try c.encode(watchLow, forKey: .watchLow)
        } else {
            try c.encodeNil(forKey: .watchLow)
        }
        if let watchHigh = watchHigh {
            try c.encode(watchHigh, forKey: .watchHigh)
        } else {
            try c.encodeNil(forKey: .watchHigh)
        }
        try c.encode(triggerCondition, forKey: .triggerCondition)
        try c.encode(priority, forKey: .priority)
        try c.encode(notes, forKey: .notes)
        if let strategyID = strategyID {
            try c.encode(strategyID, forKey: .strategyID)
        } else {
            try c.encodeNil(forKey: .strategyID)
        }
        // Same rule as the plan body: a nil capital is sent as null, meaning
        // "size this on no capital figure", never as a guessed default.
        if let watchStop = watchStop {
            try c.encode(watchStop, forKey: .watchStop)
        } else {
            try c.encodeNil(forKey: .watchStop)
        }
        if let accountSize = accountSize {
            try c.encode(accountSize, forKey: .accountSize)
        } else {
            try c.encodeNil(forKey: .accountSize)
        }
        if let riskPct = riskPct {
            try c.encode(riskPct, forKey: .riskPct)
        } else {
            try c.encodeNil(forKey: .riskPct)
        }
        // Only the user's inputs travel: the server computes the share counts.
        try c.encode(watchBatches, forKey: .watchBatches)
        // 1.19.0：nil 就不发——服务端把「缺字段」当「别动这一列」，
        // 老版本 App 的请求因此不会把别人设的 T+0 覆盖成 false。
        if let dayTrade = dayTrade {
            try c.encode(dayTrade, forKey: .dayTrade)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case symbol = "symbol"
        case name = "name"
        case market = "market"
        case direction = "direction"
        case thesis = "thesis"
        case watchLow = "watch_low"
        case watchHigh = "watch_high"
        case triggerCondition = "trigger_condition"
        case priority = "priority"
        case notes = "notes"
        case strategyID = "strategy_id"
        case watchStop = "watch_stop"
        case accountSize = "account_size"
        case riskPct = "risk_pct"
        case watchBatches = "watch_batches"
        case dayTrade = "day_trade"
    }
}

struct WatchLogBody: Encodable {
    var date: String
    var price: Double?
    var note: String

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(date, forKey: .date)
        if let price = price {
            try c.encode(price, forKey: .price)
        } else {
            try c.encodeNil(forKey: .price)
        }
        try c.encode(note, forKey: .note)
    }

    private enum CodingKeys: String, CodingKey {
        case date = "date"
        case price = "price"
        case note = "note"
    }
}

struct DropBody: Encodable {
    var reason: String

    private enum CodingKeys: String, CodingKey {
        case reason = "reason"
    }
}

struct WatchListResponse: Decodable {
    var watches: [Watch]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.watches = c.tjValue([Watch].self, .watches, [])
    }

    private enum CodingKeys: String, CodingKey {
        case watches = "watches"
    }
}
