import Foundation

/// 持仓账户（1.19.0 新模块）。
///
/// `GET /api/v1/account/trades` 按契约返回**裸数组** `[AccountFill]`，
/// 没有 `{"fills": [...]}` 这一层壳——所以这里也没有 ListResponse，
/// `APIClient.accountFills()` 直接解 `[AccountFill]`。
///
/// 服务端契约见任务书第 11 项：
/// `GET /api/v1/account` 返回整个账户，`POST/PATCH/DELETE /account/trades/{id}`
/// 返回重算后的账户。App 只读、只转发，不自己算任何数字——
/// 市值、盈亏、权重全是服务端算好的，两端各算一遍一定漂移（v1.12.0 的老规矩）。
///
/// **缺字段必须能跑**：服务端还在 0.12.x 时这些端点整个不存在（404），
/// App 端 `AccountView` 会显示「服务端还没有持仓功能」而不是崩；
/// 字段级容错（`tjValue` / `tjOptional`）是为了**服务端上线后加字段**的
/// 兼容：新字段缺失给默认值，老 App 拿到新响应也不崩。

// MARK: - 账户

struct Account: Decodable {
    var initialCapital: Double
    var cash: Double
    var marketValue: Double
    var totalAssets: Double
    var realized: Double
    var unrealized: Double
    var totalPnL: Double
    /// nil = 没有本金（分母为 0），界面不显示收益率，绝不自己算。
    var pnlPct: Double?
    /// 1.22.0：当日盈亏（全部持仓的当日浮动合计）。
    ///
    /// 服务端 0.15.0 才下发（`day_pnl`），无行情为 JSON null。
    /// **解码必须给 nil 不给 0**：旧服务端压根没有这个字段，给 0
    /// 会在概览卡画出「今日 +0.00」——那是假数字。
    var dayPnL: Double?
    /// 几只持仓拿不到行情：>0 时市值/盈亏都不含它们，界面要写出来，
    /// 不能让用户以为是「全部持仓」。
    var pricesMissing: Int
    var holdings: [Holding]
    /// 服务端写好的提示（例如「2 只无行情」），空串 = 没有。
    var quoteNote: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.initialCapital = c.tjValue(Double.self, .initialCapital, 0)
        self.cash = c.tjValue(Double.self, .cash, 0)
        self.marketValue = c.tjValue(Double.self, .marketValue, 0)
        self.totalAssets = c.tjValue(Double.self, .totalAssets, 0)
        self.realized = c.tjValue(Double.self, .realized, 0)
        self.unrealized = c.tjValue(Double.self, .unrealized, 0)
        self.totalPnL = c.tjValue(Double.self, .totalPnL, 0)
        self.pnlPct = c.tjOptional(Double.self, .pnlPct)
        self.dayPnL = c.tjOptional(Double.self, .dayPnL)
        self.pricesMissing = c.tjValue(Int.self, .pricesMissing, 0)
        self.holdings = c.tjValue([Holding].self, .holdings, [])
        self.quoteNote = c.tjValue(String.self, .quoteNote, "")
    }

    private enum CodingKeys: String, CodingKey {
        case initialCapital = "initial_capital"
        case cash = "cash"
        case marketValue = "market_value"
        case totalAssets = "total_assets"
        case realized = "realized"
        case unrealized = "unrealized"
        case totalPnL = "total_pnl"
        case pnlPct = "pnl_pct"
        case dayPnL = "day_pnl"
        case pricesMissing = "prices_missing"
        case holdings = "holdings"
        case quoteNote = "quote_note"
    }
}

// MARK: - 持仓

/// 一只持仓标的。`id` 是「代码|市场」：同一个代码可能出现在不同市场
/// （比如 nf_RB2701 和 sh600519 撞码概率低，但 00700 这种纯数字在港股和
/// 基金里真的会撞），用市场当后缀才不串。
struct Holding: Decodable, Identifiable {
    var symbol: String
    var name: String
    var market: String
    var qty: Double
    var avgCost: Double
    /// 无行情时是 **JSON null**（契约），不是 0：0 会被 `TJFormat.price`
    /// 格式化成 "0.00"，用户会以为价格真的是 0。
    var last: Double?
    var marketValue: Double?
    var pnl: Double?
    var pnlPct: Double?
    /// 1.22.0：当日涨跌额 / 当日涨跌百分比。
    ///
    /// 服务端 0.15.0 才下发（`chg` / `chg_pct`），无行情为 JSON null。
    /// **解码走 `tjOptional` 给 nil 不给 0**：旧服务端没有这两个字段，
    /// 给 0 会画出「今日 +0.00%」的假数字；nil 时界面画「—」或不画。
    var chg: Double?
    var chgPct: Double?
    /// 占账户总价值的百分比（服务端算好）。nil = 总市值为 0，无分母。
    var weight: Double?
    var realized: Double
    var dayTrade: Bool
    var quoteNote: String

    var id: String { return symbol + "|" + market }

    /// 标的名缺了就用代码顶上（服务端保证至少有一个）。
    var displayName: String { return name.isEmpty ? symbol : name }

