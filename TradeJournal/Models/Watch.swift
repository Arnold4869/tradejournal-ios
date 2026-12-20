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

    static func label(for value: Int) -> String {
        return PriorityLevel(rawValue: value)?.label ?? "未设"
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

    /// Explicit because every caller sets the sizing by hand; the synthesised
    /// memberwise init would otherwise require the new fields at every old call
    /// site, which is exactly the sort of churn that hides a dropped field.
    init(symbol: String, name: String, market: String, direction: String,
         thesis: String, watchLow: Double?, watchHigh: Double?,
         triggerCondition: String, priority: Int, notes: String, strategyID: Int?,
         watchStop: Double? = nil, accountSize: Double? = nil, riskPct: Double? = nil,
         watchBatches: [PlanTarget] = []) {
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
