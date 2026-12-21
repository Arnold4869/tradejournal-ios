import SwiftUI

/// 新建 / 编辑策略：名称、类别、说明、买点条件、止损、止盈、心理自检。
/// 行 key 随行保留（快照答案引用 key），编辑策略不能悄悄重排身份。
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
    let onSaved: (StrategyTemplate) -> Void

    @State private var name = ""
    @State private var kind: StrategyKind = .trend
    @State private var summary = ""
    @State private var entry: [String] = []
    @State private var stops: [String] = []
    @State private var exits: [String] = []
    @State private var psych: [String] = []
    @State private var entryKeys: [String] = []
    @State private var psychKeys: [String] = []

    @State private var saving = false
    @State private var resetting = false
    @State private var errorText: String?
    @State private var notice: Notice?
    @State private var loaded = false

    private enum Confirm: Identifiable {
        case reset

        var id: String {
            switch self {
            case .reset: return "reset"
            }
        }
    }
    @State private var confirm: Confirm?

    private var isEditing: Bool { mode.existing != nil }

    private var canReset: Bool {
        return isEditing && (mode.existing?.hasDefault ?? false)
    }

    private var templateName: String {
        let typed = name.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty { return typed }
        return mode.existing?.name ?? ""
    }

    var body: some View {
        NavigationView {
            TJPage {
                if let errorText = errorText {
                    TJNotice(errorText, isError: true)
                }

                identityCard
                listCard(1, "买点条件", subtitle: "满足这些才允许进场",
                         items: $entry, keys: $entryKeys,
                         placeholder: "如：回踩 20 日线不破")
                listCard(2, "止损规则", subtitle: "提前写死，不能临时挪",
                         items: $stops, keys: .constant([String]()),
                         placeholder: "如：收盘跌破 20 日线")
                listCard(3, "止盈规则", subtitle: "分批走的依据",
                         items: $exits, keys: .constant([String]()),
                         placeholder: "如：涨幅 20% 减半")
                listCard(4, "心理自检", subtitle: "每次立项都要逐条过一遍",
                         items: $psych, keys: $psychKeys,
                         placeholder: "如：这不是因为怕错过")

                if let notice = notice {
                    TJNotice(notice.message, isError: notice.isError)
                }

                Button(action: save) {
                    if saving {
                        HStack(spacing: TJSpace.sm) {
                            ProgressView().progressViewStyle(CircularProgressViewStyle(tint: theme.card))
                            Text("保存中…")
                        }
                    } else {
                        Text(isEditing ? "保存修改" : "创建策略")
                    }
                }
                .buttonStyle(TJPrimaryButtonStyle())
                .disabled(saving || resetting || name.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(name.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
                .padding(.horizontal, TJSpace.page)
                .padding(.top, TJSpace.sm)

                if canReset {
                    Button(action: {
                        Haptics.tap()
                        confirm = .reset
                    }) {
                        Text("重置为默认")
                    }
                    .buttonStyle(TJDangerButtonStyle())
                    .disabled(saving || resetting)
                    .padding(.horizontal, TJSpace.page)
                }
            }
            .navigationTitle(isEditing ? "编辑策略" : "新建策略")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                        .disabled(resetting)
                }
            }
            .interactiveDismissDisabled(resetting)
            .alert(item: $confirm) { action in
                switch action {
                case .reset:
                    return Alert(
                        title: Text("重置为默认值？"),
                        message: Text("「\(templateName)」会恢复成出厂时的内容和规则，当前的修改会丢失。"),
                        primaryButton: .destructive(Text("重置")) {
                            performReset()
                        },
                        secondaryButton: .cancel(Text("取消")))
                }
            }
        }
        .task {
            guard !loaded else { return }
            loaded = true
            seed()
        }
    }

    // MARK: - Cards

    private var identityCard: some View {
        return VStack(spacing: 0) {
            TJBand("基本信息", subtitle: "名称 · 类别 · 说明")
            TJSpan(padding: TJSpace.page, bottomRule: true) {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                TJField("名称", placeholder: "策略名称", text: $name)

                VStack(alignment: .leading, spacing: TJSpace.xs + 2) {
                    Text("类别")
                        .font(TJType.captionMedium())
                        .foregroundColor(theme.ink2)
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
                                .font(TJType.subhead())
                                .foregroundColor(theme.ink)
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 11))
                                .foregroundColor(theme.ink3)
                        }
                        .padding(.vertical, 10)
                        .padding(.horizontal, TJSpace.md)
                        .background(
                            RoundedRectangle(cornerRadius: TJRadius.control + 2, style: .continuous)
                                .fill(theme.ground)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: TJRadius.control + 2, style: .continuous)
                                .stroke(theme.divider, lineWidth: 0.5)
                        )
                    }
                }

                TJField("说明", placeholder: "一句话说清这套策略赚什么钱", text: $summary, multiline: true)
            }
            }
        }
    }

    private func listCard(_ number: Int, _ title: String, subtitle: String,
                          items: Binding<[String]>, keys: Binding<[String]>,
                          placeholder: String) -> some View {
        return VStack(spacing: 0) {
            TJBand("\(number). \(title)", subtitle: subtitle)
            TJSpan(padding: TJSpace.page, bottomRule: true) {
                VStack(alignment: .leading, spacing: 0) {
                    if items.wrappedValue.isEmpty {
                        Text("还没有条目")
                            .font(TJType.caption())
                            .foregroundColor(theme.ink3)
                            .padding(.bottom, TJSpace.sm)
                    }
                    ForEach(Array(items.wrappedValue.enumerated()), id: \.offset) { index, item in
                        HStack(alignment: .top, spacing: TJSpace.sm) {
                            Text("\(index + 1).")
                                .font(TJType.number(11, weight: .regular))
                                .foregroundColor(theme.ink3)
                                .padding(.top, 1)
                            Text(item)
                                .font(TJType.subhead())
                                .foregroundColor(theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Button(action: {
                                Haptics.tap()
                                items.wrappedValue.remove(at: index)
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
                        .padding(.vertical, TJSpace.sm)
                        if index < items.wrappedValue.count - 1 {
                            TJRule()
                        }
                    }

                    AddRowField(placeholder: placeholder) { text in
                        items.wrappedValue.append(text)
                        keys.wrappedValue.append("")
                    }
                    .padding(.top, TJSpace.sm)
                }
            }
        }
    }

    // MARK: - Actions

    private func seed() {
        guard let t = mode.existing else {
            kind = .trend
            return
        }
        apply(t)
    }

    private func apply(_ t: StrategyTemplate) {
        name = t.name
        kind = StrategyKind(rawValue: t.kind) ?? .custom
        summary = t.description
        entry = t.entryCriteria.map { $0.label }
        entryKeys = t.entryCriteria.map { $0.key }
        stops = t.stopRules
        exits = t.exitRules
        psych = t.psychChecks.map { $0.label }
        psychKeys = t.psychChecks.map { $0.key }
    }

    private func performReset() {
        guard let existing = mode.existing, existing.hasDefault, !saving, !resetting else { return }
        resetting = true
        Haptics.commit()
        errorText = nil
        notice = nil

        Task {
            defer { resetting = false }
            do {
                let reset = try await session.api.resetTemplate(id: existing.id)
                apply(reset)
                onSaved(reset)
                Haptics.success()
                notice = Notice.info("已恢复默认值")
            } catch {
                Haptics.error()
                errorText = (error as? APIError)?.errorDescription ?? error.localizedDescription
            }
        }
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

    private static func items(_ labels: [String], keys: [String], prefix: String) -> [CheckItem] {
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

private struct AddRowField: View {
    @Environment(\.theme) private var theme
    var placeholder: String
    var onAdd: (String) -> Void

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        return HStack(spacing: TJSpace.sm) {
            Image(systemName: "plus.circle")
                .font(.system(size: 13))
                .foregroundColor(theme.accent)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(TJType.subhead())
                .foregroundColor(theme.ink)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit(commit)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, TJSpace.sm + 2)
        .background(Rectangle().fill(theme.ground))
        .overlay(Rectangle().stroke(theme.divider, lineWidth: 1))
    }

    private func commit() {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        onAdd(trimmed)
        text = ""
        focused = true
    }
}
