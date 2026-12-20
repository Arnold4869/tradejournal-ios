import SwiftUI
import UIKit

/// Meaningful empty state (never a blank screen). Replaces
/// ContentUnavailableView, which is iOS 17+.
struct EmptyStateView: View {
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
        FloatingCard {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .light))
                    .foregroundColor(theme.ink3)
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(theme.ink)
                Text(message)
                    .font(.system(size: 13))
                    .foregroundColor(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle = actionTitle, let action = action {
                    Button(action: action) {
                        Text(actionTitle)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .padding(.top, 4)
                }
            }
        }
    }
}

// MARK: - Tag selection

/// Multi-select tag chips (mood, deviation tags).
struct TagPicker: View {
    @Environment(\.theme) private var theme

    var tags: [String]
    var selection: [String]
    var onToggle: (String) -> Void

    private let columns = [GridItem(.adaptive(minimum: 72), spacing: 8)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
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
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(selected ? theme.accent : theme.ground)
                        )
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }
}

// MARK: - Psych self-check

/// The trading-psychology self-check: one row per template `psych_checks`
/// entry, each with a checked toggle and an optional note.
struct PsychCheckList: View {
    @Environment(\.theme) private var theme

    var checks: [CheckItem]
    var answers: [String: PsychAnswer]
    var onChange: (String, Bool, String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if checks.isEmpty {
                Text("这套策略没有配置心理自检项。")
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink3)
            }
            ForEach(checks) { check in
                PsychCheckRow(check: check,
                              answer: answers[check.key] ?? PsychAnswer(checked: false, note: ""),
                              onChange: onChange)
            }
        }
    }
}

private struct PsychCheckRow: View {
    @Environment(\.theme) private var theme

    var check: CheckItem
    var answer: PsychAnswer
    var onChange: (String, Bool, String) -> Void

    // Local echo of the answer so typing is not round-tripped through the
    // parent on every keystroke; seeded once from the model in init.
    @State private var note: String

    init(check: CheckItem, answer: PsychAnswer, onChange: @escaping (String, Bool, String) -> Void) {
        self.check = check
        self.answer = answer
        self.onChange = onChange
        self._note = State(initialValue: answer.note)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: {
                onChange(check.key, !answer.checked, note)
            }) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: answer.checked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 17))
                        .foregroundColor(answer.checked ? theme.down : theme.ink3)
                    Text(check.label.isEmpty ? check.key : check.label)
                        .font(.system(size: 13))
                        .foregroundColor(theme.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(PlainButtonStyle())

            TextField("补充说明（可选）", text: $note, onCommit: {
                onChange(check.key, answer.checked, note)
            })
                .font(.system(size: 12))
                .foregroundColor(theme.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(theme.ground)
                )
        }
    }
}

// MARK: - Checklist

/// The template's `entry_criteria`, as toggleable rows. The key is what gets
/// persisted in `checklist_answers`; the label is display-only.
struct ChecklistEditor: View {
    @Environment(\.theme) private var theme

    var items: [CheckItem]
    var values: [String: Bool]
    var onChange: (String, Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if items.isEmpty {
                Text("这套策略没有配置入场条件。")
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink3)
            }
            ForEach(items) { item in
                let on = values[item.key] ?? false
                Button(action: {
                    onChange(item.key, !on)
                }) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: on ? "checkmark.square.fill" : "square")
                            .font(.system(size: 16))
                            .foregroundColor(on ? theme.accent : theme.ink3)
                        Text(item.label.isEmpty ? item.key : item.label)
                            .font(.system(size: 13))
                            .foregroundColor(theme.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }
}

/// Read-only rendering of saved answers (detail / review pages).
struct AnswersReadOnly: View {
    @Environment(\.theme) private var theme

    var answers: [String: PsychAnswer]
    var checklist: [String: Bool]
    var labels: [String: String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if answers.isEmpty && checklist.isEmpty {
                Text("未填写心理自检。")
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink3)
            }
            ForEach(answers.keys.sorted(), id: \.self) { key in
                let answer = answers[key] ?? PsychAnswer(checked: false, note: "")
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(answer.checked ? "✓" : "✗")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(answer.checked ? theme.down : theme.up)
                    Text(labels[key] ?? key)
                        .font(.system(size: 12))
                        .foregroundColor(theme.ink)
                    if !answer.note.isEmpty {
                        Text("— \(answer.note)")
                            .font(.system(size: 12))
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
                        .font(.system(size: 12))
                        .foregroundColor(theme.ink2)
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

// MARK: - Form field

/// A labelled text field with consistent styling (no border, ground fill).
struct FormField: View {
    @Environment(\.theme) private var theme

    var label: String
    var placeholder: String
    @Binding var text: String
    var keyboard: UIKeyboardType
    var multiline: Bool
    /// 标签右侧的浅色小字（例如「继承」）。
    ///
    /// 默认空字符串，所有既有调用点都不用改——这一层是刻意做成向后兼容的：
    /// 立项表单需要标出「这个值是带过来的」，但为此改动 20 处调用点不值。
    /// 只做静态提示、不做「一改就消失」的动态判断：动态版要给每个字段
    /// 记一份初始值再逐字比对，为了一个小灰字引入四份新状态，
    /// 反而更容易在编辑态和新建态之间搞错。
    var tag: String

    init(_ label: String, placeholder: String = "", text: Binding<String>,
         keyboard: UIKeyboardType = .default, multiline: Bool = false,
         tag: String = "") {
        self.label = label
        self.placeholder = placeholder
        self._text = text
        self.keyboard = keyboard
        self.multiline = multiline
        self.tag = tag
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(theme.ink3)
                if !tag.isEmpty {
                    Text(tag)
                        .font(.system(size: 10))
                        .foregroundColor(theme.ink3.opacity(0.75))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(theme.ground)
                        )
                }
                Spacer(minLength: 0)
            }
            Group {
                if multiline {
                    TextEditor(text: $text)
                        .font(.system(size: 13))
                        .foregroundColor(theme.ink)
                        .frame(minHeight: 72)
                        .padding(6)
                } else {
                    TextField(placeholder, text: $text)
                        .font(.system(size: 13))
                        .foregroundColor(theme.ink)
                        .keyboardType(keyboard)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(theme.ground)
            )
        }
    }
}

/// A labelled read-only value for detail grids.
struct ValueTile: View {
    @Environment(\.theme) private var theme

    var label: String
    var value: String
    var mono: Bool
    var color: Color?

    init(_ label: String, _ value: String, mono: Bool = true, color: Color? = nil) {
        self.label = label
        self.value = value
        self.mono = mono
        self.color = color
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(theme.ink3)
            if mono {
                NumText(value, size: 14, weight: .medium, color: color ?? theme.ink)
            } else {
                Text(value)
                    .font(.system(size: 13))
                    .foregroundColor(color ?? theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Toast / alert helpers

