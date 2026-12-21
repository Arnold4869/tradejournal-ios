import Foundation

// MARK: - 档案柜（GET /api/v1/dossiers）
//
// 一份档案 = 同一 symbol 下所有 plan 的聚合。服务端没有 round 实体：
// 一个 plan 行就是一次交易周期，轮次号由服务端 seq 给出，客户端不数。

struct DossierListItem: Decodable, Identifiable {
    var symbol: String
    var name: String
    var market: String
    var dayTrade: Bool
    var rounds: Int
    var totalPnl: Double?
    var avgR: Double?
    var lastActivityAt: String?
    var active: Bool

    var id: String { return symbol }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.name = c.tjValue(String.self, .name, "")
        self.market = c.tjValue(String.self, .market, "")
        self.dayTrade = c.tjValue(Bool.self, .dayTrade, false)
        self.rounds = c.tjValue(Int.self, .rounds, 0)
        self.totalPnl = c.tjOptional(Double.self, .totalPnl)
        self.avgR = c.tjOptional(Double.self, .avgR)
        self.lastActivityAt = c.tjOptional(String.self, .lastActivityAt)
        self.active = c.tjValue(Bool.self, .active, false)
    }

    private enum CodingKeys: String, CodingKey {
        case symbol, name, market, rounds, active
        case dayTrade = "day_trade"
        case totalPnl = "total_pnl"
        case avgR = "avg_r"
        case lastActivityAt = "last_activity_at"
    }
}

struct DossierListResponse: Decodable {
    var total: Int
    var page: Int
    var pageSize: Int
    var items: [DossierListItem]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.total = c.tjValue(Int.self, .total, 0)
        self.page = c.tjValue(Int.self, .page, 1)
        self.pageSize = c.tjValue(Int.self, .pageSize, 10)
        self.items = c.tjValue([DossierListItem].self, .items, [])
    }

    private enum CodingKeys: String, CodingKey {
        case total, page, items
        case pageSize = "page_size"
    }
}

// MARK: - 轮次（GET /api/v1/dossiers/{symbol}/rounds）

struct DossierRound: Decodable, Identifiable {
    /// 服务端给的序号。客户端绝不自己数。
    var seq: Int
    var planID: Int
    var status: String
    var entryAt: String?
    var closeAt: String?
    var holdingDays: Int?
    /// 未平仓且无行情时可能是 null —— 显示「—」，不当 0。
    var pnl: Double?
    var r: Double?
    var qty: Double?
    var notional: Double?
    var stop: Double?
    var riskAmount: Double?

    var id: Int { return seq }

    /// 当前轮次只有 close_at 为空才算「进行中」。
    var isOpen: Bool {
        guard let closeAt = closeAt, !closeAt.isEmpty else { return true }
        return false
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.seq = c.tjValue(Int.self, .seq, 0)
        self.planID = c.tjValue(Int.self, .planID, 0)
        self.status = c.tjValue(String.self, .status, "")
        self.entryAt = c.tjOptional(String.self, .entryAt)
        self.closeAt = c.tjOptional(String.self, .closeAt)
        self.holdingDays = c.tjOptional(Int.self, .holdingDays)
        self.pnl = c.tjOptional(Double.self, .pnl)
        self.r = c.tjOptional(Double.self, .r)
        self.qty = c.tjOptional(Double.self, .qty)
        self.notional = c.tjOptional(Double.self, .notional)
        self.stop = c.tjOptional(Double.self, .stop)
        self.riskAmount = c.tjOptional(Double.self, .riskAmount)
    }

    private enum CodingKeys: String, CodingKey {
        case seq, status, pnl, r, qty, notional, stop
        case planID = "plan_id"
        case entryAt = "entry_at"
        case closeAt = "close_at"
        case holdingDays = "holding_days"
        case riskAmount = "risk_amount"
    }
}

