import Foundation

/// T+0 是标的的固有属性，不是用户偏好——老板 2026-12-21：
/// 「标的是不是 t+0，你直接查应该就知道了，不要我自己设置，这是一个不可变的属性」。
///
/// 服务端会算好 `day_trade` 下发；这里只是旧服务端 / 字段缺失时的兜底，
/// 口径与服务端 `internal/store/daytrade.go` 的 `IsDayTrade` 保持一致。
///
/// 判定表：
/// | 情形 | T+0 |
/// | --- | --- |
/// | market == "fund"（场内基金/ETF/LOF） | 是 |
/// | market == "hk" / "us" / "futures" / "crypto" | 是 |
/// | market == "stock" 且代码是可转债（沪 110/113、深 12 开头） | 是 |
/// | market == "stock" 其余（60/00/30/68 开头 A 股） | 否（T+1） |
/// | market == "other" 或空 | 否 |
///
/// 纯函数，只依赖 Foundation，可在 `-typecheck` 下独立编译测试。
/// 注意：不要把 `Watch.dayTrade` / `Plan.dayTrade` 的解码改成调用本函数——
/// 那会用本地猜测掩盖服务端 bug。只在「确实需要判断而服务端没给」处调用。
func isDayTrade(symbol: String, market: String) -> Bool {
    // market 大小写不敏感：传 "FUND" / "HK" 与 "fund" / "hk" 同义。
    let normalizedMarket = market.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

    switch normalizedMarket {
    case "fund", "hk", "us", "futures", "crypto":
        // 基金走 market 分支，不看前缀——sh510300 之类由 market 说了算。
        return true
    case "stock":
        break // 继续往下按代码判可转债
    default:
        // "other"、空串、以及未认识的 market：宁可保守判 T+1。
        return false
    }

    // 剥掉交易所/站点前缀后再判数字（大小写都接受：sz123456 / SZ123456）。
    var code = symbol.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    for prefix in ["sh", "sz", "hk", "us", "nf_", "hf_"] {
        if code.hasPrefix(prefix) {
            code.removeFirst(prefix.count)
            break
        }
    }

    // 可转债：沪市 110 / 113 开头，深市 12 开头；其余 A 股股票都是 T+1。
    return code.hasPrefix("110") || code.hasPrefix("113") || code.hasPrefix("12")
}
