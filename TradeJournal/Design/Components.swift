import SwiftUI
import UIKit

// MARK: - Surfaces

/// The one container shape of 2.0.0: card fill + 0.5pt divider stroke + soft
/// shadow. `background` lets the frozen snapshot card reuse the same geometry
/// with the dedicated snapshot colour.
struct TJCard<Content: View>: View {
    @Environment(\.theme) private var theme
    var padding: CGFloat
    var background: Color?
    var elevated: Bool
    var content: () -> Content

    init(padding: CGFloat = TJSpace.lg, background: Color? = nil,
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
            .background(
                RoundedRectangle(cornerRadius: TJRadius.lg, style: .continuous)
                    .fill(background ?? theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: TJRadius.lg, style: .continuous)
                    .stroke(theme.divider, lineWidth: 0.5)
            )
            .tjShadow(elevated: elevated)
    }
}

struct TJPage<Content: View>: View {
    @Environment(\.theme) private var theme
    var spacing: CGFloat
    var content: () -> Content

    init(spacing: CGFloat = TJSpace.md, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        return ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                content()
            }
            .padding(.horizontal, TJSpace.page)
            .padding(.top, TJSpace.md)
            .padding(.bottom, 36)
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
            .frame(height: 0.5)
    }
}

/// Section heading without the numbered circles of 1.x: a quiet label, an
/// optional subtitle, and optional trailing text. Spacing carries hierarchy.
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
        return VStack(alignment: .leading, spacing: TJSpace.sm) {
            HStack(alignment: .firstTextBaseline, spacing: TJSpace.sm) {
                VStack(alignment: .leading, spacing: TJSpace.xxs) {
                    Text(title)
                        .font(TJType.subheadMedium())
                        .foregroundColor(theme.ink)
                    if let subtitle = subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(TJType.caption())
                            .foregroundColor(theme.ink3)
                    }
                }
                Spacer(minLength: TJSpace.xs)
                if let trailing = trailing, !trailing.isEmpty {
                    Text(trailing)
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                }
            }
            .padding(.horizontal, 2)
            content()
        }
        .padding(.top, TJSpace.sm)
    }
}

/// Unheaded group used for the top block of a page.
struct TJBlock<Content: View>: View {
    var content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        return VStack(alignment: .leading, spacing: TJSpace.md) {
            content()
        }
        .padding(.top, TJSpace.sm)
    }
}