struct DossierRoundsResponse: Decodable {
    var symbol: String
    var name: String
    var market: String
    var total: Int
    var page: Int
    var pageSize: Int
    var current: DossierRound?
    var history: [DossierRound]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.name = c.tjValue(String.self, .name, "")
        self.market = c.tjValue(String.self, .market, "")
        self.total = c.tjValue(Int.self, .total, 0)
        self.page = c.tjValue(Int.self, .page, 1)
        self.pageSize = c.tjValue(Int.self, .pageSize, 10)
        self.current = c.tjOptional(DossierRound.self, .current)
        self.history = c.tjValue([DossierRound].self, .history, [])
    }

    private enum CodingKeys: String, CodingKey {
        case symbol, name, market, total, page, current, history
        case pageSize = "page_size"
    }
}

// MARK: - 六栏（GET /api/v1/dossiers/{symbol}/columns）
//
// 六栏 key 永远存在。空栏服务端给空数组或 null，客户端据此渲染「—」。

enum ColumnKey: String, CaseIterable, Identifiable {
    case thesis, entry, adds, observe, close, review

    var id: String { return rawValue }

    var index: String {
        switch self {
        case .thesis: return "01"
        case .entry: return "02"
        case .adds: return "03"
        case .observe: return "04"
        case .close: return "05"
        case .review: return "06"
        }
    }

    var title: String {
        switch self {
        case .thesis: return "立项"
        case .entry: return "建仓"
        case .adds: return "加减仓"
        case .observe: return "观察"
        case .close: return "平仓"
        case .review: return "复盘"
        }
    }
}

struct DossierTrade: Decodable {
    var seq: Int
    var side: String
    var qty: Double?
    var price: Double?
    var notional: Double?
    var at: String?
    var note: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.seq = c.tjValue(Int.self, .seq, 0)
        self.side = c.tjValue(String.self, .side, "")
        self.qty = c.tjOptional(Double.self, .qty)
        self.price = c.tjOptional(Double.self, .price)
        self.notional = c.tjOptional(Double.self, .notional)
        self.at = c.tjOptional(String.self, .at)
        self.note = c.tjOptional(String.self, .note)
    }

    private enum CodingKeys: String, CodingKey {
        case seq, side, qty, price, notional, at, note
    }
}

struct DossierObserveLog: Decodable {
    var at: String?
    var price: Double?
    var note: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.at = c.tjOptional(String.self, .at)
        self.price = c.tjOptional(Double.self, .price)
        self.note = c.tjOptional(String.self, .note)
    }

    private enum CodingKeys: String, CodingKey {
        case at, price, note
    }
}

struct ThesisColumn: Decodable {
    var planID: Int
    var text: String
    var invalidation: String
    var snapshot: String
    var snapshotAt: String?

    init() {
        self.planID = 0
        self.text = ""
        self.invalidation = ""
        self.snapshot = ""
        self.snapshotAt = nil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.planID = c.tjValue(Int.self, .planID, 0)
        self.text = c.tjValue(String.self, .text, "")
        self.invalidation = c.tjValue(String.self, .invalidation, "")
        self.snapshot = c.tjValue(String.self, .snapshot, "")
        self.snapshotAt = c.tjOptional(String.self, .snapshotAt)
    }

    private enum CodingKeys: String, CodingKey {
        case text, invalidation, snapshot
        case planID = "plan_id"
        case snapshotAt = "snapshot_at"
    }
}

struct EntryColumn: Decodable {
    var trades: [DossierTrade]

    init() { self.trades = [] }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.trades = c.tjValue([DossierTrade].self, .trades, [])
    }

    private enum CodingKeys: String, CodingKey { case trades }
}

struct AddsColumn: Decodable {
    var batches: [DossierTrade]
    var totalQty: Double?
    var avgPrice: Double?

    init() {
        self.batches = []
        self.totalQty = nil
        self.avgPrice = nil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.batches = c.tjValue([DossierTrade].self, .batches, [])
        self.totalQty = c.tjOptional(Double.self, .totalQty)
        self.avgPrice = c.tjOptional(Double.self, .avgPrice)
    }

    private enum CodingKeys: String, CodingKey {
        case batches
        case totalQty = "total_qty"
        case avgPrice = "avg_price"
    }
}

struct ObserveColumn: Decodable {
    var logs: [DossierObserveLog]
    var count: Int

