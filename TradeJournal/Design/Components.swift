import SwiftUI
import UIKit

// MARK: - 2.1.0 Ledger containers
//
// 三层结构，三种不同手段：
//   1. 页面区域  TJBand  —— 通栏底色带 + 左强调竖条 + 上下规则线
//   2. 分组成果  TJList  —— 连续表面 + 列头 + 带内缩的分隔线
//   3. 行        TJSpan  —— 直角、无描边、无阴影的平铺表面
// 内容区一律直角（TJRadius.content = 0），圆角只给浮层/控件。

/// Square, flat content surface. The replacement for a card: no corner radius,
/// no stroke box, no drop shadow. Optional hairline rules separate it from the
/// neighbouring band/list.
struct TJSpan<Content: View>: View {
    @Environment(\.theme) private var theme
    var padding: CGFloat
    var background: Color?
    var topRule: Bool
    var bottomRule: Bool
    var content: () -> Content

    init(padding: CGFloat = TJSpace.page, background: Color? = nil,
         topRule: Bool = false, bottomRule: Bool = false,
         @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.background = background
        self.topRule = topRule
        self.bottomRule = bottomRule
        self.content = content
    }

    var body: some View {
        return content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background ?? theme.card)
            .overlay(alignment: .top) {
                if topRule {
                    Rectangle().fill(theme.divider).frame(height: 1)
                }
            }
            .overlay(alignment: .bottom) {
                if bottomRule {
                    Rectangle().fill(theme.divider).frame(height: 1)
                }
            }
    }
}

/// Full-width section band. Level 1 of the hierarchy: a filled strip with an
/// accent tick, a tracked label and a hairline top/bottom — visually distinct
/// from both the group header and the rows.
struct TJBand: View {
    @Environment(\.theme) private var theme
    var title: String
    var subtitle: String?
    var trailing: String?

    init(_ title: String, subtitle: String? = nil, trailing: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        return HStack(alignment: .center, spacing: TJSpace.sm) {
            Rectangle()
                .fill(theme.accent)
                .frame(width: 3, height: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(TJType.subheadMedium())
                    .tracking(0.4)
                    .foregroundColor(theme.ink)
                    .lineLimit(1)
                if let subtitle = subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(TJType.micro())
                        .foregroundColor(theme.ink3)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: TJSpace.xs)
            if let trailing = trailing, !trailing.isEmpty {
                Text(trailing)
                    .font(TJType.number(10, weight: .medium))
                    .foregroundColor(theme.ink3)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, TJSpace.page)
        .padding(.vertical, TJSpace.bandV)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.band)
        .overlay(alignment: .top) {
            Rectangle().fill(theme.ink.opacity(0.30)).frame(height: 1)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.divider).frame(height: 1)
        }
    }
}

/// Continuous surface that holds a stack of full-bleed rows or table lines.
struct TJList<Content: View>: View {
    @Environment(\.theme) private var theme
    var topRule: Bool
    var bottomRule: Bool
    var content: () -> Content

    init(topRule: Bool = true, bottomRule: Bool = true,
         @ViewBuilder content: @escaping () -> Content) {
        self.topRule = topRule
        self.bottomRule = bottomRule
        self.content = content
    }

    var body: some View {
        return VStack(spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.card)
        .overlay(alignment: .top) {
            if topRule {
                Rectangle().fill(theme.divider).frame(height: 1)
            }
        }
        .overlay(alignment: .bottom) {
            if bottomRule {
                Rectangle().fill(theme.divider).frame(height: 1)
            }
        }
    }
}

struct TJRule: View {
    @Environment(\.theme) private var theme

    var body: some View {
        return Rectangle()
            .fill(theme.divider)
            .frame(height: 1)
    }
}

/// Rule between rows, inset to the row's text origin so the left edge stays a
/// clean vertical line down the list.
struct TJRowDivider: View {
    @Environment(\.theme) private var theme

    var body: some View {
        return Rectangle()
            .fill(theme.divider)
            .frame(height: 1)
            .padding(.leading, TJSpace.page)
    }
}

