import Foundation

// MARK: - Decoding helpers
//
// Every field in the API is optional-safe by design (the server emits null for
// absent values). These helpers make one missing or null key a default instead
// of a decode failure for the whole list.

extension KeyedDecodingContainer {
    /// `decodeIfPresent` already returns an Optional, so `try?` would wrap it a
    /// second time and the conditional binding below would fail to compile.
    /// Decode into a plain optional instead and treat any throw as "absent".
    func tjValue<T: Decodable>(_ type: T.Type, _ key: Key, _ fallback: T) -> T {
        if let value = (try? decodeIfPresent(type, forKey: key)) ?? nil {
            return value
        }
        return fallback
    }

    func tjOptional<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        return (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}

// MARK: - Vocabulary

enum PlanStatus: String, CaseIterable, Identifiable {
    case watching, planned, entered, closed, reviewed, cancelled

    var id: String { return rawValue }

    var label: String {
        switch self {
        case .watching: return "关注中"
        case .planned: return "等信号"
        case .entered: return "持仓中"
        case .closed: return "已平仓"
        case .reviewed: return "已复盘"
        case .cancelled: return "已取消"
        }
    }

    /// Statuses whose trade logic is frozen on the server side.
    var isLocked: Bool {
        return self == .closed || self == .reviewed
    }

    var isActive: Bool {
        return self == .planned || self == .entered
    }
}

enum Market: String, CaseIterable, Identifiable {
    case stock, fund, futures, hk, us, other

    var id: String { return rawValue }

    var label: String {
        switch self {
        case .stock: return "A股"
        case .fund: return "场内基金"
        case .futures: return "期货"
        case .hk: return "港股"
        case .us: return "美股"
        case .other: return "其它"
        }
    }
}

enum TradeDirection: String, CaseIterable, Identifiable {
    case long, short

    var id: String { return rawValue }

    var label: String {
        switch self {
        case .long: return "做多"
        case .short: return "做空"
        }
    }
}

enum TradeSide: String, CaseIterable, Identifiable {
    case buy, sell

    var id: String { return rawValue }

    var label: String {
        switch self {
        case .buy: return "买入"
        case .sell: return "卖出"
        }
    }
}

enum ReviewResult: String, CaseIterable, Identifiable {
    case win, loss, breakeven, open

    var id: String { return rawValue }

    var label: String {
        switch self {
        case .win: return "盈利"
        case .loss: return "亏损"
        case .breakeven: return "打平"
        case .open: return "未结束"
        }
    }
}

/// The strategy family. The raw values here must match what the server seeds
/// and what the template form writes, because they round-trip through the API:
/// the built-in 套利 strategy is stored as `arb`, not `arbitrage`.
enum StrategyKind: String, CaseIterable {
    case trend, swing, bottom, arbitrage = "arb"
    /// Anything the user creates starts here; the server's default is `custom`.
    case custom

    var label: String {
        switch self {
        case .trend: return "趋势"
        case .swing: return "波段"
        // 1.15.0：产品词「抓底」→「抄底」。只改显示：rawValue 仍是 `bottom`
        // （对服务端 `kind` 字段），模板名「抓底/左侧」是用户可改的数据，
        // 存在服务端库里，App 不负责改。
        case .bottom: return "抄底"
        case .arbitrage: return "套利"
        case .custom: return "自定义"
        }
    }

    /// The value to send when creating or editing a strategy.
    var apiValue: String { return rawValue }

    static func label(for raw: String) -> String {
        // Older records may still say "arbitrage"; treat both spellings alike so
        // a strategy never renders as a bare English token.
        if raw == "arbitrage" { return StrategyKind.arbitrage.label }
        return StrategyKind(rawValue: raw)?.label ?? raw
    }
}

/// The fixed deviation vocabulary used by the server's review form.
enum DeviationVocabulary {
    static let all: [String] = ["提前进场", "追高", "挪止损", "情绪加仓", "该走没走",
                                "仓位超标", "计划外交易", "没设止损", "频繁交易", "其它"]
}

/// Fallback mood vocabulary; `/templates` returns the authoritative list.
enum MoodVocabulary {
    static let fallback: [String] = ["平静", "急躁", "FOMO", "焦虑", "亢奋", "报复性", "疲惫"]
}

// MARK: - Target / Trade / Review / PnL

struct PlanTarget: Codable, Identifiable, Equatable {
    var price: Double
    var ratio: Double
    var note: String

    var id: String { return "\(price)-\(ratio)-\(note)" }

