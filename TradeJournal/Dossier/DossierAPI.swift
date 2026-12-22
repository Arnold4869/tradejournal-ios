import Foundation

// MARK: - 档案接口（3.0.0）
//
// 服务端正在并行实现，字段名以任务书 §3 为准。这里只写契约，不等接口上线。
// 四个方法全部走 APIClient.dossierGet，复用令牌、baseURL、离线缓存与 401 处理。

extension APIClient {

    /// GET /api/v1/dossiers?search=&page=1&page_size=10
    func dossiers(search: String? = nil, page: Int = 1,
                  pageSize: Int = 10) async throws -> DossierListResponse {
        var query: [URLQueryItem] = []
        if let search = search, !search.isEmpty {
            query.append(URLQueryItem(name: "search", value: search))
        }
        query.append(URLQueryItem(name: "page", value: String(page)))
        query.append(URLQueryItem(name: "page_size", value: String(pageSize)))
        return try await dossierGet("/api/v1/dossiers", query: query, type: DossierListResponse.self)
    }

    /// GET /api/v1/dossiers/{symbol}/rounds?page=1&page_size=10
    func dossierRounds(symbol: String, page: Int = 1,
                       pageSize: Int = 10) async throws -> DossierRoundsResponse {
        let query = [URLQueryItem(name: "page", value: String(page)),
                     URLQueryItem(name: "page_size", value: String(pageSize))]
        return try await dossierGet("/api/v1/dossiers/\(DossierAPI.escape(symbol))/rounds",
                                    query: query, type: DossierRoundsResponse.self)
    }

    /// GET /api/v1/dossiers/{symbol}/columns
    /// 服务端返回 { symbol, name, market, day_trade, current_round, columns:{…} }，
    /// 由 DossierColumnsResponse 承载；DossierColumns 只装六栏内容本身。
    func dossierColumns(symbol: String) async throws -> DossierColumnsResponse {
        return try await dossierGet("/api/v1/dossiers/\(DossierAPI.escape(symbol))/columns",
                                    query: [], type: DossierColumnsResponse.self)
    }

    /// GET /api/v1/dossiers/{symbol}/columns/{name}?page=1&page_size=50
    func dossierColumnItems(symbol: String, name: String, page: Int = 1,
                            pageSize: Int = 50) async throws -> ColumnItemsResponse {
        let query = [URLQueryItem(name: "page", value: String(page)),
                     URLQueryItem(name: "page_size", value: String(pageSize))]
        let path = "/api/v1/dossiers/\(DossierAPI.escape(symbol))/columns/\(DossierAPI.escape(name))"
        return try await dossierGet(path, query: query, type: ColumnItemsResponse.self)
    }

    /// GET /api/v1/dossiers/summary —— 档案柜头部与持有天数分布的真实统计。
    func dossierSummary() async throws -> DossierSummaryResponse {
        return try await dossierGet("/api/v1/dossiers/summary", query: [], type: DossierSummaryResponse.self)
    }

    /// PUT /api/v1/plans/{id}/review —— 档案复盘，支持结果选择与 R 倍数。
    func saveDossierReview(planID: Int, body: DossierReviewBody) async throws -> Plan {
        return try await send("PUT", "/api/v1/plans/\(planID)/review", body: body, as: Plan.self)
    }
}

enum DossierAPI {
    /// 标的可能带 "."、"-" 或港股数字代码，统一做 path 转义。
    static func escape(_ value: String) -> String {
        return value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }
}