/// A right- or left-aligned numeric cell with a fixed width. Every list row
/// puts its numbers through this so the same metric sits at the same x on
/// every row.
struct TJStackedCell: View {
    @Environment(\.theme) private var theme
    var primary: String
    var primaryColor: Color?
    var secondary: String?
    var secondaryColor: Color?
    var width: CGFloat
    var alignLeading: Bool
    var primarySize: CGFloat
    var primaryWeight: Font.Weight
    var secondarySize: CGFloat

    init(primary: String, primaryColor: Color? = nil, secondary: String? = nil,
         secondaryColor: Color? = nil, width: CGFloat, alignLeading: Bool = false,
         primarySize: CGFloat = 13, primaryWeight: Font.Weight = .semibold,
         secondarySize: CGFloat = 10) {
        self.primary = primary
        self.primaryColor = primaryColor
        self.secondary = secondary
        self.secondaryColor = secondaryColor
        self.width = width
        self.alignLeading = alignLeading
        self.primarySize = primarySize
        self.primaryWeight = primaryWeight
        self.secondarySize = secondarySize
    }

    var body: some View {
        return VStack(alignment: alignLeading ? .leading : .trailing, spacing: 1) {
            TJNum(primary, size: primarySize, weight: primaryWeight,
                  color: primaryColor ?? theme.ink)
            if let secondary = secondary, !secondary.isEmpty {
                Text(secondary)
                    .font(TJType.number(secondarySize, weight: .regular))
                    .foregroundColor(secondaryColor ?? theme.ink3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
        }
        .frame(width: width, alignment: alignLeading ? .leading : .trailing)
    }
}

/// Group-header strip (level 2 of the hierarchy): hairline row with small
/// tracked labels. Column widths are identical to the rows below, so every
/// number lines up under its label across rows.
struct TJTableHeader: View {
    @Environment(\.theme) private var theme
    var leadingTitle: String
    var columns: [(String, CGFloat)]

    init(_ leadingTitle: String, columns: [(String, CGFloat)]) {
        self.leadingTitle = leadingTitle
        self.columns = columns
    }

    var body: some View {
        return HStack(spacing: 0) {
            Text(leadingTitle)
                .font(TJType.label())
                .tracking(0.5)
                .foregroundColor(theme.ink3)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, TJGrid.gutter)
            ForEach(columns.indices, id: \.self) { index in
                TJColumnLabel(columns[index].0, width: columns[index].1)
            }
        }
        .padding(.horizontal, TJSpace.page)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.card)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.divider).frame(height: 1)
        }
    }
}

/// Column heading cell used in the group-header strip above a list.
struct TJColumnLabel: View {
    @Environment(\.theme) private var theme
    var text: String
    var width: CGFloat
    var alignLeading: Bool

    init(_ text: String, width: CGFloat, alignLeading: Bool = false) {
        self.text = text
        self.width = width
        self.alignLeading = alignLeading
    }

    var body: some View {
        return Text(text)
            .font(TJType.label())
            .tracking(0.5)
            .foregroundColor(theme.ink3)
            .lineLimit(1)
            .frame(width: width, alignment: alignLeading ? .leading : .trailing)
    }
}

// MARK: - Legacy surfaces (kept only until every screen migrates)

/// Transitional wrapper. It is already square, flat and shadowless — the
/// 2.0.0 card geometry is gone — and will be removed in stage 8 once every
/// view uses TJSpan/TJList/TJBand.
struct TJCard<Content: View>: View {
    @Environment(\.theme) private var theme
    var padding: CGFloat
    var background: Color?
    var elevated: Bool
    var content: () -> Content

    init(padding: CGFloat = TJSpace.page, background: Color? = nil,
         elevated: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.padding = padding
        self.background = background
        self.elevated = elevated
        self.content = content
    }

    var body: some View {
        return content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background ?? theme.card)
            .overlay(alignment: .top) {
                Rectangle().fill(theme.divider).frame(height: 1)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(theme.divider).frame(height: 1)
            }
    }
}

