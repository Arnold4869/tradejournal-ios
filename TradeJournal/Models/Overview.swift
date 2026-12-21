import Foundation

// MARK: - 2.0.0 新端点（服务端可能尚未上线：调用方必须容忍 404 并隐藏对应区块）

/// `GET /api/v1/account/equity?days=90`
struct EquityResponse: Decodable, Equatable {
    var days: Int
    var points: [EquityPoint]
    var initialCapital: Double?
    var note: String

    init(days: Int, points: [EquityPoint], initialCapital: Double?, note: String) {
        self.days = days
        self.points = points
        self.initialCapital = initialCapital
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.days = c.tjValue(Int.self, .days, 0)
        self.points = c.tjValue([EquityPoint].self, .points, [])
        self.initialCapital = c.tjOptional(Double.self, .initialCapital)
        self.note = c.tjValue(String.self, .note, "")
    }

    private enum CodingKeys: String, CodingKey {
        case days = "days"
        case points = "points"
        case initialCapital = "initial_capital"
        case note = "note"
    }
}

struct EquityPoint: Decodable, Equatable, Identifiable {
    var date: String
    var total: Double?
    var cash: Double?
    var marketValue: Double?
    var pnl: Double?
    var pnlPct: Double?
    var priced: Int
    var missing: Int

    var id: String { return date }

    init(date: String, total: Double?, cash: Double?, marketValue: Double?,
         pnl: Double?, pnlPct: Double?, priced: Int, missing: Int) {
        self.date = date
        self.total = total
        self.cash = cash
        self.marketValue = marketValue
        self.pnl = pnl
        self.pnlPct = pnlPct
        self.priced = priced
        self.missing = missing
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.date = c.tjValue(String.self, .date, "")
        self.total = c.tjOptional(Double.self, .total)
        self.cash = c.tjOptional(Double.self, .cash)
        self.marketValue = c.tjOptional(Double.self, .marketValue)
        self.pnl = c.tjOptional(Double.self, .pnl)
        self.pnlPct = c.tjOptional(Double.self, .pnlPct)
        self.priced = c.tjValue(Int.self, .priced, 0)
        self.missing = c.tjValue(Int.self, .missing, 0)
    }

    private enum CodingKeys: String, CodingKey {
        case date = "date"
        case total = "total"
        case cash = "cash"
        case marketValue = "market_value"
        case pnl = "pnl"
        case pnlPct = "pnl_pct"
        case priced = "priced"
        case missing = "missing"
    }
}

/// `GET /api/v1/reviews/pending`
struct PendingReviewsResponse: Decodable, Equatable {
    var pending: [PendingReview]
    var count: Int

    init(pending: [PendingReview], count: Int) {
        self.pending = pending
        self.count = count
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.pending = c.tjValue([PendingReview].self, .pending, [])
        self.count = c.tjValue(Int.self, .count, 0)
    }

    private enum CodingKeys: String, CodingKey {
        case pending = "pending"
        case count = "count"
    }
}

struct PendingReview: Decodable, Equatable, Identifiable {
    var planID: Int
    var symbol: String
    var name: String
    var direction: String
    var strategyName: String
    var closedAt: String
    var entryAvg: Double?
    var exitAvg: Double?
    var realized: Double?
    var systemR: Double?
    var holdingDays: Int
    var tradesCount: Int

    var id: Int { return planID }

    var directionLabel: String {
        return TradeDirection(rawValue: direction)?.label ?? direction
    }

    init(planID: Int, symbol: String, name: String, direction: String,
         strategyName: String, closedAt: String, entryAvg: Double?, exitAvg: Double?,
         realized: Double?, systemR: Double?, holdingDays: Int, tradesCount: Int) {
        self.planID = planID
        self.symbol = symbol
        self.name = name
        self.direction = direction
        self.strategyName = strategyName
        self.closedAt = closedAt
        self.entryAvg = entryAvg
        self.exitAvg = exitAvg
        self.realized = realized
        self.systemR = systemR
        self.holdingDays = holdingDays
        self.tradesCount = tradesCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.planID = c.tjValue(Int.self, .planID, 0)
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.name = c.tjValue(String.self, .name, "")
        self.direction = c.tjValue(String.self, .direction, "long")
        self.strategyName = c.tjValue(String.self, .strategyName, "")
        self.closedAt = c.tjValue(String.self, .closedAt, "")
        self.entryAvg = c.tjOptional(Double.self, .entryAvg)
        self.exitAvg = c.tjOptional(Double.self, .exitAvg)
        self.realized = c.tjOptional(Double.self, .realized)
        self.systemR = c.tjOptional(Double.self, .systemR)
        self.holdingDays = c.tjValue(Int.self, .holdingDays, 0)
        self.tradesCount = c.tjValue(Int.self, .tradesCount, 0)
    }

    private enum CodingKeys: String, CodingKey {
        case planID = "plan_id"
        case symbol = "symbol"
        case name = "name"
        case direction = "direction"
        case strategyName = "strategy_name"
        case closedAt = "closed_at"
        case entryAvg = "entry_avg"
        case exitAvg = "exit_avg"
        case realized = "realized"
        case systemR = "system_r"
        case holdingDays = "holding_days"
        case tradesCount = "trades_count"
    }
}

// MARK: - Timeline

/// `GET /api/v1/symbols/{code}/timeline?market=`
struct SymbolTimeline: Decodable, Equatable {
    var symbol: String
    var name: String
    var market: String
    var dayTrade: Bool
    var dayTradeReason: String
    var position: TimelinePosition?
    var summary: TimelineSummary
    var events: [TimelineEvent]