    init(price: Double, ratio: Double, note: String) {
        self.price = price
        self.ratio = ratio
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.price = c.tjValue(Double.self, .price, 0)
        self.ratio = c.tjValue(Double.self, .ratio, 0)
        self.note = c.tjValue(String.self, .note, "")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(price, forKey: .price)
        try c.encode(ratio, forKey: .ratio)
        try c.encode(note, forKey: .note)
    }

    private enum CodingKeys: String, CodingKey {
        case price = "price"
        case ratio = "ratio"
        case note = "note"
    }
}

struct Trade: Codable, Identifiable, Equatable {
    var id: Int
    var side: String
    var qty: Double
    var price: Double
    var fee: Double
    var tradedAt: String
    var note: String

    var sideEnum: TradeSide? { return TradeSide(rawValue: side) }
    var sideLabel: String { return sideEnum?.label ?? side }

    init(id: Int, side: String, qty: Double, price: Double, fee: Double, tradedAt: String, note: String) {
        self.id = id
        self.side = side
        self.qty = qty
        self.price = price
        self.fee = fee
        self.tradedAt = tradedAt
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.tjValue(Int.self, .id, 0)
        self.side = c.tjValue(String.self, .side, "")
        self.qty = c.tjValue(Double.self, .qty, 0)
        self.price = c.tjValue(Double.self, .price, 0)
        self.fee = c.tjValue(Double.self, .fee, 0)
        self.tradedAt = c.tjValue(String.self, .tradedAt, "")
        self.note = c.tjValue(String.self, .note, "")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(side, forKey: .side)
        try c.encode(qty, forKey: .qty)
        try c.encode(price, forKey: .price)
        try c.encode(fee, forKey: .fee)
        try c.encode(tradedAt, forKey: .tradedAt)
        try c.encode(note, forKey: .note)
    }
    private enum CodingKeys: String, CodingKey {
        case id = "id"
        case side = "side"
        case qty = "qty"
        case price = "price"
        case fee = "fee"
        case tradedAt = "traded_at"
        case note = "note"
    }
}

/// Aggregated position result computed by the server from the fills.
/// `hasTrades == false` means every amount renders "—", not 0.
/// `hasR == false` means the R column renders "—", not 0.
struct PlanPnL: Codable, Equatable {
    var boughtQty: Double
    var soldQty: Double
    var openQty: Double
    var avgCost: Double
    var realized: Double
    var unrealized: Double
    var totalFees: Double
    var markPrice: Double
    var totalPnl: Double
    /// System R derived from actual fills — the only R the UI shows.
    var rMultiple: Double
    var hasR: Bool
    var hasTrades: Bool

    static let empty = PlanPnL(boughtQty: 0, soldQty: 0, openQty: 0, avgCost: 0,
                               realized: 0, unrealized: 0, totalFees: 0, markPrice: 0,
                               totalPnl: 0, rMultiple: 0, hasR: false, hasTrades: false)

    init(boughtQty: Double, soldQty: Double, openQty: Double, avgCost: Double,
         realized: Double, unrealized: Double, totalFees: Double, markPrice: Double,
         totalPnl: Double, rMultiple: Double, hasR: Bool, hasTrades: Bool) {
        self.boughtQty = boughtQty
        self.soldQty = soldQty
        self.openQty = openQty
        self.avgCost = avgCost
        self.realized = realized
        self.unrealized = unrealized
        self.totalFees = totalFees
        self.markPrice = markPrice
        self.totalPnl = totalPnl
        self.rMultiple = rMultiple
        self.hasR = hasR
        self.hasTrades = hasTrades
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.boughtQty = c.tjValue(Double.self, .boughtQty, 0)
        self.soldQty = c.tjValue(Double.self, .soldQty, 0)
        self.openQty = c.tjValue(Double.self, .openQty, 0)
        self.avgCost = c.tjValue(Double.self, .avgCost, 0)
        self.realized = c.tjValue(Double.self, .realized, 0)
        self.unrealized = c.tjValue(Double.self, .unrealized, 0)
        self.totalFees = c.tjValue(Double.self, .totalFees, 0)
        self.markPrice = c.tjValue(Double.self, .markPrice, 0)
        self.totalPnl = c.tjValue(Double.self, .totalPnl, 0)
        self.rMultiple = c.tjValue(Double.self, .rMultiple, 0)
        self.hasR = c.tjValue(Bool.self, .hasR, false)
        self.hasTrades = c.tjValue(Bool.self, .hasTrades, false)
    }
    private enum CodingKeys: String, CodingKey {
        case boughtQty = "bought_qty"
        case soldQty = "sold_qty"
        case openQty = "open_qty"
        case avgCost = "avg_cost"
        case realized = "realized"
        case unrealized = "unrealized"
        case totalFees = "total_fees"
        case markPrice = "mark_price"
        case totalPnl = "total_pnl"
        case rMultiple = "r_multiple"
        case hasR = "has_r"
        case hasTrades = "has_trades"
    }
}

// MARK: - Position size

/// One staged entry with the shares it buys, as the server computed them.
///
/// Encodable as well as Decodable: `Watch` is `Codable` and carries these, so a
/// decode-only struct would break the whole record's conformance.
struct PlanBatch: Codable, Equatable {
    var price: Double
    var ratio: Double
    var note: String
    var qty: Double
    var amount: Double