    init() {
        self.logs = []
        self.count = 0
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.logs = c.tjValue([DossierObserveLog].self, .logs, [])
        self.count = c.tjValue(Int.self, .count, self.logs.count)
    }

    private enum CodingKeys: String, CodingKey { case logs, count }
}

struct CloseColumn: Decodable {
    var closedAt: String?
    var trades: [DossierTrade]
    var realized: Double?

    init() {
        self.closedAt = nil
        self.trades = []
        self.realized = nil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.closedAt = c.tjOptional(String.self, .closedAt)
        self.trades = c.tjValue([DossierTrade].self, .trades, [])
        self.realized = c.tjOptional(Double.self, .realized)
    }

    private enum CodingKeys: String, CodingKey {
        case trades, realized
        case closedAt = "closed_at"
    }
}

struct ReviewColumn: Decodable {
    var lesson: String
    var executionNote: String
    var psychNote: String
    /// 无复盘数据时是 null —— 显示「—」，不是 0.00R。
    var rMultiple: Double?

    init() {
        self.lesson = ""
        self.executionNote = ""
        self.psychNote = ""
        self.rMultiple = nil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.lesson = c.tjValue(String.self, .lesson, "")
        self.executionNote = c.tjValue(String.self, .executionNote, "")
        self.psychNote = c.tjValue(String.self, .psychNote, "")
        self.rMultiple = c.tjOptional(Double.self, .rMultiple)
    }

    private enum CodingKeys: String, CodingKey {
        case lesson
        case executionNote = "execution_note"
        case psychNote = "psych_note"
        case rMultiple = "r_multiple"
    }
}

// MARK: - 六栏接口的响应外壳（GET /api/v1/dossiers/{symbol}/columns）
//
// 服务端返回 { symbol, name, market, day_trade, current_round, columns:{…} }：
// 顶层带标的元信息与当前轮次，六栏内容在 columns 里。DossierColumns 只装
// 六栏本身（渲染层直接吃它），元信息由这个外壳承载。

struct DossierColumnsResponse: Decodable {
    var symbol: String
    var name: String
    var market: String
    var dayTrade: Bool
    var currentRound: DossierRound?
    var columns: DossierColumns

    init() {
        self.symbol = ""
        self.name = ""
        self.market = ""
        self.dayTrade = false
        self.currentRound = nil
        self.columns = DossierColumns()
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.name = c.tjValue(String.self, .name, "")
        self.market = c.tjValue(String.self, .market, "")
        self.dayTrade = c.tjValue(Bool.self, .dayTrade, false)
        self.currentRound = c.tjOptional(DossierRound.self, .currentRound)
        self.columns = c.tjValue(DossierColumns.self, .columns, DossierColumns())
    }

    private enum CodingKeys: String, CodingKey {
        case symbol, name, market, columns
        case dayTrade = "day_trade"
        case currentRound = "current_round"
    }
}

struct DossierColumns: Decodable {
    var thesis: ThesisColumn
    var entry: EntryColumn
    var adds: AddsColumn
    var observe: ObserveColumn
    var close: CloseColumn
    var review: ReviewColumn

    init() {
        self.thesis = ThesisColumn()
        self.entry = EntryColumn()
        self.adds = AddsColumn()
        self.observe = ObserveColumn()
        self.close = CloseColumn()
        self.review = ReviewColumn()
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.thesis = c.tjValue(ThesisColumn.self, .thesis, ThesisColumn())
        self.entry = c.tjValue(EntryColumn.self, .entry, EntryColumn())
        self.adds = c.tjValue(AddsColumn.self, .adds, AddsColumn())
        self.observe = c.tjValue(ObserveColumn.self, .observe, ObserveColumn())
        self.close = c.tjValue(CloseColumn.self, .close, CloseColumn())
        self.review = c.tjValue(ReviewColumn.self, .review, ReviewColumn())
    }

    private enum CodingKeys: String, CodingKey {
        case thesis, entry, adds, observe, close, review
    }