    var displayName: String { return name.isEmpty ? symbol : name }

    init(symbol: String, name: String, market: String, dayTrade: Bool,
         dayTradeReason: String, position: TimelinePosition?,
         summary: TimelineSummary, events: [TimelineEvent]) {
        self.symbol = symbol
        self.name = name
        self.market = market
        self.dayTrade = dayTrade
        self.dayTradeReason = dayTradeReason
        self.position = position
        self.summary = summary
        self.events = events
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.name = c.tjValue(String.self, .name, "")
        self.market = c.tjValue(String.self, .market, "")
        self.dayTrade = c.tjValue(Bool.self, .dayTrade, false)
        self.dayTradeReason = c.tjValue(String.self, .dayTradeReason, "")
        self.position = c.tjOptional(TimelinePosition.self, .position)
        self.summary = c.tjValue(TimelineSummary.self, .summary, TimelineSummary.empty)
        self.events = c.tjValue([TimelineEvent].self, .events, [])
    }

    private enum CodingKeys: String, CodingKey {
        case symbol = "symbol"
        case name = "name"
        case market = "market"
        case dayTrade = "day_trade"
        case dayTradeReason = "day_trade_reason"
        case position = "position"
        case summary = "summary"
        case events = "events"
    }
}

struct TimelinePosition: Decodable, Equatable {
    var qty: Double
    var avgCost: Double
    var last: Double?
    var pnl: Double?
    var pnlPct: Double?
    var weight: Double?

    init(qty: Double, avgCost: Double, last: Double?, pnl: Double?,
         pnlPct: Double?, weight: Double?) {
        self.qty = qty
        self.avgCost = avgCost
        self.last = last
        self.pnl = pnl
        self.pnlPct = pnlPct
        self.weight = weight
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.qty = c.tjValue(Double.self, .qty, 0)
        self.avgCost = c.tjValue(Double.self, .avgCost, 0)
        self.last = c.tjOptional(Double.self, .last)
        self.pnl = c.tjOptional(Double.self, .pnl)
        self.pnlPct = c.tjOptional(Double.self, .pnlPct)
        self.weight = c.tjOptional(Double.self, .weight)
    }

    private enum CodingKeys: String, CodingKey {
        case qty = "qty"
        case avgCost = "avg_cost"
        case last = "last"
        case pnl = "pnl"
        case pnlPct = "pnl_pct"
        case weight = "weight"
    }
}

struct TimelineSummary: Decodable, Equatable {
    var watchCount: Int
    var planCount: Int
    var closedCount: Int
    var tradeCount: Int
    var realized: Double?
    var unrealized: Double?
    var winCount: Int
    var lossCount: Int

    static let empty = TimelineSummary(watchCount: 0, planCount: 0, closedCount: 0,
                                       tradeCount: 0, realized: nil, unrealized: nil,
                                       winCount: 0, lossCount: 0)

    init(watchCount: Int, planCount: Int, closedCount: Int, tradeCount: Int,
         realized: Double?, unrealized: Double?, winCount: Int, lossCount: Int) {
        self.watchCount = watchCount
        self.planCount = planCount
        self.closedCount = closedCount
        self.tradeCount = tradeCount
        self.realized = realized
        self.unrealized = unrealized
        self.winCount = winCount
        self.lossCount = lossCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.watchCount = c.tjValue(Int.self, .watchCount, 0)
        self.planCount = c.tjValue(Int.self, .planCount, 0)
        self.closedCount = c.tjValue(Int.self, .closedCount, 0)
        self.tradeCount = c.tjValue(Int.self, .tradeCount, 0)
        self.realized = c.tjOptional(Double.self, .realized)
        self.unrealized = c.tjOptional(Double.self, .unrealized)
        self.winCount = c.tjValue(Int.self, .winCount, 0)
        self.lossCount = c.tjValue(Int.self, .lossCount, 0)
    }

    private enum CodingKeys: String, CodingKey {
        case watchCount = "watch_count"
        case planCount = "plan_count"
        case closedCount = "closed_count"
        case tradeCount = "trade_count"
        case realized = "realized"
        case unrealized = "unrealized"
        case winCount = "win_count"
        case lossCount = "loss_count"
    }
}

struct TimelineEvent: Decodable, Equatable, Identifiable {
    var at: String
    /// watch | plan | fill | close | review
    var kind: String
    var eventID: Int
    var title: String
    var detail: String
    var ref: String

    var id: String { return "\(kind)-\(eventID)-\(at)" }

    var kindLabel: String {
        switch kind {
        case "watch": return "关注"
        case "plan": return "计划"
        case "fill": return "成交"
        case "close": return "平仓"
        case "review": return "复盘"
        default: return kind
        }
    }

    init(at: String, kind: String, eventID: Int, title: String, detail: String, ref: String) {
        self.at = at
        self.kind = kind
        self.eventID = eventID
        self.title = title
        self.detail = detail
        self.ref = ref
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.at = c.tjValue(String.self, .at, "")
        self.kind = c.tjValue(String.self, .kind, "")
        self.eventID = c.tjValue(Int.self, .eventID, 0)
        self.title = c.tjValue(String.self, .title, "")
        self.detail = c.tjValue(String.self, .detail, "")
        self.ref = c.tjValue(String.self, .ref, "")
    }

    private enum CodingKeys: String, CodingKey {
        case at = "at"
        case kind = "kind"
        case eventID = "id"
        case title = "title"
        case detail = "detail"
        case ref = "ref"
    }
}