    init(price: Double, ratio: Double, note: String, qty: Double, amount: Double) {
        self.price = price
        self.ratio = ratio
        self.note = note
        self.qty = qty
        self.amount = amount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.price = c.tjValue(Double.self, .price, 0)
        self.ratio = c.tjValue(Double.self, .ratio, 0)
        self.note = c.tjValue(String.self, .note, "")
        self.qty = c.tjValue(Double.self, .qty, 0)
        self.amount = c.tjValue(Double.self, .amount, 0)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(price, forKey: .price)
        try c.encode(ratio, forKey: .ratio)
        try c.encode(note, forKey: .note)
        try c.encode(qty, forKey: .qty)
        try c.encode(amount, forKey: .amount)
    }

    private enum CodingKeys: String, CodingKey {
        case price = "price"
        case ratio = "ratio"
        case note = "note"
        case qty = "qty"
        case amount = "amount"
    }
}

/// Server-computed position for one plan: how many shares a given capital and
/// stop price allow, and why not when they do not.
///
/// Decoding is deliberately total — a plan with no capital arrives as
/// `ok: false` plus a Chinese reason, never as `qty: 0` with no explanation.
struct PlanSize: Codable, Equatable {
    var ok: Bool
    var reason: String
    var entry: Double
    var stop: Double
    var riskAmount: Double
    var perShareRisk: Double
    var qty: Double
    var notional: Double
    var accountPct: Double
    var overAccount: Bool
    var batches: [PlanBatch]

    static let none = PlanSize(ok: false, reason: "", entry: 0, stop: 0, riskAmount: 0,
                              perShareRisk: 0, qty: 0, notional: 0, accountPct: 0,
                              overAccount: false, batches: [])

    init(ok: Bool, reason: String, entry: Double, stop: Double, riskAmount: Double,
         perShareRisk: Double, qty: Double, notional: Double, accountPct: Double,
         overAccount: Bool, batches: [PlanBatch]) {
        self.ok = ok
        self.reason = reason
        self.entry = entry
        self.stop = stop
        self.riskAmount = riskAmount
        self.perShareRisk = perShareRisk
        self.qty = qty
        self.notional = notional
        self.accountPct = accountPct
        self.overAccount = overAccount
        self.batches = batches
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.ok = c.tjValue(Bool.self, .ok, false)
        self.reason = c.tjValue(String.self, .reason, "")
        self.entry = c.tjValue(Double.self, .entry, 0)
        self.stop = c.tjValue(Double.self, .stop, 0)
        self.riskAmount = c.tjValue(Double.self, .riskAmount, 0)
        self.perShareRisk = c.tjValue(Double.self, .perShareRisk, 0)
        self.qty = c.tjValue(Double.self, .qty, 0)
        self.notional = c.tjValue(Double.self, .notional, 0)
        self.accountPct = c.tjValue(Double.self, .accountPct, 0)
        self.overAccount = c.tjValue(Bool.self, .overAccount, false)
        self.batches = c.tjValue([PlanBatch].self, .batches, [])
    }

    /// Only needed because `Watch` is Codable and carries a `size`; the app
    /// never sends this back (the server recomputes it), so the field names
    /// simply mirror the ones it decodes.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(ok, forKey: .ok)
        try c.encode(reason, forKey: .reason)
        try c.encode(entry, forKey: .entry)
        try c.encode(stop, forKey: .stop)
        try c.encode(riskAmount, forKey: .riskAmount)
        try c.encode(perShareRisk, forKey: .perShareRisk)
        try c.encode(qty, forKey: .qty)
        try c.encode(notional, forKey: .notional)
        try c.encode(accountPct, forKey: .accountPct)
        try c.encode(overAccount, forKey: .overAccount)
        try c.encode(batches, forKey: .batches)
    }

    private enum CodingKeys: String, CodingKey {
        case ok = "ok"
        case reason = "reason"
        case entry = "entry"
        case stop = "stop"
        case riskAmount = "risk_amount"
        case perShareRisk = "per_share_risk"
        case qty = "qty"
        case notional = "notional"
        case accountPct = "account_pct"
        case overAccount = "over_account"
        case batches = "batches"
    }
}

