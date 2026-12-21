import SwiftUI

// MARK: - 2.1.0 Design tokens — "Ledger / 交易台账"
//
// 2.1.0 的视觉语言不是 2.0.0 的换色：内容区是直角连续的纸面/表面，
// 层级靠「通栏标题带 → 分组表头 → 带分隔线的行」三套不同的手段表达，
// 所有数字列共用固定列宽，跨行对齐。圆角只属于浮层与控件，不属于内容。

enum TJSpace {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let sm: CGFloat = 6
    static let md: CGFloat = 10
    static let lg: CGFloat = 14
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 28
    /// Horizontal page inset used by bands and form blocks.
    static let page: CGFloat = 12
    /// Vertical padding inside a list row / form row.
    static let rowV: CGFloat = 9
    /// Vertical padding inside a section band.
    static let bandV: CGFloat = 7
}

enum TJRadius {
    /// Content surfaces (sheets / rows / bands) are square. This is the rule.
    static let content: CGFloat = 0
    /// Small controls (fields, buttons, tags) get a 2pt edge, not a pill.
    static let control: CGFloat = 2
    /// Only modal/overlay shells get a visible radius.
    static let overlay: CGFloat = 12

    // Transitional names: keep compiling while screens migrate, but all of
    // them map onto the 2.1.0 language (no more 16pt card corners).
    static let sm: CGFloat = 2
    static let md: CGFloat = 2
    static let lg: CGFloat = 0
    static let sheet: CGFloat = 12
}

/// Fixed column widths shared by every list/table row. A number lives in the
/// same x column on every row because the width is declared here once.
enum TJGrid {
    static let gutter: CGFloat = 8
    static let rowH: CGFloat = 12
    /// Price column (last price + day change).
    static let quote: CGFloat = 70
    /// Money / P&L column.
    static let money: CGFloat = 80
    /// R multiple / weight / percent column.
    static let r: CGFloat = 44
    /// Watch signal / distance column.
    static let signal: CGFloat = 74
    /// Small aux column.
    static let aux: CGFloat = 44
    /// Trade price column.
    static let price: CGFloat = 72
    /// Trade quantity column.
    static let qty: CGFloat = 64
    /// Date column in logs/events.
    static let date: CGFloat = 78
    /// Form key column.
    static let label: CGFloat = 76
}

enum TJType {
    static func display() -> Font { return .system(size: 26, weight: .heavy) }
    static func title() -> Font { return .system(size: 20, weight: .bold) }
    static func headline() -> Font { return .system(size: 16, weight: .semibold) }
    static func body() -> Font { return .system(size: 14) }
    static func bodyMedium() -> Font { return .system(size: 14, weight: .medium) }
    static func subhead() -> Font { return .system(size: 13) }
    static func subheadMedium() -> Font { return .system(size: 13, weight: .semibold) }
    static func caption() -> Font { return .system(size: 11) }
    static func captionMedium() -> Font { return .system(size: 11, weight: .semibold) }
    static func micro() -> Font { return .system(size: 10) }
    static func label() -> Font { return .system(size: 10, weight: .semibold) }
    static func reading() -> Font { return .system(size: 14) }
    static func readingSmall() -> Font { return .system(size: 12) }

    // Names retained for the transitional screens; they now use the same
    // ledger sans-serif register as everything else.
    static func serif() -> Font { return .system(size: 14) }
    static func serifSmall() -> Font { return .system(size: 12) }

    static func number(_ size: CGFloat = 14, weight: Font.Weight = .semibold) -> Font {
        return .system(size: size, weight: weight, design: .monospaced)
    }
}

/// Content never floats on a drop shadow in 2.1.0. Only overlay shells may use
/// an elevation, and they do it with a hairline + one restrained shadow.
struct TJShadowModifier: ViewModifier {
    @Environment(\.theme) private var theme
    var elevated: Bool

    func body(content: Content) -> some View {
        if elevated {
            return content
                .shadow(color: Color.black.opacity(theme.isDark ? 0.45 : 0.14),
                        radius: 14, x: 0, y: 6)
        }
        return content
    }
}

extension View {
    func tjShadow(elevated: Bool = false) -> some View {
        return modifier(TJShadowModifier(elevated: elevated))
    }

    /// Pressed feedback for tappable rows without turning them into system
    /// buttons (which would tint the text blue).
    func tjPressable() -> some View {
        return modifier(TJPressableModifier())
    }
}

private struct TJPressableModifier: ViewModifier {
    func body(content: Content) -> some View {
        return content
            .contentShape(Rectangle())
    }
}

// MARK: - Semantic colours

extension Theme {
    /// 涨红跌绿的中性色口径：正数 up、负数 down、0 用正文色、缺失用弱化色。
    func pnlColor(_ value: Double?) -> Color {
        guard let value = value, value.isFinite else { return ink3 }
        if value > 0 { return up }
        if value < 0 { return down }
        return ink
    }

    func resultColor(_ result: String) -> Color {
        switch result {
        case "win": return up
        case "loss": return down
        case "open": return accent
        default: return ink2
        }
    }
}
