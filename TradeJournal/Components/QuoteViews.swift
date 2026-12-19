import SwiftUI

/// One line of live-price text: `现价 1,516.44  +2.02%`.
///
/// Every price in the app goes through here so the same three rules always
/// hold: the number is monospaced (so a changing price never shifts the row),
/// the colour comes from the price direction (red up / green down, the approved
/// palette), and a missing quote renders `—` rather than a fabricated zero.
struct QuoteLine: View {
    @Environment(\.theme) private var theme

    var quote: Quote?
    /// Label shown before the price; empty hides it.
    var label: String
    var size: CGFloat

    init(_ quote: Quote?, label: String = "现价", size: CGFloat = 13) {
        self.quote = quote
        self.label = label
        self.size = size
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if !label.isEmpty {
                Text(label)
                    .font(.system(size: 11))
                    .foregroundColor(theme.ink3)
            }
            if let quote = quote, quote.hasPrice {
                NumText(TJFormat.price(quote.last),
                        size: size,
                        weight: .semibold,
                        color: tint(quote))
                if let pct = quote.changePct, pct.isFinite, pct != 0 {
                    Text(TJFormat.signedPct(pct))
                        .font(.system(size: size - 2, design: .monospaced))
                        .foregroundColor(tint(quote))
                }
            } else {
                Text("—")
                    .font(.system(size: size, design: .monospaced))
                    .foregroundColor(theme.ink3)
            }
        }
    }

    private func tint(_ quote: Quote) -> Color {
        if quote.isUp { return theme.up }
        if quote.isDown { return theme.down }
        return theme.ink
    }
}

/// The price block on a detail page: big last price, then the day's numbers.
/// Shows nothing but an explanation when the feed is unavailable, so the user
/// knows why the numbers are missing instead of wondering if the app broke.
struct QuotePanel: View {
    @Environment(\.theme) private var theme

    var quote: Quote?

    var body: some View {
        FloatingCard {
            if let quote = quote, quote.hasPrice {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        NumText(TJFormat.price(quote.last),
                                size: 26,
                                weight: .bold,
                                color: tint(quote))
                        if let pct = quote.changePct, pct.isFinite {
                            Text(TJFormat.signedPct(pct))
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundColor(tint(quote))
                        }
                        Spacer(minLength: 0)
                        Text("实时")
                            .font(.system(size: 10))
                            .foregroundColor(theme.ink3)
                    }

                    HStack(spacing: 12) {
                        detail("昨收", quote.prevClose)
                        detail("今开", quote.open)
                        detail("最高", quote.high)
                        detail("最低", quote.low)
                    }

                    if !quote.quoteTime.isEmpty || !quote.name.isEmpty {
                        Text([quote.name, quote.quoteTime, quote.source.isEmpty ? nil : "来源 \(quote.source)"]
                                .compactMap { $0 }
                                .filter { !$0.isEmpty }
                                .joined(separator: " · "))
                            .font(.system(size: 10))
                            .foregroundColor(theme.ink3)
                            .lineLimit(1)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("暂无行情")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(theme.ink2)
                    Text("当前价请手动填写。")
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink3)
                }
            }
        }
    }

    private func detail(_ label: String, _ value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10))
                .foregroundColor(theme.ink3)
            NumText(TJFormat.price(value), size: 12, weight: .regular, color: theme.ink2)
        }
    }

    private func tint(_ quote: Quote) -> Color {
        if quote.isUp { return theme.up }
        if quote.isDown { return theme.down }
        return theme.ink
    }
}