// MARK: - Plan

struct Plan: Decodable, Identifiable, Equatable {
    var id: Int
    var symbol: String
    var name: String
    var market: String
    var direction: String
    var strategyID: Int?
    var strategyName: String
    var strategyKind: String
    var timeframe: String
    var status: String
    var planEntry: String
    var planStop: Double?
    var planTargets: [PlanTarget]
    var planSize: String
    var riskPct: Double?

    /// 1.19.0：T+0（当天可平）。服务端 `day_trade`，缺字段按 false。
    /// 与 `Watch.dayTrade` 同一个字段、同一个契约；这里只做展示与回填，
    /// 能不能当天平仓由服务端/券商决定。
    var dayTrade: Bool

    /// Account capital for this plan only, optional on purpose: the same idea
    /// is a different bet on a 50k account and a 500k one, so there is no
    /// global setting that could silently size this plan with another
    /// account's money. nil means "not filled in" — the size block then
    /// explains why it cannot compute rather than guessing a default.
    var accountSize: Double?
    /// Staged entries, mirroring plan_targets: price + share of the position.
    var planBatches: [PlanTarget]
    /// Server-computed position size. Shipped so the app never re-implements
    /// the formula — one rounding rule, one place to fix it.
    var size: PlanSize

    var thesis: String
    var invalidation: String
    var worstCase: String

    var psychScore: Int?
    var mood: [String]
    var psychAnswers: [String: PsychAnswer]
    var checklistAnswers: [String: Bool]

    /// Frozen original text produced by the server at creation time.
    /// Read-only in every view and never sent back on edit.
    var planSnapshot: String
    var snapshotAt: String?
    var currentPrice: Double?

    var createdAt: String
    var plannedAt: String?
    var enteredAt: String?
    var closedAt: String?

    var sourceWatchID: Int?
    /// 这条计划在观察阶段写下的日志（服务端 0.12.0 起随详情返回）。
    ///
    /// 列表接口与「不是从关注转来的计划」都返回空数组 `[]`（不是 null），
    /// 所以这里用 `tjValue` + 默认 `[]`；字段不存在时同样是空数组，
    /// 0.11.0 的服务端不会因此让整个详情解码失败。
    /// 顺序是服务端排好的 date DESC，App 不再排一次。
    var sourceWatchLogs: [WatchLog]
    var trades: [Trade]
    var review: Review?
    var pnl: PlanPnL

    /// Live price snapshot for this plan's symbol. nil when the server has no
    /// quote service or the feed did not answer — the view then shows 手动价 only.
    var quote: Quote?

    var idValue: Int { return id }
    var statusEnum: PlanStatus? {
        if let s = PlanStatus(rawValue: status) { return s }
        // Rows written before the status set was settled may say "dropped".
        // plans use "cancelled"; "dropped" belongs to the watchlist. Map the
        // legacy value so those rows still render with a Chinese label instead
        // of leaking the raw word into the UI.
        if status == "dropped" { return .cancelled }
        return nil
    }
    var statusLabel: String { return statusEnum?.label ?? status }
    var isLocked: Bool { return statusEnum?.isLocked ?? false }
    var marketLabel: String { return Market(rawValue: market)?.label ?? market }
    var directionLabel: String { return TradeDirection(rawValue: direction)?.label ?? direction }

    /// 1.21.0 展示用：服务端给了（true）就以服务端为准；字段缺失（旧服务端）
    /// 才用本地兜底。不要在解码处替换 `dayTrade` —— 那会用本地猜测掩盖
    /// 服务端 bug（见 DayTrade.swift 注释）。列表/详情的 T+0 标注一律读这里。
    var isDayTrade: Bool {
        return dayTrade || (symbol.isEmpty ? false : DayTrade.fallback(symbol: symbol, market: market))
    }