    /// 1.21.0 展示用：同 Plan/Watch —— 服务端 true 优先，字段缺失才本地兜底。
    var isDayTrade: Bool {
        return dayTrade || (symbol.isEmpty ? false : DayTrade.fallback(symbol: symbol, market: market))
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.name = c.tjValue(String.self, .name, "")
        self.market = c.tjValue(String.self, .market, "")
        self.qty = c.tjValue(Double.self, .qty, 0)
        self.avgCost = c.tjValue(Double.self, .avgCost, 0)
        self.last = c.tjOptional(Double.self, .last)
        self.marketValue = c.tjOptional(Double.self, .marketValue)
        self.pnl = c.tjOptional(Double.self, .pnl)
        self.pnlPct = c.tjOptional(Double.self, .pnlPct)
        self.chg = c.tjOptional(Double.self, .chg)
        self.chgPct = c.tjOptional(Double.self, .chgPct)
        self.weight = c.tjOptional(Double.self, .weight)
        self.realized = c.tjValue(Double.self, .realized, 0)
        self.dayTrade = c.tjValue(Bool.self, .dayTrade, false)
        self.quoteNote = c.tjValue(String.self, .quoteNote, "")
    }

    private enum CodingKeys: String, CodingKey {
        case symbol = "symbol"
        case name = "name"
        case market = "market"
        case qty = "qty"
        case avgCost = "avg_cost"
        case last = "last"
        case marketValue = "market_value"
        case pnl = "pnl"
        case pnlPct = "pnl_pct"
        case chg = "chg"
        case chgPct = "chg_pct"
        case weight = "weight"
        case realized = "realized"
        case dayTrade = "day_trade"
        case quoteNote = "quote_note"
    }
}

// MARK: - 成交流水

/// 一笔持仓成交。`side` 是 "buy" / "sell"（服务端词表）。
struct AccountFill: Decodable, Identifiable {
    var id: Int
    var symbol: String
    var name: String
    var market: String
    var side: String
    var qty: Double
    var price: Double
    var fee: Double
    var tradedAt: String
    var note: String
    var dayTrade: Bool
    var createdAt: String

    var sideLabel: String {
        return side == "sell" ? "卖出" : "买入"
    }

    /// 1.21.0 展示用：同 Plan/Watch —— 服务端 true 优先，字段缺失才本地兜底。
    var isDayTrade: Bool {
        return dayTrade || (symbol.isEmpty ? false : DayTrade.fallback(symbol: symbol, market: market))
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.tjValue(Int.self, .id, 0)
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.name = c.tjValue(String.self, .name, "")
        self.market = c.tjValue(String.self, .market, "")
        self.side = c.tjValue(String.self, .side, "buy")
        self.qty = c.tjValue(Double.self, .qty, 0)
        self.price = c.tjValue(Double.self, .price, 0)
        self.fee = c.tjValue(Double.self, .fee, 0)
        self.tradedAt = c.tjValue(String.self, .tradedAt, "")
        self.note = c.tjValue(String.self, .note, "")
        self.dayTrade = c.tjValue(Bool.self, .dayTrade, false)
        self.createdAt = c.tjValue(String.self, .createdAt, "")
    }

    private enum CodingKeys: String, CodingKey {
        case id = "id"
        case symbol = "symbol"
        case name = "name"
        case market = "market"
        case side = "side"
        case qty = "qty"
        case price = "price"
        case fee = "fee"
        case tradedAt = "traded_at"
        case note = "note"
        case dayTrade = "day_trade"
        case createdAt = "created_at"
    }
}

// MARK: - 请求体

/// `PUT /api/v1/account`：改账户本金。
struct AccountCapitalBody: Encodable {
    var initialCapital: Double

    private enum CodingKeys: String, CodingKey {
        case initialCapital = "initial_capital"
    }
}

/// `POST /api/v1/account/trades`：记一笔成交。
///
/// 全部字段**非可选**：成交是结构化记录，没有「缺了就猜 0」的余地
/// （1.3.3 的教训：`parse ?? 0` 会把手滑少打一位变成一笔假数据）。
/// 手续费没有就显式传 0，由调用方的表单保证。
///
/// 1.20.0：`day_trade` 字段从请求体删除——T+0 是标的的固有属性，
/// 不再由用户填写；服务端对缺失的 `day_trade` 解码为 `false`
///（`accountBody.DayTrade` 是非指针 `bool`）。展示用的
/// `AccountFill.dayTrade`（服务端下发）保留在响应模型里。
struct AccountFillBody: Encodable {
    var symbol: String
    var name: String
    var market: String
    var side: String
    var qty: Double
    var price: Double
    var fee: Double
    var tradedAt: String
    var note: String

    private enum CodingKeys: String, CodingKey {
        case symbol = "symbol"
        case name = "name"
        case market = "market"
        case side = "side"
        case qty = "qty"
        case price = "price"
        case fee = "fee"
        case tradedAt = "traded_at"
        case note = "note"
    }
}
