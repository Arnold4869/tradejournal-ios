import SwiftUI

/// Create or edit one strategy. The four lists are the whole product: what
/// makes you enter, where you admit you are wrong, where you take profit, and
/// what you ask yourself before clicking buy.
struct StrategyEditView: View {
    enum Mode {
        case create
        case edit(StrategyTemplate)

        var existing: StrategyTemplate? {
            if case .edit(let t) = self { return t }
            return nil
        }
    }

    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    let mode: Mode
    /// Called with the saved strategy so the list can update without a refetch.
    let onSaved: (StrategyTemplate) -> Void

    @State private var name = ""
    @State private var kind: StrategyKind = .trend
    @State private var summary = ""
    @State private var entry: [String] = []
    @State private var stops: [String] = []
    @State private var exits: [String] = []
    @State private var psych: [String] = []
    /// Keys travel with each row so editing a strategy never renumbers a
    /// checklist item. A saved plan snapshot stores answers by key, so a key
    /// that shifts silently makes an old answer point at a different rule.
    /// Empty means "new row": save() mints a key that no live row owns.
    @State private var entryKeys: [String] = []
    @State private var psychKeys: [String] = []

    @State private var saving = false
    @State private var errorText: String?
    @State private var loaded = false

    private var isEditing: Bool { mode.existing != nil }

    var body: some View {
        NavigationView {
            PageScroll {
                if let errorText = errorText {
                    FloatingCard {
                        Text(errorText)
                            .font(.system(size: 12))
                            .foregroundColor(theme.down)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                identityCard
                listCard(1, "买点条件", subtitle: "满足这些才允许进场",
                         items: $entry, keys: $entryKeys,
                         placeholder: "如：回踩 20 日线不破")
                // Stop and exit rules are plain prose: no checklist answer ever
                // points at them, so they need no identity of their own.
                listCard(2, "止损规则", subtitle: "提前写死，不能临时挪",
                         items: $stops, keys: .constant([String]()),
                         placeholder: "如：收盘跌破 20 日线")
                listCard(3, "止盈规则", subtitle: "分批走的依据",
                         items: $exits, keys: .constant([String]()),
                         placeholder: "如：涨幅 20% 减半")
                listCard(4, "心理自检", subtitle: "每次立项都要逐条过一遍",
                         items: $psych, keys: $psychKeys,
                         placeholder: "如：这不是因为怕错过")

                Button(action: save) {
                    if saving {
                        HStack(spacing: 8) {
                            ProgressView().progressViewStyle(CircularProgressViewStyle(tint: theme.card))
                            Text("保存中…")
                        }
                    } else {
                        Text(isEditing ? "保存修改" : "创建策略")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(saving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(name.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
            }
            .navigationTitle(isEditing ? "编辑策略" : "新建策略")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .task {
            guard !loaded else { return }
            loaded = true
            seed()
        }
    }

    // MARK: Cards

    private var identityCard: some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 14) {
                field("名称") {
                    TextField("策略名称", text: $name)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15))
                        .foregroundColor(theme.ink)
                }

                VStack(alignment: .leading, spacing: 6) {
                    label("类别")
                    // A segmented control would squeeze five options on a 390pt
                    // screen, so this is a menu.
                    Menu {
                        ForEach(StrategyKind.allCases, id: \.self) { k in
                            Button(action: { kind = k }) {
                                if k == kind {
                                    Label(k.label, systemImage: "checkmark")
                                } else {
                                    Text(k.label)
                                }
                            }
                        }
                    } label: {
                        HStack {
                            Text(kind.label)
                                .font(.system(size: 15))
                                .foregroundColor(theme.ink)
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 11))
                                .foregroundColor(theme.ink3)
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(theme.ground)
                        )
                    }
                }

                field("说明") {
                    TextField("一句话说清这套策略赚什么钱", text: $summary, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .foregroundColor(theme.ink)
                        .lineLimit(2...5)
                }
            }
        }
    }

    private func listCard(_ number: Int, _ title: String, subtitle: String,
                          items: Binding<[String]>, keys: Binding<[String]>,
                          placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(number, title, subtitle: subtitle)
            FloatingCard {
                VStack(alignment: .leading, spacing: 0) {
                    if items.wrappedValue.isEmpty {
                        Text("还没有条目")
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)
                            .padding(.bottom, 8)
                    }
                    ForEach(Array(items.wrappedValue.enumerated()), id: \.offset) { index, item in
                        HStack(alignment: .top, spacing: 8) {
                            Text("\(index + 1).")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(theme.ink3)
                                .padding(.top, 2)
                            Text(item)
                                .font(.system(size: 13))
                                .foregroundColor(theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Button(action: {
                                Haptics.tap()
                                items.wrappedValue.remove(at: index)
                                // The key list must shrink in lockstep, or the
                                // surviving rows would inherit their neighbour's
                                // identity and rewrite old snapshot answers.
                                if index < keys.wrappedValue.count {
                                    keys.wrappedValue.remove(at: index)
                                }
                            }) {
                                Image(systemName: "minus.circle")
                                    .font(.system(size: 13))
                                    .foregroundColor(theme.ink3)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 6)
                        if index < items.wrappedValue.count - 1 {
                            Rectangle().fill(theme.divider).frame(height: 0.5)
                        }
                    }

                    AddRowField(placeholder: placeholder) { text in
                        items.wrappedValue.append(text)
                        // "" marks a fresh row; save() gives it an unused key.
                        keys.wrappedValue.append("")
                    }
                    .padding(.top, 6)
                }
            }
        }
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            label(title)
            content()
                .padding(.vertical, 10)
                .padding(.horizontal, 12)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(theme.ground)
                )
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(theme.ink3)
    }