    /// Structured form of `plan_snapshot`; nil when the snapshot is empty or is
    /// not the JSON object the server writes (legacy plain text).
    var snapshot: PlanSnapshot? {
        return PlanSnapshot.parse(planSnapshot)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.tjValue(Int.self, .id, 0)
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.name = c.tjValue(String.self, .name, "")
        self.market = c.tjValue(String.self, .market, "stock")
        self.direction = c.tjValue(String.self, .direction, "long")
        self.strategyID = c.tjOptional(Int.self, .strategyID)
        self.strategyName = c.tjValue(String.self, .strategyName, "")
        self.strategyKind = c.tjValue(String.self, .strategyKind, "")
        self.timeframe = c.tjValue(String.self, .timeframe, "")
        self.status = c.tjValue(String.self, .status, "planned")
        self.planEntry = c.tjValue(String.self, .planEntry, "")
        self.planStop = c.tjOptional(Double.self, .planStop)
        self.planTargets = c.tjValue([PlanTarget].self, .planTargets, [])
        self.planSize = c.tjValue(String.self, .planSize, "")
        self.riskPct = c.tjOptional(Double.self, .riskPct)
        // 1.19.0：并行任务新加的字段；服务端没上线时整个 key 缺失 → false。
        self.dayTrade = c.tjValue(Bool.self, .dayTrade, false)
        self.accountSize = c.tjOptional(Double.self, .accountSize)
        self.planBatches = c.tjValue([PlanTarget].self, .planBatches, [])
        self.size = c.tjValue(PlanSize.self, .size, PlanSize.none)

        self.thesis = c.tjValue(String.self, .thesis, "")
        self.invalidation = c.tjValue(String.self, .invalidation, "")
        self.worstCase = c.tjValue(String.self, .worstCase, "")

        self.psychScore = c.tjOptional(Int.self, .psychScore)
        self.mood = c.tjValue([String].self, .mood, [])
        self.psychAnswers = c.tjValue([String: PsychAnswer].self, .psychAnswers, [:])
        self.checklistAnswers = c.tjValue([String: Bool].self, .checklistAnswers, [:])

        self.planSnapshot = c.tjValue(String.self, .planSnapshot, "")
        self.snapshotAt = c.tjOptional(String.self, .snapshotAt)
        self.currentPrice = c.tjOptional(Double.self, .currentPrice)

        self.createdAt = c.tjValue(String.self, .createdAt, "")
        self.plannedAt = c.tjOptional(String.self, .plannedAt)
        self.enteredAt = c.tjOptional(String.self, .enteredAt)
        self.closedAt = c.tjOptional(String.self, .closedAt)

        self.sourceWatchID = c.tjOptional(Int.self, .sourceWatchID)
        self.sourceWatchLogs = c.tjValue([WatchLog].self, .sourceWatchLogs, [])
        self.trades = c.tjValue([Trade].self, .trades, [])
        self.review = c.tjOptional(Review.self, .review)
        self.pnl = c.tjValue(PlanPnL.self, .pnl, PlanPnL.empty)
        self.quote = c.tjOptional(Quote.self, .quote)
    }

    private enum CodingKeys: String, CodingKey {
        case id = "id"
        case symbol = "symbol"
        case name = "name"
        case market = "market"
        case direction = "direction"
        case strategyID = "strategy_id"
        case strategyName = "strategy_name"
        case strategyKind = "strategy_kind"
        case timeframe = "timeframe"
        case status = "status"
        case planEntry = "plan_entry"
        case planStop = "plan_stop"
        case planTargets = "plan_targets"
        case planSize = "plan_size"
        case riskPct = "risk_pct"
        case dayTrade = "day_trade"
        case accountSize = "account_size"
        case planBatches = "plan_batches"
        case size = "size"
        case thesis = "thesis"
        case invalidation = "invalidation"
        case worstCase = "worst_case"
        case psychScore = "psych_score"
        case mood = "mood"
        case psychAnswers = "psych_answers"
        case checklistAnswers = "checklist_answers"
        case planSnapshot = "plan_snapshot"
        case snapshotAt = "snapshot_at"
        case currentPrice = "current_price"
        case createdAt = "created_at"
        case plannedAt = "planned_at"
        case enteredAt = "entered_at"
        case closedAt = "closed_at"
        case sourceWatchID = "source_watch_id"
        case sourceWatchLogs = "source_watch_logs"
        case trades = "trades"
        case review = "review"
        case pnl = "pnl"
        case quote = "quote"
    }
}

struct PsychAnswer: Codable, Equatable {
    var checked: Bool
    var note: String

    init(checked: Bool, note: String) {
        self.checked = checked
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.checked = c.tjValue(Bool.self, .checked, false)
        self.note = c.tjValue(String.self, .note, "")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(checked, forKey: .checked)
        try c.encode(note, forKey: .note)
    }

    private enum CodingKeys: String, CodingKey {
        case checked = "checked"
        case note = "note"
    }
}

// MARK: - Snapshot

/// Structured view of the frozen plan. The server stores `plan_snapshot` as a
/// JSON object, so it can be rendered field by field; legacy plain-text
/// snapshots fall back to `raw`.
struct PlanSnapshot: Equatable {
    var symbol: String
    var name: String
    var market: String
    var direction: String
    var strategyID: Int?
    var strategyName: String
    var timeframe: String
    var planEntry: String
    var planStop: Double?
    var planTargets: [PlanTarget]
    var planSize: String
    var riskPct: Double?
    var thesis: String
    var invalidation: String
    var worstCase: String
    var psychScore: Int?
    var mood: [String]
    var psychAnswers: [String: PsychAnswer]
    var checklistAnswers: [String: Bool]
    var plannedAt: String?
    var lockedAt: String?
    var raw: String

