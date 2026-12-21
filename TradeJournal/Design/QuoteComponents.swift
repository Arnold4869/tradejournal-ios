import SwiftUI

/// 2.0.0 行情面板：大号现价 + 涨跌 + 当日四个价格，全部来自服务端 Quote。
struct TJQuotePanel: View {
    @Environment(\.theme) private var theme
    var quote: Quote?

    var body: some View {
        return TJCard {
            if let quote = quote, quote.hasPrice {
                VStack(alignment: .leading, spacing: TJSpace.sm) {
                    HStack(alignment: .firstTextBaseline, spacing: TJSpace.sm) {
                        TJNum(TJFormat.price(quote.last), size: 26, weight: .bold, color: tint(quote))
                        if let pct = quote.changePct, pct.isFinite {
                            Text(TJFormat.signedPct(pct))
                                .font(TJType.number(14, weight: .regular))
                                .foregroundColor(tint(quote))
                        }
                        Spacer(minLength: 0)
                        Text("实时")
                            .font(TJType.micro())
                            .foregroundColor(theme.ink3)
                    }

                    HStack(spacing: TJSpace.md) {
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
                            .font(TJType.micro())
                            .foregroundColor(theme.ink3)
                            .lineLimit(1)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: TJSpace.xs) {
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
        return VStack(alignment: .leading, spacing: TJSpace.xxs) {
            Text(label)
                .font(TJType.micro())
                .foregroundColor(theme.ink3)
            TJNum(TJFormat.price(value), size: 12, weight: .regular, color: theme.ink2)
        }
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

    init(_ quote: Quote?, size: CGFloat = 13) {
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
