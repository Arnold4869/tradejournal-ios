import Foundation

// MARK: - Errors

enum APIError: LocalizedError {
    case badURL
    case offline(String)
    case server(status: Int, message: String)
    case unauthorized(String)
    case decoding(String)
    case encoding(String)

    var errorDescription: String? {
        switch self {
        case .badURL:
            return "服务器地址不正确"
        case .offline(let message):
            return message
        case .server(_, let message):
            return message
        case .unauthorized(let message):
            return message
        case .decoding(let detail):
            return "数据解析失败：\(detail)"
        case .encoding(let detail):
            return "请求构造失败：\(detail)"
        }
    }

    /// True when the session is gone and the user must sign in again.
    var isUnauthorized: Bool {
        if case .unauthorized = self { return true }
        return false
    }

    /// 2.0.0：并行上线的新端点还没部署时返回 404（部分网关会用 501/503）。
    /// 调用方据此静默隐藏该区块，而不是把页面打成错误页。
    var isUnavailable: Bool {
        if case .server(let status, _) = self {
            return status == 404 || status == 501 || status == 503
        }
        return false
    }
}

struct OkResponse: Decodable {
    var ok: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.ok = c.tjValue(Bool.self, .ok, true)
    }

    private enum CodingKeys: String, CodingKey {
        case ok = "ok"
    }
}

struct LoginResponse: Decodable {
    var token: String
    /// nil for a long-lived API key (the server sends null), a timestamp for a
    /// normal 7-day session.
    var expiresAt: String?
    var longLived: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.token = c.tjValue(String.self, .token, "")
        self.expiresAt = c.tjOptional(String.self, .expiresAt)
        self.longLived = c.tjValue(Bool.self, .longLived, false)
    }

    private enum CodingKeys: String, CodingKey {
        case token = "token"
        case expiresAt = "expires_at"
        case longLived = "long_lived"
    }
}

struct ErrorEnvelope: Decodable {
    var error: String

    private enum CodingKeys: String, CodingKey {
        case error = "error"
    }
}

struct HealthResponse: Decodable {
    var status: String
    var version: String?
}

/// Marker body for endpoints that take no JSON payload but still want a POST.
struct EmptyBody: Encodable {}

/// 标的元信息（服务端 0.14.0）：`GET /api/v1/symbols/{code}/meta?market=fund`。
/// T+0 是标的固有属性，服务端是唯一口径；`reason` 是服务端写好的中文说明，
/// 界面直接用，不自己另编措辞。所有字段缺失时给默认值，解码永不抛错。
struct SymbolMeta: Decodable {
    var symbol: String
    var market: String
    var dayTrade: Bool
    var reason: String

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.market = c.tjValue(String.self, .market, "")
        self.dayTrade = c.tjValue(Bool.self, .dayTrade, false)
        self.reason = c.tjValue(String.self, .reason, "")
    }

    private enum CodingKeys: String, CodingKey {
        case symbol = "symbol"
        case market = "market"
        case dayTrade = "day_trade"
        case reason = "reason"
    }
}

// MARK: - Client

/// All HTTP traffic to the journal server. One instance lives in SessionStore,
/// so the token and base URL are updated in exactly one place.
final class APIClient {
    /// e.g. http://192.168.1.28:4900 (no trailing slash, no /api/v1)
    var baseURL: URL?
    var token: String?

    /// Called whenever the server answers 401, so the app can drop the session.
    var onUnauthorized: (() -> Void)?

