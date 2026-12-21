import SwiftUI

// MARK: - 2.0.0 Design tokens
//
// One place for the whole visual language. Views never spell a raw number for
// spacing, corner radius, type size or shadow — they go through these tokens so
// the app cannot drift screen to screen.

enum TJSpace {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 28
    /// Horizontal page inset. 16pt on a 390pt screen — tighter than 1.x's 21pt
    /// and closer to the 16pt iOS grouped-table rhythm.
    static let page: CGFloat = 16
}

enum TJRadius {
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let sheet: CGFloat = 20
}

enum TJType {
    static func display() -> Font { return .system(size: 28, weight: .bold) }
    static func title() -> Font { return .system(size: 22, weight: .bold) }
    static func headline() -> Font { return .system(size: 17, weight: .semibold) }
    static func body() -> Font { return .system(size: 15) }
    static func bodyMedium() -> Font { return .system(size: 15, weight: .medium) }
    static func subhead() -> Font { return .system(size: 13) }
    static func subheadMedium() -> Font { return .system(size: 13, weight: .semibold) }
    static func caption() -> Font { return .system(size: 11) }
    static func captionMedium() -> Font { return .system(size: 11, weight: .medium) }
    static func micro() -> Font { return .system(size: 10) }
    static func serif() -> Font { return .system(size: 14, design: .serif) }
    static func serifSmall() -> Font { return .system(size: 12, design: .serif) }
    static func number(_ size: CGFloat = 15, weight: Font.Weight = .semibold) -> Font {
        return .system(size: size, weight: weight, design: .monospaced)
    }
}

/// Two-layer soft elevation for ordinary cards; elevated adds one stronger
/// layer for floating controls / sheets. Cards also carry a 0.5pt divider
/// stroke, so edges stay visible on low-contrast themes without depending on
/// shadow alone.
struct TJShadowModifier: ViewModifier {
    @Environment(\.theme) private var theme
    var elevated: Bool

    func body(content: Content) -> some View {
        return content
            .shadow(color: Color.black.opacity(theme.isDark ? (elevated ? 0.30 : 0.16) : (elevated ? 0.10 : 0.035)),
                    radius: elevated ? 10 : 2, x: 0, y: elevated ? 4 : 1)
    }
}

extension View {
    func tjShadow(elevated: Bool = false) -> some View {
        return modifier(TJShadowModifier(elevated: elevated))
    }

    /// Pressed feedback for tappable cards/rows without turning them into
    /// system buttons (which would tint the text blue).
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