    var directionLabel: String { return TradeDirection(rawValue: direction)?.label ?? direction }
    var marketLabel: String { return Market(rawValue: market)?.label ?? market }

    static func parse(_ text: String) -> PlanSnapshot? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return nil
        }
        guard let data = trimmed.data(using: .utf8) else {
            return nil
        }
        guard let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let dict = object as? [String: Any] else {
            return nil
        }

        func str(_ key: String) -> String {
            return (dict[key] as? String) ?? ""
        }
        func num(_ key: String) -> Double? {
            if let n = dict[key] as? NSNumber { return n.doubleValue }
            if let s = dict[key] as? String { return Double(s) }
            return nil
        }
        func int(_ key: String) -> Int? {
            if let n = dict[key] as? NSNumber { return n.intValue }
            return nil
        }
        func strings(_ key: String) -> [String] {
            return (dict[key] as? [String]) ?? []
        }

        var targets: [PlanTarget] = []
        if let list = dict["plan_targets"] as? [[String: Any]] {
            for item in list {
                let price = (item["price"] as? NSNumber)?.doubleValue ?? 0
                let ratio = (item["ratio"] as? NSNumber)?.doubleValue ?? 0
                let note = (item["note"] as? String) ?? ""
                targets.append(PlanTarget(price: price, ratio: ratio, note: note))
            }
        }

        var answers: [String: PsychAnswer] = [:]
        if let map = dict["psych_answers"] as? [String: Any] {
            for (key, value) in map {
                guard let item = value as? [String: Any] else { continue }
                let checked = (item["checked"] as? NSNumber)?.boolValue ?? (item["checked"] as? Bool) ?? false
                let note = (item["note"] as? String) ?? ""
                answers[key] = PsychAnswer(checked: checked, note: note)
            }
        }

        var checklist: [String: Bool] = [:]
        if let map = dict["checklist_answers"] as? [String: Any] {
            for (key, value) in map {
                if let n = value as? NSNumber {
                    checklist[key] = n.boolValue
                } else if let b = value as? Bool {
                    checklist[key] = b
                }
            }
        }

        return PlanSnapshot(symbol: str("symbol"), name: str("name"),
                            market: str("market"), direction: str("direction"),
                            strategyID: int("strategy_id"), strategyName: str("strategy_name"),
                            timeframe: str("timeframe"), planEntry: str("plan_entry"),
                            planStop: num("plan_stop"), planTargets: targets,
                            planSize: str("plan_size"), riskPct: num("risk_pct"),
                            thesis: str("thesis"), invalidation: str("invalidation"),
                            worstCase: str("worst_case"), psychScore: int("psych_score"),
                            mood: strings("mood"), psychAnswers: answers,
                            checklistAnswers: checklist,
                            plannedAt: dict["planned_at"] as? String,
                            lockedAt: dict["locked_at"] as? String,
                            raw: trimmed)
    }
}

// MARK: - Request bodies

/// Create body for `POST /plans` and `POST /watches/{id}/convert`.
/// Note the deliberate absence of `plan_snapshot` / `snapshot_at` / `pnl`.
struct PlanBody: Encodable {
    var symbol: String
    var name: String
    var market: String
    var direction: String
    var strategyID: Int?
    var timeframe: String
    var planEntry: String
    var planStop: Double?
    var planTargets: [PlanTarget]
    var planSize: String
    var riskPct: Double?
    var accountSize: Double?
    var planBatches: [PlanTarget]
    /// 1.19.0：T+0（当天可平）。`Bool?`：nil 不发，服务端当作「别动这一列」。
    var dayTrade: Bool?
    var thesis: String
    var invalidation: String
    var worstCase: String
    var psychScore: Int?
    var mood: [String]
    var psychAnswers: [String: PsychAnswer]
    var checklistAnswers: [String: Bool]

    init(plan: Plan) {
        self.symbol = plan.symbol
        self.name = plan.name
        self.market = plan.market
        self.direction = plan.direction
        self.strategyID = plan.strategyID
        self.timeframe = plan.timeframe
        self.planEntry = plan.planEntry
        self.planStop = plan.planStop
        self.planTargets = plan.planTargets
        self.planSize = plan.planSize
        self.riskPct = plan.riskPct
        self.accountSize = plan.accountSize
        self.dayTrade = plan.dayTrade
        // Only the user's inputs travel back: the server recomputes qty/amount.
        self.planBatches = plan.planBatches.map { PlanTarget(price: $0.price, ratio: $0.ratio, note: $0.note) }
        self.thesis = plan.thesis
        self.invalidation = plan.invalidation
        self.worstCase = plan.worstCase
        self.psychScore = plan.psychScore
        self.mood = plan.mood
        self.psychAnswers = plan.psychAnswers
        self.checklistAnswers = plan.checklistAnswers
    }

