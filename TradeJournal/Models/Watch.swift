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

    /// Live price snapshot for this watch's symbol; nil when unavailable.
    var quote: Quote?

    var statusEnum: WatchStatus? { return WatchStatus(rawValue: status) }
    var statusLabel: String { return statusEnum?.label ?? status }
    var marketLabel: String { return Market(rawValue: market)?.label ?? market }
    var directionLabel: String { return TradeDirection(rawValue: direction)?.label ?? direction }

    var priorityLabel: String {
        switch priority {
        case 3: return "急"
        case 2: return "高"
        case 1: return "中"
        default: return "低"
        }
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
        self.quote = c.tjOptional(Quote.self, .quote)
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
        case quote = "quote"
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