/// Card title with optional trailing text and an optional pencil entry.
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
                .font(TJType.headline())
                .foregroundColor(theme.ink)
            Spacer(minLength: TJSpace.xs)
            if let trailing = trailing, !trailing.isEmpty {
                Text(trailing)
                    .font(TJType.caption())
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

    init(_ text: String, size: CGFloat = 15, weight: Font.Weight = .semibold, color: Color? = nil) {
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

    init(_ label: String, _ value: String, color: Color? = nil, size: CGFloat = 15) {
        self.label = label
        self.value = value
        self.color = color
        self.size = size
    }

    var body: some View {
        return VStack(alignment: .leading, spacing: TJSpace.xxs + 1) {
            Text(label)
                .font(TJType.caption())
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
                TJNum(value, size: 13, weight: .medium, color: color ?? theme.ink)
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
            .foregroundColor(filled ? theme.card : color)
            .padding(.horizontal, TJSpace.sm)
            .padding(.vertical, 3)
            .background(Capsule(style: .continuous).fill(filled ? color : color.opacity(0.12)))
            .lineLimit(1)
    }
}

struct TJT0Tag: View {
    @Environment(\.theme) private var theme

    var body: some View {
        return Text("T+0")
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundColor(theme.accent)
            .padding(.horizontal, TJSpace.xs)
            .padding(.vertical, 2)
            .background(Capsule(style: .continuous).fill(theme.accent.opacity(0.12)))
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
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: TJRadius.md, style: .continuous)
                    .fill(theme.accent.opacity(configuration.isPressed ? 0.82 : 1.0))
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
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: TJRadius.md, style: .continuous)
                    .fill(theme.ground.opacity(configuration.isPressed ? 0.65 : 1.0))
            )
            .overlay(
                RoundedRectangle(cornerRadius: TJRadius.md, style: .continuous)
                    .stroke(theme.divider, lineWidth: 0.5)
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
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: TJRadius.md, style: .continuous)
                    .fill(theme.up.opacity(configuration.isPressed ? 0.18 : 0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: TJRadius.md, style: .continuous)
                    .stroke(theme.up.opacity(0.18), lineWidth: 0.5)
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
                .frame(width: 36, height: 36)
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
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(theme.ink3)
                .frame(width: 32, height: 32)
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
        return VStack(alignment: .leading, spacing: TJSpace.xs + 2) {
            HStack(spacing: TJSpace.xs) {
                Text(label)
                    .font(TJType.captionMedium())
                    .foregroundColor(theme.ink2)
                if !tag.isEmpty {
                    Text(tag)
                        .font(TJType.micro())
                        .foregroundColor(theme.ink3)
                        .padding(.horizontal, TJSpace.xs)
                        .padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(theme.ground))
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
                                .padding(.horizontal, TJSpace.sm + 2)
                                .padding(.vertical, TJSpace.sm + 1)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: $text)
                            .font(TJType.subhead())
                            .foregroundColor(theme.ink)
                            .frame(minHeight: 76)
                            .padding(TJSpace.xs)
                    }
                } else {
                    TextField(placeholder, text: $text)
                        .font(TJType.subhead())
                        .foregroundColor(theme.ink)
                        .keyboardType(keyboard)
                        .padding(.horizontal, TJSpace.sm + 2)
                        .padding(.vertical, 10)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: TJRadius.sm + 2, style: .continuous)
                    .fill(theme.ground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: TJRadius.sm + 2, style: .continuous)
                    .stroke(theme.divider, lineWidth: 0.5)
            )
            if let hint = hint, !hint.isEmpty {
                Text(hint)
                    .font(TJType.caption())
                    .foregroundColor(theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Segmented control

struct TJSegmented<T: Hashable>: View {
    @Environment(\.theme) private var theme
    var items: [T]
    var label: (T) -> String
    @Binding var selection: T

    var body: some View {
        return HStack(spacing: TJSpace.xs) {
            ForEach(items, id: \.self) { item in
                segment(item)
            }
        }
        .padding(TJSpace.xs)
        .background(
            RoundedRectangle(cornerRadius: TJRadius.md, style: .continuous)
                .fill(theme.ground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: TJRadius.md, style: .continuous)
                .stroke(theme.divider, lineWidth: 0.5)
        )
    }

    private func segment(_ item: T) -> some View {
        let selected = selection == item
        return Button(action: {
            if !selected { Haptics.select() }
            selection = item
        }) {
            Text(label(item))
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? theme.card : theme.ink2)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: TJRadius.sm, style: .continuous)
                        .fill(selected ? theme.accent : Color.clear)
                )
                .lineLimit(1)
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Feedback states

struct TJNotice: View {
    @Environment(\.theme) private var theme
    var message: String
    var isError: Bool

    init(_ message: String, isError: Bool = false) {
        self.message = message
        self.isError = isError
    }

    var body: some View {
        return HStack(alignment: .top, spacing: TJSpace.sm) {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "info.circle")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(isError ? theme.up : theme.accent)
                .padding(.top, 1)
            Text(message)
                .font(TJType.subhead())
                .foregroundColor(isError ? theme.up : theme.ink2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(TJSpace.md)
        .background(
            RoundedRectangle(cornerRadius: TJRadius.md, style: .continuous)
                .fill((isError ? theme.up : theme.accent).opacity(0.08))
        )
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
                    .font(.system(size: 20, weight: .regular))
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
        return RoundedRectangle(cornerRadius: TJRadius.sm, style: .continuous)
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
        return VStack(spacing: TJSpace.md) {
            ForEach(0..<count, id: \.self) { _ in
                TJCard {
                    VStack(alignment: .leading, spacing: TJSpace.sm) {
                        TJSkeletonBlock(height: 16)
                        TJSkeletonBlock(height: 12)
                        TJSkeletonBlock(height: 12)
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

    private let columns = [GridItem(.adaptive(minimum: 72), spacing: TJSpace.sm)]

    var body: some View {
        return LazyVGrid(columns: columns, alignment: .leading, spacing: TJSpace.sm) {
            ForEach(tags, id: \.self) { tag in
                let selected = selection.contains(tag)
                Button(action: {
                    onToggle(tag)
                }) {
                    Text(tag)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .foregroundColor(selected ? theme.card : theme.ink2)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: TJRadius.sm, style: .continuous)
                                .fill(selected ? theme.accent : theme.ground)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: TJRadius.sm, style: .continuous)
                                .stroke(theme.divider, lineWidth: selected ? 0 : 0.5)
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

    private let columns = [GridItem(.adaptive(minimum: 70), spacing: TJSpace.sm)]

    var body: some View {
        return LazyVGrid(columns: columns, alignment: .leading, spacing: TJSpace.sm) {
            ForEach(tags, id: \.self) { tag in
                Text(tag)
                    .font(TJType.captionMedium())
                    .foregroundColor(theme.up)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: TJRadius.sm, style: .continuous)
                            .fill(theme.up.opacity(0.10))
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
        return VStack(alignment: .leading, spacing: TJSpace.sm) {
            if items.isEmpty {
                Text("这套策略没有配置入场条件。")
                    .font(TJType.subhead())
                    .foregroundColor(theme.ink3)
            }
            ForEach(items) { item in
                let on = values[item.key] ?? false
                Button(action: {
                    Haptics.select()
                    onChange(item.key, !on)
                }) {
                    HStack(alignment: .top, spacing: TJSpace.sm) {
                        Image(systemName: on ? "checkmark.square.fill" : "square")
                            .font(.system(size: 16))
                            .foregroundColor(on ? theme.accent : theme.ink3)
                        Text(item.label.isEmpty ? item.key : item.label)
                            .font(TJType.subhead())
                            .foregroundColor(theme.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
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
                        .font(.system(size: 17))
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
                .padding(.horizontal, TJSpace.sm + 2)
                .padding(.vertical, TJSpace.sm)
                .background(
                    RoundedRectangle(cornerRadius: TJRadius.sm, style: .continuous)
                        .fill(theme.ground)
                )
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
            ForEach(checks) { check in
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
        return VStack(alignment: .leading, spacing: TJSpace.sm) {
            if answers.isEmpty && checklist.isEmpty {
                Text("未填写心理自检。")
                    .font(TJType.subhead())
                    .foregroundColor(theme.ink3)
            }
            ForEach(answers.keys.sorted(), id: \.self) { key in
                let answer = answers[key] ?? PsychAnswer(checked: false, note: "")
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(answer.checked ? "✓" : "✗")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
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
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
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