    init(symbol: String, name: String, market: String, direction: String,
         strategyID: Int?, timeframe: String, planEntry: String, planStop: Double?,
         planTargets: [PlanTarget], planSize: String, riskPct: Double?,
         accountSize: Double?, planBatches: [PlanTarget], dayTrade: Bool?,
         thesis: String, invalidation: String, worstCase: String, psychScore: Int?,
         mood: [String], psychAnswers: [String: PsychAnswer], checklistAnswers: [String: Bool]) {
        self.symbol = symbol
        self.name = name
        self.market = market
        self.direction = direction
        self.strategyID = strategyID
        self.timeframe = timeframe
        self.planEntry = planEntry
        self.planStop = planStop
        self.planTargets = planTargets
        self.planSize = planSize
        self.riskPct = riskPct
        self.accountSize = accountSize
        self.planBatches = planBatches
        self.dayTrade = dayTrade
        self.thesis = thesis
        self.invalidation = invalidation
        self.worstCase = worstCase
        self.psychScore = psychScore
        self.mood = mood
        self.psychAnswers = psychAnswers
        self.checklistAnswers = checklistAnswers
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(symbol, forKey: .symbol)
        try c.encode(name, forKey: .name)
        try c.encode(market, forKey: .market)
        try c.encode(direction, forKey: .direction)
        if let strategyID = strategyID {
            try c.encode(strategyID, forKey: .strategyID)
        } else {
            try c.encodeNil(forKey: .strategyID)
        }
        try c.encode(timeframe, forKey: .timeframe)
        try c.encode(planEntry, forKey: .planEntry)
        if let planStop = planStop {
            try c.encode(planStop, forKey: .planStop)
        } else {
            try c.encodeNil(forKey: .planStop)
        }
        try c.encode(planTargets, forKey: .planTargets)
        try c.encode(planSize, forKey: .planSize)
        if let riskPct = riskPct {
            try c.encode(riskPct, forKey: .riskPct)
        } else {
            try c.encodeNil(forKey: .riskPct)
        }
        // nil capital is meaningful: it says "size this plan on no capital
        // number", which is what the user asked for by leaving it blank.
        if let accountSize = accountSize {
            try c.encode(accountSize, forKey: .accountSize)
        } else {
            try c.encodeNil(forKey: .accountSize)
        }
        try c.encode(planBatches, forKey: .planBatches)
        // 1.19.0：nil 就不发（同 WatchBody 的 dayTrade）。新建计划时
        // 表单总会给一个值；这条 nil 分支只是给「以后只改一部分」留的余地。
        if let dayTrade = dayTrade {
            try c.encode(dayTrade, forKey: .dayTrade)
        }
        try c.encode(thesis, forKey: .thesis)
        try c.encode(invalidation, forKey: .invalidation)
        try c.encode(worstCase, forKey: .worstCase)
        if let psychScore = psychScore {
            try c.encode(psychScore, forKey: .psychScore)
        } else {
            try c.encodeNil(forKey: .psychScore)
        }
        try c.encode(mood, forKey: .mood)
        try c.encode(psychAnswers, forKey: .psychAnswers)
        try c.encode(checklistAnswers, forKey: .checklistAnswers)
    }

    private enum CodingKeys: String, CodingKey {
        case symbol = "symbol"
        case name = "name"
        case market = "market"
        case direction = "direction"
        case strategyID = "strategy_id"
        case timeframe = "timeframe"
        case planEntry = "plan_entry"
        case planStop = "plan_stop"
        case planTargets = "plan_targets"
        case planSize = "plan_size"
        case riskPct = "risk_pct"
        case dayTrade = "day_trade"
        case accountSize = "account_size"
        case planBatches = "plan_batches"
        case thesis = "thesis"
        case invalidation = "invalidation"
        case worstCase = "worst_case"
        case psychScore = "psych_score"
        case mood = "mood"
        case psychAnswers = "psych_answers"
        case checklistAnswers = "checklist_answers"
    }
}

