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
    /// 服务端返回的就是 DossierColumns 本身（symbol/name/current_round/columns），
    /// 没有再包一层，所以这里直接用它，不要臆造 Response 类型。
    func dossierColumns(symbol: String) async throws -> DossierColumns {
        return try await dossierGet("/api/v1/dossiers/\(DossierAPI.escape(symbol))/columns",
                                    query: [], type: DossierColumns.self)
    }

    /// GET /api/v1/dossiers/{symbol}/columns/{name}?page=1&page_size=50
    func dossierColumnItems(symbol: String, name: String, page: Int = 1,
                            pageSize: Int = 50) async throws -> ColumnItemsResponse {
        let query = [URLQueryItem(name: "page", value: String(page)),
                     URLQueryItem(name: "page_size", value: String(pageSize))]
        let path = "/api/v1/dossiers/\(DossierAPI.escape(symbol))/columns/\(DossierAPI.escape(name))"
        return try await dossierGet(path, query: query, type: ColumnItemsResponse.self)
    }
}

enum DossierAPI {
    /// 标的可能带 "."、"-" 或港股数字代码，统一做 path 转义。
    static func escape(_ value: String) -> String {
        return value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }
}