/// Full-bleed scroll page. Content blocks carry their own inner insets so
/// bands and rules can run edge to edge.
struct TJPage<Content: View>: View {
    @Environment(\.theme) private var theme
    var inset: CGFloat
    var topPadding: CGFloat
    var content: () -> Content

    init(inset: CGFloat = 0, topPadding: CGFloat = 0,
         @ViewBuilder content: @escaping () -> Content) {
        self.inset = inset
        self.topPadding = topPadding
        self.content = content
    }

    var body: some View {
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(.horizontal, inset)
            .padding(.top, topPadding)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(theme.ground.ignoresSafeArea())
    }
}

struct TJDivider: View {
    @Environment(\.theme) private var theme

    var body: some View {
        return Rectangle()
            .fill(theme.divider)
            .frame(height: 1)
    }
}

/// Transitional section header; new screens use `TJBand`.
struct TJSec<Content: View>: View {
    @Environment(\.theme) private var theme
    var title: String
    var subtitle: String?
    var trailing: String?
    var content: () -> Content

    init(_ title: String, subtitle: String? = nil, trailing: String? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
        self.content = content
    }

    var body: some View {
        return VStack(alignment: .leading, spacing: 0) {
            TJBand(title, subtitle: subtitle, trailing: trailing)
            content()
        }
    }
}

struct TJBlock<Content: View>: View {
    var content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        return VStack(alignment: .leading, spacing: 0) {
            content()
        }
    }
}

struct TJCardTitle: View {
    @Environment(\.theme) private var theme
    var text: String
    var trailing: String?
    var onEdit: (() -> Void)?

    init(_ text: String, trailing: String? = nil, onEdit: (() -> Void)? = nil) {
        self.text = text
        self.trailing = trailing
        self.onEdit = onEdit
    }

    var body: some View {
        return HStack(alignment: .center, spacing: TJSpace.sm) {
            Text(text)
                .font(TJType.subheadMedium())
                .tracking(0.3)
                .foregroundColor(theme.ink)
            Spacer(minLength: TJSpace.xs)
            if let trailing = trailing, !trailing.isEmpty {
                Text(trailing)
                    .font(TJType.number(10, weight: .medium))
                    .foregroundColor(theme.ink3)
            }
            if let onEdit = onEdit {
                TJPencilButton(label: "编辑\(text)", action: onEdit)
            }
        }
    }
}

// MARK: - Text / metrics

struct TJNum: View {
    @Environment(\.theme) private var theme
    var text: String
    var size: CGFloat
    var weight: Font.Weight
    var color: Color?

    init(_ text: String, size: CGFloat = 14, weight: Font.Weight = .semibold, color: Color? = nil) {
        self.text = text
        self.size = size
        self.weight = weight
        self.color = color
    }

