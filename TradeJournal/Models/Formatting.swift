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

    static func price(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return "—" }
        return groupDecimal(value, digits: 2)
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

    static func inputText(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return "" }
        if value == value.rounded() && abs(value) < 1e15 {
            return String(Int64(value))
        }
        return String(format: "%g", value)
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
