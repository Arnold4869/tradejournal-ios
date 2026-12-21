import Foundation

// MARK: - Date parsing

/// The server emits RFC3339 timestamps and plain `yyyy-MM-dd` days. Both are
/// parsed leniently: a value the app cannot read degrades to nil, never a crash.
enum TJDate {
    private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let plainISO: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let dayOnly: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let minute: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return f
    }()

    static func parse(_ text: String?) -> Date? {
        guard let text = text, !text.isEmpty else { return nil }
        if let d = withFraction.date(from: text) { return d }
        if let d = plainISO.date(from: text) { return d }
        if let d = minute.date(from: text) { return d }
        if let d = dayOnly.date(from: text) { return d }
        return nil
    }

    static func day(_ date: Date) -> String {
        return dayOnly.string(from: date)
    }

    static func minute(_ date: Date) -> String {
        return minute.string(from: date)
    }
}

// MARK: - Number formatting
//
// Numbers are the "ledger feel" of this app, so every one of them goes through
// these helpers and is rendered in a monospaced font by the views.

enum TJFormat {
    /// Plain number: no trailing zeros, thousands separator for big values.
    static func num(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return "—" }
        if value == value.rounded() && abs(value) < 1e15 {
            return groupInt(Int64(value))
        }
        return groupDecimal(value, digits: 2)
    }

    static func money(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return "—" }
        return groupDecimal(value, digits: 2)
    }

    /// Signed money, for P&L columns.
    static func signedMoney(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return "—" }
        let body = groupDecimal(abs(value), digits: 2)
        if value > 0 { return "+" + body }
        if value < 0 { return "-" + body }
        return body
    }

    /// Percentage with one decimal, e.g. "66.7%".
    static func pct(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return "—" }
        return String(format: "%.1f%%", value)
    }

    /// Signed percentage for price moves, e.g. "+2.02%" / "-0.36%".
    static func signedPct(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return "—" }
        return String(format: "%+.2f%%", value)
    }

    /// R multiple with an explicit sign, e.g. "+1.61R".
    static func r(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return "—" }
        return String(format: "%+.2fR", value)
    }

    /// 成交量：按万/亿缩写成 2 位小数，K 线读数条用。
    ///
    /// 一根 5 分钟 K 的成交量常常是 12345678 这种 8 位数，原样印出来会把
    /// 读数条挤爆；缩成 "1234.57万" 之后仍然可读。不复用 `num` 是因为那个
    /// 会带千分位（"12,345,678"），比缩写更宽。
    static func volume(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return "—" }
        let absValue = abs(value)
        if absValue >= 100_000_000 {
            return String(format: "%.2f亿", value / 100_000_000)
        }
        if absValue >= 10_000 {
            return String(format: "%.2f万", value / 10_000)
        }
        if value == value.rounded() && absValue < 1e15 {
            return groupInt(Int64(value))
        }
        return groupDecimal(value, digits: 2)
    }

    /// Quantity: integers stay clean, fractional lots keep up to 4 decimals.
    static func qty(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return "—" }
        if value == value.rounded() && abs(value) < 1e15 {
            return groupInt(Int64(value))
        }
        var s = String(format: "%.4f", value)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    /// 持仓数量的展示单位（1.21.0，App 里唯一一处实现）。
    ///
    /// 原来 `market == "fund" ? "份" : "股"` 两分法把可转债（market=stock
    /// 但以「张」计）和期货（「手」）都显示成「股」。只改展示单位，
    /// 不动服务端数量口径：
    ///   - fund → 份
    ///   - futures → 手
    ///   - stock 且可转债（110/113/12 开头，同 DayTrade 兜底口径）→ 张
    ///   - hk / us / crypto → 股
    ///   - 其它（other / 未知 / 空）→ 份
    static func qtyUnit(market: String, symbol: String) -> String {
        let normalized = market.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "fund":
            return "份"
        case "futures":
            return "手"
        case "stock":
            if DayTrade.fallback(symbol: symbol, market: "stock") { return "张" }
            return "股"
        case "hk", "us", "crypto":
            return "股"
        default:
            return "份"
        }
    }

    /// A price. Fractional digits scale with magnitude because a fixed two is
    /// simply wrong for cheap instruments: an ETF trading at 4.078 shown as
    /// "4.08" loses the tick, and a 0.613 LOF shown as "0.61" is off by 0.5%.
    ///
    /// Below 10 keeps up to three decimals (4.078, 0.613); at or above 10 keeps
    /// up to two (1516.44). Trailing zeros are trimmed, so a hand-typed stop of
    /// 100 renders as "100" rather than "100.000".
    static func price(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return "—" }
        // Below 1 the decimals are chosen to keep three significant digits
        // rather than stopping at three places: a crypto quote of 0.00001234
        // has no digits left at three places and rendered as a flat "0".
        var digits = abs(value) < 10 ? 3 : 2
        if abs(value) < 1 && value != 0 {
            let magnitude = floor(log10(abs(value)))
            digits = max(3, min(12, 3 - Int(magnitude)))
        }
        var text = groupDecimal(value, digits: digits)
        if text.contains(".") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        // -0.0001 rounds to "-0"; a minus in front of zero reads like a real
        // loss. The server's fmtPrice normalises this too, keep them in step.
        if text == "-0" || text.isEmpty { return "0" }
        return text
    }

    /// 自由文本价格里的下界。买点字段允许写区间（"960-980"），
    /// 画到 K 线上时取会先触发的那个价，而不是整段文字。
    /// 解析不出来返回 nil —— 不猜，不画。
    static func lowerPrice(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        let parts = trimmed.components(separatedBy: CharacterSet(charactersIn: "-–~—"))
        for part in parts {
            let piece = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if piece.isEmpty { continue }
            if let value = parseNumber(piece), value > 0 {
                return value
            }
        }
        return nil
    }

    /// Parses user input tolerantly ("1,560.5", " 1560 ", "1560元").
    static func parseNumber(_ text: String) -> Double? {
        let cleaned = text
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "，", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return nil }
        guard let value = Double(cleaned), value.isFinite else { return nil }
        return value
    }

    /// Optional-input parse: empty text means "not set".
    static func parseOptional(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        return parseNumber(trimmed)
    }

    /// Text for a numeric input box. %g is unusable here: it keeps only six
    /// significant digits and switches to "1.23457e+06" past a million, so a
    /// price typed as 1234567.5 came back unparseable and the user's next save
    /// either failed or rewrote the value. Plain decimals with trailing zeros
    /// trimmed, and never a thousands separator (the parser strips them, but a
    /// comma inside an input box reads as a typo).
    static func inputText(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return "" }
        if value == value.rounded() && abs(value) < 1e15 {
            return String(Int64(value))
        }
        var text = String(format: "%.6f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    /// A short "2026-12-19 14:05" style stamp; falls back to the raw string.
    static func dateTime(_ text: String?) -> String {
        guard let text = text, !text.isEmpty else { return "—" }
        guard let date = TJDate.parse(text) else { return text }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }

    static func day(_ text: String?) -> String {
        guard let text = text, !text.isEmpty else { return "—" }
        if text.count >= 10 {
            let head = String(text.prefix(10))
            if head.range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) != nil {
                return head
            }
        }
        guard let date = TJDate.parse(text) else { return text }
        return TJDate.day(date)
    }

    private static func groupInt(_ value: Int64) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        f.minimumFractionDigits = 0
        f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: value)) ?? String(value)
    }

    private static func groupDecimal(_ value: Double, digits: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "en_US")
        f.minimumFractionDigits = digits
        f.maximumFractionDigits = digits
        f.usesGroupingSeparator = true
        return f.string(from: NSNumber(value: value)) ?? String(format: "%.\(digits)f", value)
    }
}

// MARK: - Labels

enum TJLabel {
    static func planStatus(_ raw: String) -> String {
        return PlanStatus(rawValue: raw)?.label ?? raw
    }

    static func market(_ raw: String) -> String {
        return Market(rawValue: raw)?.label ?? raw
    }

    static func direction(_ raw: String) -> String {
        return TradeDirection(rawValue: raw)?.label ?? raw
    }

    static func result(_ raw: String) -> String {
        return ReviewResult(rawValue: raw)?.label ?? raw
    }

    static func kind(_ raw: String) -> String {
        return StrategyKind.label(for: raw)
    }
}