    var body: some View {
        return Text(text)
            .font(TJType.number(size, weight: weight))
            .foregroundColor(color ?? theme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

struct TJStat: View {
    @Environment(\.theme) private var theme
    var label: String
    var value: String
    var color: Color?
    var size: CGFloat

    init(_ label: String, _ value: String, color: Color? = nil, size: CGFloat = 14) {
        self.label = label
        self.value = value
        self.color = color
        self.size = size
    }

    var body: some View {
        return VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(TJType.label())
                .tracking(0.4)
                .foregroundColor(theme.ink3)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            TJNum(value, size: size, weight: .semibold, color: color)
                .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TJKVRow: View {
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
        return HStack(alignment: .firstTextBaseline, spacing: TJSpace.md) {
            Text(key)
                .font(TJType.caption())
                .foregroundColor(theme.ink3)
            Spacer(minLength: TJSpace.sm)
            if mono {
                TJNum(value, size: 12, weight: .medium, color: color ?? theme.ink)
            } else {
                Text(value)
                    .font(TJType.subhead())
                    .foregroundColor(color ?? theme.ink)
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}

// MARK: - Badges

struct TJPill: View {
    @Environment(\.theme) private var theme
    var text: String
    var tint: Color?
    var filled: Bool

    init(_ text: String, tint: Color? = nil, filled: Bool = false) {
        self.text = text
        self.tint = tint
        self.filled = filled
    }

    var body: some View {
        let color: Color = tint ?? theme.accent
        return Text(text)
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.2)
            .foregroundColor(filled ? theme.card : color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: TJRadius.control, style: .circular)
                    .fill(filled ? color : color.opacity(0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: TJRadius.control, style: .circular)
                    .stroke(filled ? Color.clear : color.opacity(0.28), lineWidth: 1)
            )
            .lineLimit(1)
    }
}

struct TJT0Tag: View {
    @Environment(\.theme) private var theme

    var body: some View {
        return Text("T+0")
            .font(.system(size: 9, weight: .semibold, design: .monospaced))
            .foregroundColor(theme.accent)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(
                RoundedRectangle(cornerRadius: TJRadius.control, style: .circular)
                    .fill(theme.accent.opacity(0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: TJRadius.control, style: .circular)
                    .stroke(theme.accent.opacity(0.25), lineWidth: 1)
            )
            .layoutPriority(0)
    }
}

struct TJStatusBadge: View {
    @Environment(\.theme) private var theme
    var status: String

    private var enumValue: PlanStatus? {
        return PlanStatus(rawValue: status)
    }

    private var tint: Color {
        switch enumValue {
        case .entered: return theme.accent
        case .reviewed: return theme.down
        case .cancelled: return theme.ink3
        default: return theme.ink2
        }
    }

    var body: some View {
        return TJPill(enumValue?.label ?? status, tint: tint, filled: enumValue == .entered)
    }
}

// MARK: - Buttons

struct TJPrimaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        return configuration.label
            .font(TJType.bodyMedium())
            .foregroundColor(theme.card)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: TJRadius.control, style: .circular)
                    .fill(theme.ink.opacity(configuration.isPressed ? 0.78 : 1.0))
            )
    }
}

struct TJSecondaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        return configuration.label
            .font(TJType.bodyMedium())
            .foregroundColor(theme.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: TJRadius.control, style: .circular)
                    .fill(configuration.isPressed ? theme.band : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: TJRadius.control, style: .circular)
                    .stroke(theme.divider, lineWidth: 1)
            )
    }
}

struct TJDangerButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        return configuration.label
            .font(TJType.bodyMedium())
            .foregroundColor(theme.up)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: TJRadius.control, style: .circular)
                    .fill(theme.up.opacity(configuration.isPressed ? 0.16 : 0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: TJRadius.control, style: .circular)
                    .stroke(theme.up.opacity(0.35), lineWidth: 1)
            )
    }
}

struct TJGhostButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        return configuration.label
            .font(TJType.subheadMedium())
            .foregroundColor(theme.accent.opacity(configuration.isPressed ? 0.6 : 1.0))
            .padding(.vertical, TJSpace.xs)
    }
}

struct TJIconButton: View {
    @Environment(\.theme) private var theme
    var systemName: String
    var label: String
    var tint: Color?
    var action: () -> Void

    init(_ systemName: String, label: String, tint: Color? = nil, action: @escaping () -> Void) {
        self.systemName = systemName
        self.label = label
        self.tint = tint
        self.action = action
    }

    var body: some View {
        return Button(action: {
            Haptics.tap()
            action()
        }) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(tint ?? theme.ink2)
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(label)
    }
}

struct TJPencilButton: View {
    @Environment(\.theme) private var theme
    var label: String
    var action: () -> Void

    init(label: String, action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }

    var body: some View {
        return Button(action: {
            Haptics.tap()
            action()
        }) {
            Image(systemName: "pencil")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(theme.ink3)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(label)
    }
}

// MARK: - Inputs

struct TJField: View {
    @Environment(\.theme) private var theme
    var label: String
    var placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType
    var multiline: Bool
    var tag: String
    var hint: String?