    /// 某栏的条目数，决定「空 / 单条 / 多条展开」。
    func itemCount(_ key: ColumnKey) -> Int {
        switch key {
        case .thesis: return thesis.text.isEmpty ? 0 : 1
        case .entry: return entry.trades.count
        case .adds: return adds.batches.count
        case .observe: return observe.logs.count
        case .close: return close.trades.count == 0 && close.realized == nil ? 0 : max(1, close.trades.count)
        case .review:
            let has = !review.lesson.isEmpty || !review.executionNote.isEmpty
                || !review.psychNote.isEmpty || review.rMultiple != nil
            return has ? 1 : 0
        }
    }

    /// 把成交/日志统一成栏目明细行（用于分页接口与展开页共用一套渲染）。
    func items(for key: ColumnKey) -> [ColumnItem] {
        switch key {
        case .thesis:
            if thesis.text.isEmpty { return [] }
            return [ColumnItem(at: thesis.snapshotAt, note: thesis.text)]
        case .entry:
            return entry.trades.map { ColumnItem(trade: $0) }
        case .adds:
            return adds.batches.map { ColumnItem(trade: $0) }
        case .observe:
            return observe.logs.map { ColumnItem(log: $0) }
        case .close:
            return close.trades.map { ColumnItem(trade: $0) }
        case .review:
            let text = [review.executionNote, review.psychNote, review.lesson]
                .filter { !$0.isEmpty }.joined(separator: " · ")
            if text.isEmpty && review.rMultiple == nil { return [] }
            return [ColumnItem(note: text, r: review.rMultiple)]
        }
    }
}

// MARK: - 栏目分页（GET /api/v1/dossiers/{symbol}/columns/{name}）

/// 成交与观察日志共用的明细行：一个超集 Codable，字段名与契约一致。
/// 所有成员都是 Decodable-only 或基础类型，不触发「Codable 嵌套 Decodable」的坑。
struct ColumnItem: Decodable, Identifiable {
    var seq: Int?
    var side: String?
    var qty: Double?
    var price: Double?
    var notional: Double?
    var at: String?
    var note: String?
    var r: Double?

    init(seq: Int? = nil, side: String? = nil, qty: Double? = nil, price: Double? = nil,
         notional: Double? = nil, at: String? = nil, note: String? = nil, r: Double? = nil) {
        self.seq = seq
        self.side = side
        self.qty = qty
        self.price = price
        self.notional = notional
        self.at = at
        self.note = note
        self.r = r
    }

    init(trade: DossierTrade) {
        self.seq = trade.seq
        self.side = trade.side
        self.qty = trade.qty
        self.price = trade.price
        self.notional = trade.notional
        self.at = trade.at
        self.note = trade.note
        self.r = nil
    }

    init(log: DossierObserveLog) {
        self.seq = nil
        self.side = nil
        self.qty = nil
        self.price = log.price
        self.notional = nil
        self.at = log.at
        self.note = log.note
        self.r = nil
    }

    var id: String {
        return "\(seq.map(String.init) ?? "0")|\(at ?? "")|\(note ?? "")"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.seq = c.tjOptional(Int.self, .seq)
        self.side = c.tjOptional(String.self, .side)
        self.qty = c.tjOptional(Double.self, .qty)
        self.price = c.tjOptional(Double.self, .price)
        self.notional = c.tjOptional(Double.self, .notional)
        self.at = c.tjOptional(String.self, .at)
        self.note = c.tjOptional(String.self, .note)
        self.r = c.tjOptional(Double.self, .r)
    }

    private enum CodingKeys: String, CodingKey {
        case seq, side, qty, price, notional, at, note, r
    }
}

struct ColumnItemsResponse: Decodable {
    var name: String
    var total: Int
    var page: Int
    var pageSize: Int
    var items: [ColumnItem]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = c.tjValue(String.self, .name, "")
        self.total = c.tjValue(Int.self, .total, 0)
        self.page = c.tjValue(Int.self, .page, 1)
        self.pageSize = c.tjValue(Int.self, .pageSize, 50)
        self.items = c.tjValue([ColumnItem].self, .items, [])
    }

    private enum CodingKeys: String, CodingKey {
        case name, total, page, items
        case pageSize = "page_size"
    }
}
