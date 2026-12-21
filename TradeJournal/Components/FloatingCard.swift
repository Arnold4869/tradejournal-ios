import SwiftUI

// MARK: - Design constants
//
// Single source of truth for the approved card metrics. Every card in the app
// is a FloatingCard; nothing else draws a container.

enum TJLayout {
    /// Horizontal page inset on a 390pt-wide screen.
    static let cardMargin: CGFloat = 21
    static let cardRadius: CGFloat = 16
    static let cardSpacing: CGFloat = 12
    /// Whitespace between logical sections.
    static let sectionGap: CGFloat = 24
    static let cardPadding: CGFloat = 16
    static let innerSpacing: CGFloat = 10
}

/// The two-layer shadow from the spec: 0 2px 10px rgba(22,25,34,.055)
/// + 0 1px 2px rgba(22,25,34,.035). There is deliberately no stroke anywhere.
///
/// CSS blur radius maps to SwiftUI `radius` at about half the value, so the
/// spec's 10px blur is `radius: 5` and its 2px blur is `radius: 1`; the offsets
/// (0,2) and (0,1) carry over unchanged.
private let shadowColor = Color(.sRGB, red: 22.0 / 255.0, green: 25.0 / 255.0, blue: 34.0 / 255.0, opacity: 1.0)

struct FloatingCard<Content: View>: View {
    @Environment(\.theme) private var theme

    var padding: CGFloat
    var content: () -> Content

    init(padding: CGFloat = TJLayout.cardPadding, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.content = content
    }

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: TJLayout.cardRadius, style: .continuous)
                    .fill(theme.card)
            )
            .shadow(color: shadowColor.opacity(0.055), radius: 5, x: 0, y: 2)
            .shadow(color: shadowColor.opacity(0.035), radius: 1, x: 0, y: 1)
    }
}

// MARK: - Page scaffold

/// The standard page: theme ground, 21pt card margins, 12pt card spacing and
/// 24pt between sections. Used by every scrolling screen so the metrics cannot
/// drift from screen to screen.
struct PageScroll<Content: View>: View {
    @Environment(\.theme) private var theme

    var spacing: CGFloat
    var content: () -> Content

    init(spacing: CGFloat = TJLayout.cardSpacing, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                content()
            }
            .padding(.horizontal, TJLayout.cardMargin)
            .padding(.top, TJLayout.cardSpacing)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(theme.ground.ignoresSafeArea())
    }
}

/// A numbered stage heading: the circled number carries the hierarchy, not
/// decoration or colour bars.
struct SectionHeader: View {
    @Environment(\.theme) private var theme

    var number: Int
    var title: String
    var subtitle: String?

    init(_ number: Int, _ title: String, subtitle: String? = nil) {
        self.number = number
        self.title = title
        self.subtitle = subtitle
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ZStack {
                Circle()
                    .fill(theme.accent.opacity(0.12))
                    .frame(width: 22, height: 22)
                Text("\(number)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(theme.accent)
            }
            .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(theme.ink)
                if let subtitle = subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink3)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Unheaded section: just the 24pt separation, for the top block of a page.
struct TJSectionGroup<Content: View>: View {
    var content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TJLayout.cardSpacing) {
            content()
        }
        .padding(.top, TJLayout.sectionGap - TJLayout.cardSpacing)
    }
}

/// Wraps a group of cards with the 24pt gap that separates logical sections.
struct TJSection<Content: View>: View {
    var header: SectionHeader?
    var content: () -> Content

    init(_ header: SectionHeader?, @ViewBuilder content: @escaping () -> Content) {
        self.header = header
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: TJLayout.cardSpacing) {
            if let header = header {
                header
            }
            content()
        }
        .padding(.top, TJLayout.sectionGap - TJLayout.cardSpacing)
    }
}

/// 卡片标题。`onEdit` 非 nil 时右侧多一个小笔（1.18.0「就地编辑」）。
///
/// 小笔是**明确的一个按钮**，不是给整张卡片挂 `onTapGesture`：
/// 卡片里还有链接、菜单、按钮，整体点击会跟它们抢事件（1.15.0 的老坑）。
///
/// 命中区 30×30：字形只有 13pt，直接当按钮手指点不准（HIG 下限 30pt）。
/// 用 `frame(width:height:)` 而不是 padding：它参与布局，标题的可用宽度
/// 会按真实命中区算，不会被相邻元素叠住。
struct CardTitle: View {
    @Environment(\.theme) private var theme

    var text: String
    var trailing: String?
    /// 点小笔的动作。nil = 不显示小笔（成交流水 / 持仓盈亏 / 复盘都没有）。
    var onEdit: (() -> Void)?

    init(_ text: String, trailing: String? = nil, onEdit: (() -> Void)? = nil) {
        self.text = text
        self.trailing = trailing
        self.onEdit = onEdit
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(theme.ink)
            Spacer(minLength: 8)
            if let trailing = trailing, !trailing.isEmpty {
                Text(trailing)
                    .font(.system(size: 11))
                    .foregroundColor(theme.ink3)
            }
            // 小笔放在 trailing 之后：它是「去改这张卡」的入口，
            // 位置固定在行尾，几张卡的小笔才在同一条竖线上。
            if let onEdit = onEdit {
                Button(action: {
                    Haptics.tap()
                    onEdit()
                }) {
                    Image(systemName: "pencil")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(theme.ink3)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
                .accessibilityLabel("编辑\(text)")
            }
        }
    }
}

// MARK: - Small primitives

struct Hairline: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Rectangle()
            .fill(theme.divider)
            .frame(height: 0.5)
    }
}

