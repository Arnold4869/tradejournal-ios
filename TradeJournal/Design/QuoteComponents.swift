import SwiftUI

/// 2.1.0 行情块：平铺的报价单，价格在左、涨跌在右，四列 OHLC 带竖线分隔。
struct TJQuotePanel: View {
    @Environment(\.theme) private var theme
    var quote: Quote?

    var body: some View {
        return TJSpan(padding: TJSpace.page, bottomRule: true) {
            if let quote = quote, quote.hasPrice {
                VStack(alignment: .leading, spacing: TJSpace.sm) {
                    HStack(alignment: .lastTextBaseline, spacing: TJSpace.sm) {
                        TJNum(TJFormat.price(quote.last), size: 24, weight: .bold, color: tint(quote))
                        if let pct = quote.changePct, pct.isFinite {
                            Text(TJFormat.signedPct(pct))
                                .font(TJType.number(13, weight: .medium))
                                .foregroundColor(tint(quote))
                        }
                        Spacer(minLength: 0)
                        Text("实时")
                            .font(TJType.label())
                            .tracking(0.5)
                            .foregroundColor(theme.ink3)
                    }

                    HStack(spacing: 0) {
                        detail("昨收", quote.prevClose)
                        Rectangle().fill(theme.divider).frame(width: 1, height: 26)
                        detail("今开", quote.open)
                        Rectangle().fill(theme.divider).frame(width: 1, height: 26)
                        detail("最高", quote.high)
                        Rectangle().fill(theme.divider).frame(width: 1, height: 26)
                        detail("最低", quote.low)
                    }

                    if !quote.quoteTime.isEmpty || !quote.name.isEmpty {
                        Text([quote.name, quote.quoteTime, quote.source.isEmpty ? nil : "来源 \(quote.source)"]
                                .compactMap { $0 }
                                .filter { !$0.isEmpty }
                                .joined(separator: " · "))
                            .font(TJType.micro())
                            .foregroundColor(theme.ink3)
                            .lineLimit(1)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("暂无行情")
                        .font(TJType.subheadMedium())
                        .foregroundColor(theme.ink2)
                    Text("当前价请手动填写。")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                }
            }
        }
    }

    private func detail(_ label: String, _ value: Double?) -> some View {
        return VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(TJType.label())
                .tracking(0.4)
                .foregroundColor(theme.ink3)
            TJNum(TJFormat.price(value), size: 12, weight: .regular, color: theme.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, TJSpace.sm)
    }

    private func tint(_ quote: Quote) -> Color {
        if quote.isUp { return theme.up }
        if quote.isDown { return theme.down }
        return theme.ink
    }
}

/// 紧凑行情文本：列表行里用，无行情显示「—」而不是 0。
struct TJQuoteLine: View {
    @Environment(\.theme) private var theme
    var quote: Quote?
    var size: CGFloat

    init(_ quote: Quote?, size: CGFloat = 12) {
        self.quote = quote
        self.size = size
    }

    var body: some View {
        return HStack(alignment: .firstTextBaseline, spacing: TJSpace.xs) {
            if let quote = quote, quote.hasPrice {
                TJNum(TJFormat.price(quote.last), size: size, weight: .semibold, color: tint(quote))
                if let pct = quote.changePct, pct.isFinite, pct != 0 {
                    Text(TJFormat.signedPct(pct))
                        .font(TJType.number(size - 2, weight: .regular))
                        .foregroundColor(tint(quote))
                }
            } else {
                Text("—")
                    .font(TJType.number(size, weight: .regular))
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
