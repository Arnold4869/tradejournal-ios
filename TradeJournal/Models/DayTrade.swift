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
    case "":
        // 1.21.0：搜索接口有时只给 exchange（sh/sz）而不给 market，
        // 旧逻辑走到 default 直接判 T+1，「豆粕ETF 看不到 T+0」的一处根因。
        // 退路规则：剥掉交易所前缀后是 6 位数字、以 5 或 1 开头
        // （sh5xxxxx 沪基金 / sz1xxxxx 深基金含 ETF/LOF）→ 视作 fund（T+0）；
        // sz0xxxxx / sz3xxxxx 是 A 股股票，仍 T+1。
        // 服务端 meta 端点（/api/v1/symbols/{code}/meta）优先，这里只是
        // 没有 meta 时的退路。
        return emptyMarketFallback(symbol)
    default:
        // "other"、未认识的 market：宁可保守判 T+1。
        return false
    }

    // 剥掉交易所/站点前缀后再判数字（大小写都接受：sz123456 / SZ123456）。
    // 前缀表与剥法核对（1.21.0）：
    //   - sh/sz 排在最前，A 股代码（sh600519）只被 "sh" 命中，不会被
    //     "s" 类前缀误吞（表里没有单字母前缀）；
    //   - hk/us 只在 market=stock 且代码真的带这个前缀时才剥（如 hk00700），
    //     剥完剩 00700，不命中可转债段，正确返回 T+1；
    //   - nf_/hf_ 是期货站点前缀，走不到这里（futures 在上面已 true）。
    // 只剥一层是够的：sh110xxx 剥 sh 剩 110xxx（可转债），
    // nf_rb2701 在 futures 分支已返回，不需要递归剥。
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

/// market 为空时的场内基金退路（只被上面的空 market 分支调用）。
/// 规则见空 market 分支注释；剥不出的（非 6 位数字 / 其它前缀）一律 T+1。
private func emptyMarketFallback(_ symbol: String) -> Bool {
    var code = symbol.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    for prefix in ["sh", "sz"] {
        if code.hasPrefix(prefix) {
            code.removeFirst(prefix.count)
            break
        }
    }
    guard code.count == 6, code.allSatisfy({ $0.isNumber }) else { return false }
    return code.hasPrefix("5") || code.hasPrefix("1")
}

/// 本地兜底判定的命名空间入口。
///
/// 与顶层 `isDayTrade(symbol:market:)` 是同一个实现，只是给调用点一个
/// 带语义的名字（「兜底」二字写明这是 meta 拿不到时的退路），
/// 避免展示层直接调裸函数时忘记它只是退路。
enum DayTrade {
    static func fallback(symbol: String, market: String) -> Bool {
        return isDayTrade(symbol: symbol, market: market)
    }
}