    private let urlSession: URLSession
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 40
        config.httpAdditionalHeaders = ["Accept": "application/json"]
        self.urlSession = URLSession(configuration: config)
    }

    // MARK: Requests

    /// Signs in. With `longLived` the server mints a permanent API key instead
    /// of a 7-day session token, so the app stops asking for the password.
    func login(server: URL, password: String, longLived: Bool, label: String) async throws -> LoginResponse {
        var request = try makeRequest(base: server, method: "POST", path: "/api/v1/login", query: [])
        request.httpBody = try encode(LoginPayload(password: password, long_lived: longLived, label: label))
        return try await perform(request, as: LoginResponse.self)
    }

    /// Long-lived credentials held by the server. Used by the settings screen to
    /// show what can access this journal and to revoke a lost device.
    func apiKeys() async throws -> [APIKeyInfo] {
        let response = try await get("/api/v1/keys", as: APIKeyListResponse.self)
        return response.keys
    }

    func revokeAPIKey(id: Int) async throws {
        let request = try makeRequest(method: "DELETE", path: "/api/v1/keys/\(id)", query: [])
        _ = try await perform(request, as: OkResponse.self)
    }

    func me() async throws -> OkResponse {
        return try await get("/api/v1/me", as: OkResponse.self)
    }

    /// 服务端版本号（GET /healthz），设置页直接展示真实部署版本。
    func serverVersion() async throws -> String {
        let response = try await get("/healthz", as: HealthResponse.self)
        return response.version ?? "—"
    }

    /// Revokes the credential server-side. `token` is passed explicitly because
    /// SessionStore clears its own copy before this runs, so the shared client
    /// no longer has one by then.
    func logout(token: String? = nil) async throws {
        var request = try makeRequest(method: "POST", path: "/api/v1/logout", query: [])
        if let token = token {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        _ = try await perform(request, as: OkResponse.self)
    }

    func dashboard() async throws -> Dashboard {
        return try await get("/api/v1/dashboard", as: Dashboard.self)
    }

    func plans(status: String? = nil, market: String? = nil, symbol: String? = nil,
               strategyID: Int? = nil, limit: Int? = nil) async throws -> [Plan] {
        var query: [URLQueryItem] = []
        if let status = status, !status.isEmpty { query.append(URLQueryItem(name: "status", value: status)) }
        if let market = market, !market.isEmpty { query.append(URLQueryItem(name: "market", value: market)) }
        if let symbol = symbol, !symbol.isEmpty { query.append(URLQueryItem(name: "symbol", value: symbol)) }
        if let strategyID = strategyID { query.append(URLQueryItem(name: "strategy_id", value: String(strategyID))) }
        if let limit = limit { query.append(URLQueryItem(name: "limit", value: String(limit))) }
        let response = try await get("/api/v1/plans", query: query, as: PlanListResponse.self)
        return response.plans
    }

    func plan(id: Int) async throws -> Plan {
        return try await get("/api/v1/plans/\(id)", as: Plan.self)
    }

    func createPlan(_ body: PlanBody) async throws -> Plan {
        return try await send("POST", "/api/v1/plans", body: body, as: Plan.self)
    }

    func updatePlan(id: Int, body: PlanPatchBody) async throws -> Plan {
        return try await send("PATCH", "/api/v1/plans/\(id)", body: body, as: Plan.self)
    }

    func deletePlan(id: Int) async throws {
        let request = try makeRequest(method: "DELETE", path: "/api/v1/plans/\(id)", query: [])
        _ = try await perform(request, as: OkResponse.self)
    }

    func setPlanStatus(id: Int, status: String) async throws -> Plan {
        return try await send("POST", "/api/v1/plans/\(id)/status", body: StatusBody(status: status), as: Plan.self)
    }

    func addTrade(planID: Int, body: TradeBody) async throws -> Plan {
        return try await send("POST", "/api/v1/plans/\(planID)/trades", body: body, as: Plan.self)
    }

    /// Fixes a fill entered wrong. Same body as create: the server treats this
    /// as "the fill is exactly these numbers now", not a partial merge.
    func updateTrade(planID: Int, tradeID: Int, body: TradeBody) async throws -> Plan {
        return try await send("PATCH", "/api/v1/plans/\(planID)/trades/\(tradeID)", body: body, as: Plan.self)
    }

    func deleteTrade(planID: Int, tradeID: Int) async throws -> Plan {
        let request = try makeRequest(method: "DELETE", path: "/api/v1/plans/\(planID)/trades/\(tradeID)", query: [])
        return try await perform(request, as: Plan.self)
    }

    func saveReview(planID: Int, body: ReviewBody) async throws -> Plan {
        return try await send("PUT", "/api/v1/plans/\(planID)/review", body: body, as: Plan.self)
    }

    func review(planID: Int) async throws -> Review? {
        let data = try await rawData(method: "GET", path: "/api/v1/plans/\(planID)/review", query: [], body: nil)
        let trimmed = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty || trimmed == "null" {
            return nil
        }
        do {
            return try decoder.decode(Review.self, from: data)
        } catch {
            throw APIError.decoding("review")
        }
    }

    func reviews(limit: Int = 50) async throws -> [ReviewRow] {
        let response = try await get("/api/v1/reviews",
                                     query: [URLQueryItem(name: "limit", value: String(limit))],
                                     as: ReviewListResponse.self)
        return response.reviews
    }

    func watches(status: String? = nil, market: String? = nil) async throws -> [Watch] {
        var query: [URLQueryItem] = []
        if let status = status, !status.isEmpty { query.append(URLQueryItem(name: "status", value: status)) }
        if let market = market, !market.isEmpty { query.append(URLQueryItem(name: "market", value: market)) }
        let response = try await get("/api/v1/watches", query: query, as: WatchListResponse.self)
        return response.watches
    }

    func watch(id: Int) async throws -> Watch {
        return try await get("/api/v1/watches/\(id)", as: Watch.self)
    }

    func createWatch(_ body: WatchBody) async throws -> Watch {
        return try await send("POST", "/api/v1/watches", body: body, as: Watch.self)
    }

    func updateWatch(id: Int, body: WatchBody) async throws -> Watch {
        return try await send("PATCH", "/api/v1/watches/\(id)", body: body, as: Watch.self)
    }

    func deleteWatch(id: Int) async throws {
        let request = try makeRequest(method: "DELETE", path: "/api/v1/watches/\(id)", query: [])
        _ = try await perform(request, as: OkResponse.self)
    }

    func dropWatch(id: Int, reason: String) async throws -> Watch {
        return try await send("POST", "/api/v1/watches/\(id)/drop", body: DropBody(reason: reason), as: Watch.self)
    }

    func restoreWatch(id: Int) async throws -> Watch {
        return try await send("POST", "/api/v1/watches/\(id)/restore", body: EmptyBody(), as: Watch.self)
    }

    func addWatchLog(id: Int, body: WatchLogBody) async throws -> Watch {
        return try await send("POST", "/api/v1/watches/\(id)/logs", body: body, as: Watch.self)
    }

    /// Rewrites one observation. A log typed in wrong used to be unfixable:
    /// there was no edit and no delete path in either client.
    func updateWatchLog(watchID: Int, logID: Int, body: WatchLogBody) async throws -> Watch {
        return try await send("PATCH", "/api/v1/watches/\(watchID)/logs/\(logID)", body: body, as: Watch.self)
    }

    func deleteWatchLog(watchID: Int, logID: Int) async throws -> Watch {
        let request = try makeRequest(method: "DELETE", path: "/api/v1/watches/\(watchID)/logs/\(logID)", query: [])
        return try await perform(request, as: Watch.self)
    }


    // MARK: - 持仓账户（1.19.0）
    //
    // 写操作（PUT/POST/PATCH/DELETE）全部走 `send`/`perform`：
    // 离线缓存只存 GET（1.11.0 的铁律），改数据时断网必须报离线、
    // 不能假装成功。`GET /account` 走 `get(cacheable: true)`，
    // 断网时能看到上次取回来的账户。
    //
    // 服务端还没上线这些端点时（404），`APIError.server` 的中文消息
    // 由 `AccountView` 接住并显示「服务端还没有持仓功能」。

    /// 账户概览 + 持仓。
    func account() async throws -> Account {
        return try await get("/api/v1/account", as: Account.self)
    }

    /// 改本金。返回的是服务端重算后的账户（余额/市值/盈亏全部重算）。
    func setAccountCapital(_ capital: Double) async throws -> Account {
        return try await send("PUT", "/api/v1/account",
                              body: AccountCapitalBody(initialCapital: capital),
                              as: Account.self)
    }

    /// 成交流水。契约上是裸数组 `[AccountFill]`。
    func accountFills() async throws -> [AccountFill] {
        return try await get("/api/v1/account/trades", as: [AccountFill].self)
    }

    /// 1.22.0：按标的过滤的成交流水（服务端 0.15.0 加的 `?symbol=`/`?market=`）。
    ///
    /// 旧签名不动：AccountView 的整页流水还在用无参版本。
    /// **旧服务端会忽略过滤参数、返回全部成交**，所以调用方
    /// （HoldingDetailView）拿到后必须在客户端再按 symbol+market 过滤一遍
    /// ——这个过滤幂等，服务端上线前后都正确。
    func accountFills(symbol: String, market: String) async throws -> [AccountFill] {
        let query = [URLQueryItem(name: "symbol", value: symbol),
                     URLQueryItem(name: "market", value: market)]
        return try await get("/api/v1/account/trades", query: query, as: [AccountFill].self)
    }

    /// 记一笔成交（201 → 返回重算后的账户，顺便刷新整页）。
    func addAccountFill(_ body: AccountFillBody) async throws -> Account {
        return try await send("POST", "/api/v1/account/trades", body: body, as: Account.self)
    }

    /// 改一笔成交。返回重算后的账户。
    func updateAccountFill(id: Int, _ body: AccountFillBody) async throws -> Account {
        return try await send("PATCH", "/api/v1/account/trades/\(id)", body: body, as: Account.self)
    }

    /// 删一笔成交。返回重算后的账户。
    func deleteAccountFill(id: Int) async throws -> Account {
        let request = try makeRequest(method: "DELETE", path: "/api/v1/account/trades/\(id)", query: [])
        return try await perform(request, as: Account.self)
    }

    func convertWatch(id: Int, body: PlanBody) async throws -> Plan {
        return try await send("POST", "/api/v1/watches/\(id)/convert", body: body, as: Plan.self)
    }

    func templates() async throws -> TemplateListResponse {
        return try await get("/api/v1/templates", as: TemplateListResponse.self)
    }

    // MARK: Strategies (templates)
    //
    // The app could only read strategies before v1.3.0, so one could never be
    // created or edited from the phone. These mirror the server's routes.

    func template(id: Int) async throws -> StrategyTemplate {
        let r = try await get("/api/v1/templates/\(id)", as: TemplateEnvelope.self)
        return r.template
    }

    func createTemplate(_ body: TemplateBody) async throws -> StrategyTemplate {
        let r = try await send("POST", "/api/v1/templates", body: body, as: TemplateEnvelope.self)
        return r.template
    }

    func updateTemplate(id: Int, body: TemplateBody) async throws -> StrategyTemplate {
        let r = try await send("PATCH", "/api/v1/templates/\(id)", body: body, as: TemplateEnvelope.self)
        return r.template
    }

    func deleteTemplate(id: Int) async throws {
        _ = try await send("DELETE", "/api/v1/templates/\(id)", body: EmptyBody(), as: OkResponse.self)
    }

    func duplicateTemplate(id: Int, name: String) async throws -> StrategyTemplate {
        let r = try await send("POST", "/api/v1/templates/\(id)/duplicate",
                               body: DuplicateBody(name: name), as: TemplateEnvelope.self)
        return r.template
    }

    /// Restores a strategy to its factory snapshot. The server answers with the
    /// full reset template, so the form can be rebuilt without a second fetch.
    /// No body: like duplicate's name, there is nothing to send.
    func resetTemplate(id: Int) async throws -> StrategyTemplate {
        let r = try await send("POST", "/api/v1/templates/\(id)/reset",
                               body: EmptyBody(), as: TemplateEnvelope.self)
        return r.template
    }

    func stats() async throws -> Stats {
        return try await get("/api/v1/stats", as: Stats.self)
    }

    // MARK: Live quotes

    /// One symbol's live snapshot. Throws when the server has no source for it,
    /// which is the signal to fall back to the manual price field.
    func quote(symbol: String, market: String) async throws -> Quote {
        return try await get("/api/v1/quote",
                             query: [URLQueryItem(name: "symbol", value: symbol),
                                     URLQueryItem(name: "market", value: market)],
                             as: Quote.self)
    }

    // MARK: K 线

    /// 一个周期的蜡烛序列。
    ///
    /// 服务端先查本地 bars.db 再决定要不要回上游，所以连续切换周期不会
    /// 每次打行情源；`refresh` 只给「手动刷新」用。
    func bars(symbol: String, market: String, period: KPeriod,
              limit: Int? = nil, refresh: Bool = false) async throws -> BarsSeries {
        var query: [URLQueryItem] = [
            URLQueryItem(name: "symbol", value: symbol),
            URLQueryItem(name: "market", value: market),
            URLQueryItem(name: "period", value: period.rawValue)
        ]
        if let limit = limit, limit > 0 {
            query.append(URLQueryItem(name: "limit", value: String(limit)))
        }
        if refresh {
            query.append(URLQueryItem(name: "refresh", value: "1"))
        }
        return try await get("/api/v1/bars", query: query, as: BarsSeries.self)
    }

    // MARK: 指标布局

    /// 服务端存着的图表布局。网页端和 App 共用这一份，
    /// 所以在一端开的指标，另一端打开就是同一个样子。
    func chartPrefs() async throws -> ChartPrefs {
        return try await get("/api/v1/chart/prefs", as: ChartPrefs.self)
    }

    /// 整槽写回（开/关 + 完整配置），服务端返回写完全量布局。
    /// 发的是全量而不是增量：开关和参数总是一起知道，
    /// 一次请求就能同时表达「打开它，用这个周期」。
    func saveChartSlot(slot: String, on: Bool, config: IndConfig) async throws -> ChartPrefs {
        let body = SlotBody(slot: slot, on: on, config: config)
        let request = try makeRequest(method: "PUT", path: "/api/v1/chart/prefs", query: [])
        var req = request
        req.httpBody = try encode(body)
        return try await perform(req, as: ChartPrefs.self)
    }

    private struct SlotBody: Encodable {
        var slot: String
        var on: Bool
        var config: IndConfig
    }

    /// Symbol autocomplete for the plan/watch forms (code or Chinese name).
    func searchSymbols(_ keyword: String) async throws -> [SymbolHit] {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }
        let response = try await get("/api/v1/quote/search",
                                     query: [URLQueryItem(name: "q", value: trimmed)],
                                     as: SymbolSearchResponse.self)
        return response.results
    }

    /// 服务端 0.14.0：`GET /api/v1/symbols/{code}/meta?market=fund`
    /// 返回 {symbol, market, day_trade, reason}。T+0 是标的固有属性，只读查询。
    /// 调用方（编辑页提示行）在 404/503/超时等失败时静默降级到本地兜底，
    /// 不弹错——它只是个提示行，不能因为它挡住保存。
    func symbolMeta(symbol: String, market: String) async throws -> SymbolMeta {
        return try await get("/api/v1/symbols/\(symbol)/meta",
                             query: [URLQueryItem(name: "market", value: market)],
                             as: SymbolMeta.self)
    }

    /// Writes the live price as the plan's current price, server-side. Same rule
    /// as the web button: no price, no write — the server answers 404 instead.
    func syncPlanPrice(planID: Int) async throws -> Plan {
        return try await send("POST", "/api/v1/plans/\(planID)/price/sync", body: EmptyBody(), as: Plan.self)
    }

    /// Appends an observation carrying the live price to a watch record.
    ///
    /// 1.19.0：**App 里已经没有调用点**了——老板「现在那个观察日里边有个按行情
    /// 这个快照是不是有些是多余了，现在有 K 线」，关注详情页的那个按钮连同
    /// `syncTitle` / `syncPrice` 一起删掉了。
    ///
    /// 方法本身保留，服务端端点也保留：网页端还在用它，删掉方法只会让
    /// 「以后想恢复这个入口」变成一次考古。留着不产生任何告警。
    func syncWatchPrice(watchID: Int) async throws -> Watch {
        return try await send("POST", "/api/v1/watches/\(watchID)/logs/sync", body: EmptyBody(), as: Watch.self)
    }

    // MARK: - 2.0.0 新端点（容忍 404，由调用方降级）

    /// 净值曲线。服务端未上线时抛 `APIError.server(404)`，调用方隐藏图表。
    func equity(days: Int = 90) async throws -> EquityResponse {
        return try await get("/api/v1/account/equity",
                             query: [URLQueryItem(name: "days", value: String(days))],
                             as: EquityResponse.self)
    }

    /// 已平仓待复盘列表。
    func pendingReviews() async throws -> PendingReviewsResponse {
        return try await get("/api/v1/reviews/pending", as: PendingReviewsResponse.self)
    }

    /// 单标的生命周期时间线（关注 / 计划 / 成交 / 平仓 / 复盘）。
    func symbolTimeline(symbol: String, market: String) async throws -> SymbolTimeline {
        return try await get("/api/v1/symbols/\(symbol)/timeline",
                             query: [URLQueryItem(name: "market", value: market)],
                             as: SymbolTimeline.self)
    }

    // MARK: Plumbing

    /// 所有只读接口都从这里出去：GET 的成功响应会写进离线缓存，
    /// 只有网络类失败（`APIError.offline`）才回落到缓存。
    ///
    /// HTTP 4xx/5xx 走的是 `validate` 里抛出的 `server` / `unauthorized`，
    /// 不在这里的 `catch` 分支里，所以永远不会拿到缓存——服务器说「不给你」
    /// 的时候，拿旧数据顶上就是错的。
    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], as: T.Type) async throws -> T {
        let request = try makeRequest(method: "GET", path: path, query: query)
        let data = try await fetchData(request, cacheable: true)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding("响应格式与预期不符（\(T.self)）")
        }
    }

    /// 3.0.0 档案模块走这条内部通道：只读 GET 完全复用本类的令牌、baseURL、
    /// 离线缓存与 401 处理，不另起一套 URLSession。
    /// 类型参数写在泛型位置，参数标签叫 `type` 而不是 `as` —— `as` 是 Swift
    /// 关键字，作标签必须反引号转义，调用处容易踩到。
    func dossierGet<T: Decodable>(_ path: String, query: [URLQueryItem] = [],
                                  type: T.Type) async throws -> T {
        return try await get(path, query: query, as: type)
    }

    /// 写请求的统一通道。非 private 以便 DossierAPI 的扩展复用同一套令牌与错误处理。
    func send<B: Encodable, T: Decodable>(_ method: String, _ path: String,
                                          body: B, as: T.Type) async throws -> T {
        var request = try makeRequest(method: method, path: path, query: [])
        request.httpBody = try encode(body)
        return try await perform(request, as: T.self)
    }

    private func makeRequest(base: URL? = nil, method: String, path: String,
                             query: [URLQueryItem]) throws -> URLRequest {
        guard let root = base ?? baseURL,
              var components = URLComponents(url: root, resolvingAgainstBaseURL: false) else {
            throw APIError.badURL
        }
        // Keep any path the base URL already carries (reverse-proxy prefix) and
        // only append the API path, then the query items.
        var prefix = components.path
        while prefix.hasSuffix("/") {
            prefix.removeLast()
        }
        let suffix = path.hasPrefix("/") ? path : "/" + path
        components.path = prefix + suffix
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else {
            throw APIError.badURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token = token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func rawData(method: String, path: String, query: [URLQueryItem],
                         body: Data?) async throws -> Data {
        var request = try makeRequest(method: method, path: path, query: query)
        if let body = body {
            request.httpBody = body
        }
        // review 是 GET 但返回可能是 `null`，走 rawData 拿原文；
        // 只读就该和别的 GET 一样进缓存。
        return try await fetchData(request, cacheable: method == "GET")
    }

    /// 真正发请求的地方，顺带管缓存。
    ///
    /// `cacheable` 只对 GET 为 true。流程分两段，顺序很重要：
    ///
    ///   1. 发请求。成功（2xx）→ 把响应体写进缓存，并清掉离线标识。
    ///   2. 失败。只有 `APIError.offline`（URLError 那一路：连不上、超时、
    ///      找不到主机）才去翻缓存；翻到了就返回它，同时记下命中时间，
    ///      让界面能说「显示 X 时的缓存」。翻不到就把原错误抛出去。
    ///
    /// 4xx/5xx 的 `server` / `unauthorized` 不进第 2 步的分支：服务器
    /// 明确回答了「不给你」，这时用旧数据顶上就是把错的当成对的。
    private func fetchData(_ request: URLRequest, cacheable: Bool) async throws -> Data {
        do {
            let (data, response) = try await urlSession.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw APIError.offline("服务器返回了无法识别的响应")
            }
            try validate(http: http, data: data)
            if cacheable, let url = request.url {
                ResponseCache.shared.store(url, data: data)
                OfflineStatus.shared.clear()
            }
            return data
        } catch let error as APIError {
            // 只有网络类失败才回落。unauthorized / server 直接抛。
            if case .offline = error, cacheable, let url = request.url,
               let hit = ResponseCache.shared.load(url) {
                OfflineStatus.shared.record(path: url.path, fetchedAt: hit.fetchedAt)
                return hit.data
            }
            throw error
        } catch let error as URLError {
            let offline = APIError.offline(Self.message(for: error))
            if cacheable, let url = request.url,
               let hit = ResponseCache.shared.load(url) {
                OfflineStatus.shared.record(path: url.path, fetchedAt: hit.fetchedAt)
                return hit.data
            }
            throw offline
        } catch {
            throw APIError.offline(error.localizedDescription)
        }
    }

    private func perform<T: Decodable>(_ request: URLRequest, as: T.Type) async throws -> T {
        let data = try await fetchData(request, cacheable: false)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding("响应格式与预期不符（\(T.self)）")
        }
    }

    private func validate(http: HTTPURLResponse, data: Data) throws {
        let status = http.statusCode
        if (200..<300).contains(status) {
            return
        }
        let message = Self.serverMessage(from: data) ?? Self.statusMessage(status)
        if status == 401 {
            // 令牌失效 = 换人了：缓存里是上一个人的数据，必须当场清掉，
            // 不能等他重新登录后还在别的页面看到。
            ResponseCache.shared.clear()
            OfflineStatus.shared.clear()
            if let handler = onUnauthorized {
                DispatchQueue.main.async {
                    handler()
                }
            }
            throw APIError.unauthorized(message)
        }
        throw APIError.server(status: status, message: message)
    }

    private func encode<B: Encodable>(_ body: B) throws -> Data {
        do {
            return try encoder.encode(body)
        } catch {
            throw APIError.encoding(error.localizedDescription)
        }
    }

    /// Pulls the server's Chinese `{"error": "..."}` message out of a failure.
    static func serverMessage(from data: Data) -> String? {
        guard !data.isEmpty else { return nil }
        if let envelope = try? JSONDecoder().decode(ErrorEnvelope.self, from: data),
           !envelope.error.isEmpty {
            return envelope.error
        }
        return nil
    }

    static func statusMessage(_ status: Int) -> String {
        switch status {
        case 400: return "请求参数不正确"
        case 401: return "登录已过期，请重新登录"
        case 403: return "没有权限"
        case 404: return "记录不存在"
        case 405: return "服务器不支持该操作"
        case 429: return "尝试次数过多，请稍后再试"
        case 500...599: return "服务器内部错误（\(status)）"
        default: return "请求失败（HTTP \(status)）"
        }
    }

    static func message(for error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet:
            return "没有网络连接"
        case .cannotFindHost, .dnsLookupFailed:
            return "找不到服务器，请检查地址"
        case .cannotConnectToHost:
            return "无法连接服务器，请确认服务已启动、地址和端口正确"
        case .timedOut:
            return "连接超时，请检查网络"
        case .networkConnectionLost:
            return "网络连接中断"
        case .appTransportSecurityRequiresSecureConnection:
            return "系统拒绝了明文 HTTP 连接"
        default:
            return "网络错误：\(error.localizedDescription)"
        }
    }
}

private struct LoginPayload: Encodable {
    var password: String
    var long_lived: Bool
    var label: String
}