/// A soft tinted label. Used for status, tags and mood; never as a left strip.
struct Pill: View {
    @Environment(\.theme) private var theme

    var text: String
    /// nil means "use the theme accent"; resolved inside `body`, never in init.
    var tint: Color?
    var filled: Bool

    init(_ text: String, tint: Color? = nil, filled: Bool = false) {
        self.text = text
        self.tint = tint
        self.filled = filled
    }

    var body: some View {
        let color = tint ?? theme.accent
        return Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(filled ? theme.card : color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                Capsule(style: .continuous)
                    .fill(filled ? color : color.opacity(0.12))
            )
    }
}

/// 紧凑版 T+0 标注（1.21.0，P1-3）。
///
/// 列表行里用：`Pill` 的 8pt 水平 padding + 11pt 字号在 390pt 下和
/// 19pt 名称、15pt 代码抢空间，最长组合「中国银行 sh600519 T+0」会把
/// 名称截断。紧凑版无水平 padding（只 4pt）、字号 10、等宽字，
/// `layoutPriority(0)` 排在名称(2)/代码(1)之后被挤的是它自己。
/// 详情页仍用完整 `Pill`（那里一行只有几个标签，不挤）。
/// `Pill` 现有签名不动——其它 12 处调用依赖它。
struct T0Tag: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Text("T+0")
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundColor(theme.accent)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(
                Capsule(style: .continuous)
                    .fill(theme.accent.opacity(0.12))
            )
            .layoutPriority(0)
    }
}

/// Status pill with a fixed semantic colour per status.
struct StatusPill: View {
    @Environment(\.theme) private var theme

    var status: String

    private var enumValue: PlanStatus? {
        return PlanStatus(rawValue: status)
    }

    private var tint: Color {
        switch enumValue {
        case .entered:
            return theme.accent
        case .planned:
            return theme.ink2
        case .reviewed:
            return theme.down
        case .closed:
            return theme.ink2
        case .cancelled:
            return theme.ink3
        default:
            return theme.ink3
        }
    }

    var body: some View {
        Pill(enumValue?.label ?? status, tint: tint, filled: enumValue == .entered)
    }
}

/// Monospaced number. Every price, amount and R in the app goes through this.
struct NumText: View {
    @Environment(\.theme) private var theme

    var text: String
    var size: CGFloat
    var weight: Font.Weight
    var color: Color?

    init(_ text: String, size: CGFloat = 13, weight: Font.Weight = .regular, color: Color? = nil) {
        self.text = text
        self.size = size
        self.weight = weight
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: weight, design: .monospaced))
            .foregroundColor(color ?? theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// Label above a number, the atom of every KPI grid.
struct MetricCell: View {
    @Environment(\.theme) private var theme

    var label: String
    var value: String
    var color: Color?
    var size: CGFloat

    init(_ label: String, _ value: String, color: Color? = nil, size: CGFloat = 15) {
        self.label = label
        self.value = value
        self.color = color
        self.size = size
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(theme.ink3)
                // 1.21.0（P1-2）：窄屏三格并排时，数字优先、标签可截断——
                // 标签缩放截断，值走 NumText（已有 lineLimit(1) +
                // minimumScaleFactor(0.7)）并给 layoutPriority 抢空间。
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            NumText(value, size: size, weight: .semibold, color: color)
                .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Label/value row for detail tables (buy point, stop, size...).
struct KeyValueRow: View {
    @Environment(\.theme) private var theme

    var key: String
    var value: String
    var mono: Bool
    var color: Color?

    init(_ key: String, _ value: String, mono: Bool = false, color: Color? = nil) {
        self.key = key
        self.value = value
        self.mono = mono
        self.color = color
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(key)
                .font(.system(size: 12))
                .foregroundColor(theme.ink3)
            Spacer(minLength: 8)
            if mono {
                NumText(value, size: 13, weight: .medium, color: color ?? theme.ink)
            } else {
                Text(value)
                    .font(.system(size: 13))
                    .foregroundColor(color ?? theme.ink)
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}

/// Semantic P&L colour: gain is red, loss is green (the approved palette).
extension Theme {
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

// MARK: - Buttons

/// The single primary button style: accent fill, 16pt radius, no border.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(theme.card)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: TJLayout.cardRadius, style: .continuous)
                    .fill(theme.accent.opacity(configuration.isPressed ? 0.8 : 1.0))
            )
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .foregroundColor(theme.accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: TJLayout.cardRadius, style: .continuous)
                    .fill(theme.accent.opacity(configuration.isPressed ? 0.2 : 0.1))
            )
    }
}

struct DestructiveButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .foregroundColor(theme.up)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: TJLayout.cardRadius, style: .continuous)
                    .fill(theme.up.opacity(configuration.isPressed ? 0.18 : 0.1))
            )
    }
}

// MARK: - Inline error banner

struct ErrorBanner: View {
    @Environment(\.theme) private var theme

    var message: String
    var retry: (() -> Void)?

    var body: some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(message)
                    .font(.system(size: 13))
                    .foregroundColor(theme.up)
                    .fixedSize(horizontal: false, vertical: true)
                if let retry = retry {
                    Button(action: retry) {
                        Text("重试")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
    }
}

/// Non-blocking confirmation / error text used inside forms.
struct InlineNotice: View {
    @Environment(\.theme) private var theme

    var message: String
    var isError: Bool

    init(_ message: String, isError: Bool = false) {
        self.message = message
        self.isError = isError
    }

    var body: some View {
        Text(message)
            .font(.system(size: 12))
            .foregroundColor(isError ? theme.up : theme.ink2)
            .fixedSize(horizontal: false, vertical: true)
    }
}
