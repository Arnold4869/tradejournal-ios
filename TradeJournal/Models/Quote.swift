import Foundation

/// A live market snapshot for one symbol, as returned by the journal server.
///
/// The server is the only thing that talks to the price feed, so the app never
/// invents a number: every field here is either a value the server resolved or
/// nil. `hasPrice` is the single gate every view checks before rendering a
/// price, which keeps "no data" rendering as an em dash instead of a zero.
struct Quote: Codable, Equatable {
    /// Source-native code, e.g. sh600519 / nf_RB2701 / hk00700 / gb_aapl.
    var symbol: String
    /// Display name from the feed ("XD贵州茅"); may differ from the plan's name.
    var name: String
    var last: Double?
    var prevClose: Double?
    var open: Double?
    var high: Double?
    var low: Double?
    var change: Double?
    var changePct: Double?
    /// Feed timestamp, already formatted by the server (not ISO 8601).
    var quoteTime: String
    /// "sina" or "tencent" — shown in the small print so the source is never
    /// presented as gospel.
    var source: String
    var market: String
    var currency: String
    var fetchedAt: String?

    /// True only when the feed really produced a last price.
    var hasPrice: Bool {
        guard let last = last, last.isFinite, last > 0 else { return false }
        return true
    }

    /// Up / down / flat for colouring. Derived from the price itself so a stale
    /// change field can never paint the wrong colour.
    var isUp: Bool {
        if let change = change, change.isFinite { return change > 0 }
        guard let last = last, let prev = prevClose, prev > 0 else { return false }
        return last > prev
    }

    var isDown: Bool {
        if let change = change, change.isFinite { return change < 0 }
        guard let last = last, let prev = prevClose, prev > 0 else { return false }
        return last < prev
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.name = c.tjValue(String.self, .name, "")
        self.last = c.tjOptional(Double.self, .last)
        self.prevClose = c.tjOptional(Double.self, .prevClose)
        self.open = c.tjOptional(Double.self, .open)
        self.high = c.tjOptional(Double.self, .high)
        self.low = c.tjOptional(Double.self, .low)
        self.change = c.tjOptional(Double.self, .change)
        self.changePct = c.tjOptional(Double.self, .changePct)
        self.quoteTime = c.tjValue(String.self, .quoteTime, "")
        self.source = c.tjValue(String.self, .source, "")
        self.market = c.tjValue(String.self, .market, "")
        self.currency = c.tjValue(String.self, .currency, "")
        self.fetchedAt = c.tjOptional(String.self, .fetchedAt)
    }

    private enum CodingKeys: String, CodingKey {
        case symbol = "symbol"
        case name = "name"
        case last = "last"
        case prevClose = "prev_close"
        case open = "open"
        case high = "high"
        case low = "low"
        case change = "change"
        case changePct = "change_pct"
        case quoteTime = "quote_time"
        case source = "source"
        case market = "market"
        case currency = "currency"
        case fetchedAt = "fetched_at"
    }
}

/// One row from the symbol picker (`GET /api/v1/quote/search`).
struct SymbolHit: Codable, Identifiable, Equatable {
    var symbol: String
    var name: String
    var market: String
    var exchange: String

    var id: String { return market + "|" + symbol }

    /// Short venue tag for the picker row ("SH", "HKEX", "期货").
    var venueLabel: String {
        if !exchange.isEmpty { return exchange }
        return Market(rawValue: market)?.label ?? market
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.name = c.tjValue(String.self, .name, "")
        self.market = c.tjValue(String.self, .market, "stock")
        self.exchange = c.tjValue(String.self, .exchange, "")
    }

    private enum CodingKeys: String, CodingKey {
        case symbol = "symbol"
        case name = "name"
        case market = "market"
        case exchange = "exchange"
    }
}

struct SymbolSearchResponse: Decodable {
    var results: [SymbolHit]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.results = c.tjValue([SymbolHit].self, .results, [])
    }

    private enum CodingKeys: String, CodingKey {
        case results = "results"
    }
}