    init(_ label: String, placeholder: String = "", text: Binding<String>,
         keyboard: UIKeyboardType = .default, multiline: Bool = false,
         tag: String = "", hint: String? = nil) {
        self.label = label
        self.placeholder = placeholder
        self._text = text
        self.keyboard = keyboard
        self.multiline = multiline
        self.tag = tag
        self.hint = hint
    }

    var body: some View {
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: TJSpace.xs) {
                Text(label)
                    .font(TJType.label())
                    .tracking(0.5)
                    .foregroundColor(theme.ink3)
                if !tag.isEmpty {
                    Text(tag)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(theme.accent)
                        .padding(.horizontal, 3)
                        .padding(.vertical, 1)
                        .background(Rectangle().fill(theme.accent.opacity(0.12)))
                }
                Spacer(minLength: 0)
            }
            Group {
                if multiline {
                    ZStack(alignment: .topLeading) {
                        if text.isEmpty {
                            Text(placeholder)
                                .font(TJType.subhead())
                                .foregroundColor(theme.ink3)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 8)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: $text)
                            .font(TJType.subhead())
                            .foregroundColor(theme.ink)
                            .frame(minHeight: 64)
                            .padding(4)
                    }
                } else {
                    TextField(placeholder, text: $text)
                        .font(TJType.subhead())
                        .foregroundColor(theme.ink)
                        .keyboardType(keyboard)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 9)
                }
            }
            .background(Rectangle().fill(theme.ground))
            .overlay(Rectangle().stroke(theme.divider, lineWidth: 1))
            if let hint = hint, !hint.isEmpty {
                Text(hint)
                    .font(TJType.micro())
                    .foregroundColor(theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Segmented control (underline tab strip)

struct TJSegmented<T: Hashable>: View {
    @Environment(\.theme) private var theme
    var items: [T]
    var label: (T) -> String
    @Binding var selection: T

    var body: some View {
        return HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                segment(item)
            }
        }
        .background(theme.card)
        .overlay(alignment: .bottom) {
            Rectangle().fill(theme.divider).frame(height: 1)
        }
    }

    private func segment(_ item: T) -> some View {
        let selected = selection == item
        return Button(action: {
            if !selected { Haptics.select() }
            selection = item
        }) {
            VStack(spacing: 0) {
                Text(label(item))
                    .font(.system(size: 12, weight: selected ? .bold : .regular))
                    .foregroundColor(selected ? theme.ink : theme.ink3)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .lineLimit(1)
                Rectangle()
                    .fill(selected ? theme.accent : Color.clear)
                    .frame(height: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Feedback states (restyled again in stage 8)

struct TJNotice: View {
    @Environment(\.theme) private var theme
    var message: String
    var isError: Bool

    init(_ message: String, isError: Bool = false) {
        self.message = message
        self.isError = isError
    }

    var body: some View {
        let bar: Color = isError ? theme.up : theme.accent
        return HStack(alignment: .top, spacing: TJSpace.sm) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "info.circle")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(bar)
                .padding(.top, 1)
            Text(message)
                .font(TJType.caption())
                .foregroundColor(isError ? theme.up : theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .padding(.leading, 12)
        .padding(.trailing, TJSpace.page)
        .background(bar.opacity(0.08))
        .overlay(alignment: .leading) {
            Rectangle().fill(bar).frame(width: 3)
        }
        .overlay(alignment: .top) {
            Rectangle().fill(bar.opacity(0.25)).frame(height: 1)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(bar.opacity(0.25)).frame(height: 1)
        }
    }
}

struct TJErrorState: View {
    @Environment(\.theme) private var theme
    var message: String
    var retry: (() -> Void)?

    var body: some View {
        return TJCard {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                Text("加载失败")
                    .font(TJType.headline())
                    .foregroundColor(theme.ink)
                Text(message)
                    .font(TJType.subhead())
                    .foregroundColor(theme.up)
                    .fixedSize(horizontal: false, vertical: true)
                if let retry = retry {
                    Button(action: retry) {
                        Text("重试")
                    }
                    .buttonStyle(TJSecondaryButtonStyle())
                }
            }
        }
    }
}

struct TJEmptyState: View {
    @Environment(\.theme) private var theme
    var icon: String
    var title: String
    var message: String
    var actionTitle: String?
    var action: (() -> Void)?

    init(icon: String, title: String, message: String,
         actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.icon = icon
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        return TJCard {
            VStack(alignment: .leading, spacing: TJSpace.sm) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundColor(theme.ink3)
                Text(title)
                    .font(TJType.headline())
                    .foregroundColor(theme.ink)
                Text(message)
                    .font(TJType.subhead())
                    .foregroundColor(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle = actionTitle, let action = action {
                    Button(action: action) {
                        Text(actionTitle)
                    }
                    .buttonStyle(TJSecondaryButtonStyle())
                    .padding(.top, TJSpace.xs)
                }
            }
        }
    }
}

struct TJSkeletonBlock: View {
    @Environment(\.theme) private var theme
    var height: CGFloat
    @State private var pulse = false

    var body: some View {
        return Rectangle()
            .fill(theme.ink3.opacity(pulse ? 0.10 : 0.18))
            .frame(height: height)
            .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)
            .onAppear {
                pulse = true
            }
    }
}

struct TJLoading: View {
    var count: Int
    var height: CGFloat

    init(count: Int = 3, height: CGFloat = 96) {
        self.count = count
        self.height = height
    }

    var body: some View {
        return VStack(spacing: 1) {
            ForEach(0..<count, id: \.self) { _ in
                TJCard {
                    VStack(alignment: .leading, spacing: TJSpace.sm) {
                        TJSkeletonBlock(height: 14)
                        TJSkeletonBlock(height: 10)
                        TJSkeletonBlock(height: 10)
                    }
                }
            }
        }
    }
}

// MARK: - Chips / checklist / psych

struct TJChipPicker: View {
    @Environment(\.theme) private var theme
    var tags: [String]
    var selection: [String]
    var onToggle: (String) -> Void

    private let columns = [GridItem(.adaptive(minimum: 66), spacing: TJSpace.sm)]

    var body: some View {
        return LazyVGrid(columns: columns, alignment: .leading, spacing: TJSpace.sm) {
            ForEach(tags, id: \.self) { tag in
                let selected = selection.contains(tag)
                Button(action: {
                    onToggle(tag)
                }) {
                    Text(tag)
                        .font(.system(size: 11, weight: selected ? .semibold : .regular))
                        .foregroundColor(selected ? theme.accent : theme.ink2)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: TJRadius.control, style: .circular)
                                .fill(selected ? theme.accent.opacity(0.13) : theme.ground)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: TJRadius.control, style: .circular)
                                .stroke(selected ? theme.accent.opacity(0.55) : theme.divider, lineWidth: 1)
                        )
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }
}

struct TJFlowTags: View {
    @Environment(\.theme) private var theme
    var tags: [String]

    private let columns = [GridItem(.adaptive(minimum: 64), spacing: TJSpace.sm)]

    var body: some View {
        return LazyVGrid(columns: columns, alignment: .leading, spacing: TJSpace.sm) {
            ForEach(tags, id: \.self) { tag in
                Text(tag)
                    .font(TJType.micro())
                    .foregroundColor(theme.up)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: TJRadius.control, style: .circular)
                            .fill(theme.up.opacity(0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: TJRadius.control, style: .circular)
                            .stroke(theme.up.opacity(0.20), lineWidth: 1)
                    )
            }
        }
    }
}

struct TJChecklist: View {
    @Environment(\.theme) private var theme
    var items: [CheckItem]
    var values: [String: Bool]
    var onChange: (String, Bool) -> Void

    var body: some View {
        return VStack(alignment: .leading, spacing: 0) {
            if items.isEmpty {
                Text("这套策略没有配置入场条件。")
                    .font(TJType.subhead())
                    .foregroundColor(theme.ink3)
                    .padding(.vertical, 4)
            }
            ForEach(Array(items.enumerated()), id: \.element.id) { pair in
                let item = pair.element
                let on = values[item.key] ?? false
                if pair.offset > 0 { TJRule() }
                Button(action: {
                    Haptics.select()
                    onChange(item.key, !on)
                }) {
                    HStack(alignment: .top, spacing: TJSpace.sm) {
                        Image(systemName: on ? "checkmark.square.fill" : "square")
                            .font(.system(size: 15))
                            .foregroundColor(on ? theme.accent : theme.ink3)
                        Text(item.label.isEmpty ? item.key : item.label)
                            .font(TJType.subhead())
                            .foregroundColor(theme.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }
}

private struct TJPsychRow: View {
    @Environment(\.theme) private var theme
    var check: CheckItem
    var answer: PsychAnswer
    var onChange: (String, Bool, String) -> Void
    @State private var note: String

    init(check: CheckItem, answer: PsychAnswer, onChange: @escaping (String, Bool, String) -> Void) {
        self.check = check
        self.answer = answer
        self.onChange = onChange
        self._note = State(initialValue: answer.note)
    }

    var body: some View {
        return VStack(alignment: .leading, spacing: TJSpace.sm) {
            Button(action: {
                Haptics.select()
                onChange(check.key, !answer.checked, note)
            }) {
                HStack(alignment: .top, spacing: TJSpace.sm) {
                    Image(systemName: answer.checked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .foregroundColor(answer.checked ? theme.down : theme.ink3)
                    Text(check.label.isEmpty ? check.key : check.label)
                        .font(TJType.subhead())
                        .foregroundColor(theme.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())

            TextField("补充说明（可选）", text: $note, onCommit: {
                onChange(check.key, answer.checked, note)
            })
                .font(TJType.caption())
                .foregroundColor(theme.ink)
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(Rectangle().fill(theme.ground))
                .overlay(Rectangle().stroke(theme.divider, lineWidth: 1))
        }
    }
}

struct TJPsychChecks: View {
    @Environment(\.theme) private var theme
    var checks: [CheckItem]
    var answers: [String: PsychAnswer]
    var onChange: (String, Bool, String) -> Void

    var body: some View {
        return VStack(alignment: .leading, spacing: TJSpace.md) {
            if checks.isEmpty {
                Text("这套策略没有配置心理自检项。")
                    .font(TJType.subhead())
                    .foregroundColor(theme.ink3)
            }
            ForEach(Array(checks.enumerated()), id: \.element.id) { pair in
                let check = pair.element
                if pair.offset > 0 { TJRule() }
                TJPsychRow(check: check,
                           answer: answers[check.key] ?? PsychAnswer(checked: false, note: ""),
                           onChange: onChange)
            }
        }
    }
}

struct TJAnswersView: View {
    @Environment(\.theme) private var theme
    var answers: [String: PsychAnswer]
    var checklist: [String: Bool]
    var labels: [String: String]

    var body: some View {
        return VStack(alignment: .leading, spacing: TJSpace.xs) {
            if answers.isEmpty && checklist.isEmpty {
                Text("未填写心理自检。")
                    .font(TJType.subhead())
                    .foregroundColor(theme.ink3)
            }
            ForEach(answers.keys.sorted(), id: \.self) { key in
                let answer = answers[key] ?? PsychAnswer(checked: false, note: "")
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(answer.checked ? "✓" : "✗")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(answer.checked ? theme.down : theme.up)
                    Text(labels[key] ?? key)
                        .font(TJType.subhead())
                        .foregroundColor(theme.ink)
                    if !answer.note.isEmpty {
                        Text("— \(answer.note)")
                            .font(TJType.subhead())
                            .foregroundColor(theme.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
            }
            ForEach(checklist.keys.sorted(), id: \.self) { key in
                let on = checklist[key] ?? false
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(on ? "✓" : "✗")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(on ? theme.down : theme.up)
                    Text(labels[key] ?? key)
                        .font(TJType.subhead())
                        .foregroundColor(theme.ink2)
                    Spacer(minLength: 0)
                }
            }
        }
    }
}