    // MARK: Actions

    private func seed() {
        guard let t = mode.existing else {
            // A brand-new strategy starts from the same four families, so the
            // default kind is "trend" rather than an unnamed bucket.
            kind = .trend
            return
        }
        name = t.name
        kind = StrategyKind(rawValue: t.kind) ?? .custom
        summary = t.description
        // Keep each row's key: it is the identity a saved snapshot's answers
        // were recorded against, so it must survive an edit untouched.
        entry = t.entryCriteria.map { $0.label }
        entryKeys = t.entryCriteria.map { $0.key }
        stops = t.stopRules
        exits = t.exitRules
        psych = t.psychChecks.map { $0.label }
        psychKeys = t.psychChecks.map { $0.key }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else {
            errorText = "策略名称不能为空"
            Haptics.warning()
            return
        }
        saving = true
        Haptics.commit()
        errorText = nil

        // Labels are the only editable thing per row, so the key is derived from
        // the label. Keys are what saved plan snapshots reference, which is why
        // the server keeps them stable rather than regenerating on every edit.
        let body = TemplateBody(
            name: trimmed,
            kind: kind.apiValue,
            description: summary.trimmingCharacters(in: .whitespaces),
            entryCriteria: Self.items(entry, keys: entryKeys, prefix: "e"),
            exitRules: exits.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
            stopRules: stops.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty },
            psychChecks: Self.items(psych, keys: psychKeys, prefix: "p")
        )

        Task {
            defer { saving = false }
            do {
                let saved: StrategyTemplate
                if let existing = mode.existing {
                    saved = try await session.api.updateTemplate(id: existing.id, body: body)
                } else {
                    saved = try await session.api.createTemplate(body)
                }
                Haptics.success()
                onSaved(saved)
                dismiss()
            } catch {
                errorText = (error as? APIError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    /// Builds the payload rows, keeping every key that already exists and
    /// minting an unused one only for rows added during this edit. The server
    /// stores keys verbatim, so renumbering here would silently repoint the
    /// answers of plans saved against an earlier version of this strategy.
    private static func items(_ labels: [String], keys: [String], prefix: String) -> [CheckItem] {
        // Keys still in use are off-limits for new rows, exactly like the
        // server's ParseChecksLine: handing out "e3" while a surviving row owns
        // it would give two items the same identity.
        var reserved = Set<String>()
        for key in keys where !key.isEmpty {
            reserved.insert(key)
        }

        var out: [CheckItem] = []
        for (index, raw) in labels.enumerated() {
            let text = raw.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }

            let existing = index < keys.count ? keys[index] : ""
            if !existing.isEmpty {
                out.append(CheckItem(key: existing, label: text))
                continue
            }

            var key = "\(prefix)\(index + 1)"
            var n = index + 1
            while reserved.contains(key) {
                n += 1
                key = "\(prefix)\(n)"
            }
            reserved.insert(key)
            out.append(CheckItem(key: key, label: text))
        }
        return out
    }
}

/// A one-line "add" field that appends on submit and clears itself.
private struct AddRowField: View {
    @Environment(\.theme) private var theme
    var placeholder: String
    var onAdd: (String) -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus.circle")
                .font(.system(size: 13))
                .foregroundColor(theme.accent)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundColor(theme.ink)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit(commit)
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.ground)
        )
    }

    private func commit() {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        onAdd(trimmed)
        text = ""
        focused = true
    }
}