/// `PATCH /plans/{id}`. On a locked plan only the note fields are filled in;
/// the trade-logic fields are left untouched by the caller and omitted here.
struct PlanPatchBody: Encodable {
    var symbol: String?
    var name: String?
    var market: String?
    var direction: String?
    var strategyID: Int?
    var timeframe: String?
    var planEntry: String?
    var planStop: Double?
    var planTargets: [PlanTarget]?
    var planSize: String?
    var riskPct: Double?
    var accountSize: Double?
    var planBatches: [PlanTarget]?
    /// 1.19.0：T+0（当天可平）。`Bool?`：nil 不发，同 PATCH 的其它可选字段。
    var dayTrade: Bool?
    var thesis: String
    var invalidation: String
    var worstCase: String
    var psychScore: Int?
    var mood: [String]
    var psychAnswers: [String: PsychAnswer]
    var checklistAnswers: [String: Bool]

    func encode(to encoder: Encoder) throws {
        // The server treats a missing pointer as "leave the column alone" and
        // cannot clear a column through PATCH at all, so a nil optional is
        // simply omitted here. The edit screen therefore never sends an empty
        // stop/target list as a way to erase data.
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let v = symbol { try c.encode(v, forKey: .symbol) }
        if let v = name { try c.encode(v, forKey: .name) }
        if let v = market { try c.encode(v, forKey: .market) }
        if let v = direction { try c.encode(v, forKey: .direction) }
        if let v = strategyID { try c.encode(v, forKey: .strategyID) }
        if let v = timeframe { try c.encode(v, forKey: .timeframe) }
        if let v = planEntry { try c.encode(v, forKey: .planEntry) }
        if let v = planStop { try c.encode(v, forKey: .planStop) }
        if let v = planTargets { try c.encode(v, forKey: .planTargets) }
        if let v = planSize { try c.encode(v, forKey: .planSize) }
        if let v = riskPct { try c.encode(v, forKey: .riskPct) }
        if let v = accountSize { try c.encode(v, forKey: .accountSize) }
        if let v = planBatches { try c.encode(v, forKey: .planBatches) }
        if let v = dayTrade { try c.encode(v, forKey: .dayTrade) }
        try c.encode(thesis, forKey: .thesis)
        try c.encode(invalidation, forKey: .invalidation)
        try c.encode(worstCase, forKey: .worstCase)
        if let v = psychScore { try c.encode(v, forKey: .psychScore) }
        try c.encode(mood, forKey: .mood)
        try c.encode(psychAnswers, forKey: .psychAnswers)
        try c.encode(checklistAnswers, forKey: .checklistAnswers)
    }

    private enum CodingKeys: String, CodingKey {
        case symbol = "symbol"
        case name = "name"
        case market = "market"
        case direction = "direction"
        case strategyID = "strategy_id"
        case timeframe = "timeframe"
        case planEntry = "plan_entry"
        case planStop = "plan_stop"
        case planTargets = "plan_targets"
        case planSize = "plan_size"
        case riskPct = "risk_pct"
        case dayTrade = "day_trade"
        case accountSize = "account_size"
        case planBatches = "plan_batches"
        case thesis = "thesis"
        case invalidation = "invalidation"
        case worstCase = "worst_case"
        case psychScore = "psych_score"
        case mood = "mood"
        case psychAnswers = "psych_answers"
        case checklistAnswers = "checklist_answers"
    }
}

struct TradeBody: Encodable {
    var side: String
    var qty: Double
    var price: Double
    var fee: Double
    var tradedAt: String
    var note: String

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(side, forKey: .side)
        try c.encode(qty, forKey: .qty)
        try c.encode(price, forKey: .price)
        try c.encode(fee, forKey: .fee)
        try c.encode(tradedAt, forKey: .tradedAt)
        try c.encode(note, forKey: .note)
    }

    private enum CodingKeys: String, CodingKey {
        case side = "side"
        case qty = "qty"
        case price = "price"
        case fee = "fee"
        case tradedAt = "traded_at"
        case note = "note"
    }
}

struct ReviewBody: Encodable {
    var result: String
    var deviationTags: [String]
    var executionNote: String
    var psychNote: String
    var lesson: String
    var followedPlan: Bool?

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(result, forKey: .result)
        try c.encode(deviationTags, forKey: .deviationTags)
        try c.encode(executionNote, forKey: .executionNote)
        try c.encode(psychNote, forKey: .psychNote)
        try c.encode(lesson, forKey: .lesson)
        if let followedPlan = followedPlan {
            try c.encode(followedPlan, forKey: .followedPlan)
        } else {
            try c.encodeNil(forKey: .followedPlan)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case result = "result"
        case deviationTags = "deviation_tags"
        case executionNote = "execution_note"
        case psychNote = "psych_note"
        case lesson = "lesson"
        case followedPlan = "followed_plan"
    }
}

struct StatusBody: Encodable {
    var status: String

    private enum CodingKeys: String, CodingKey {
        case status = "status"
    }
}
