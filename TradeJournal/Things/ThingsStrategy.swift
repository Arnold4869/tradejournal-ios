import SwiftUI

// MARK: - 策略（服务端叫 templates）
//
// 老板：「整个 APP 好像没有策略部分吧，原来的策略部分没有。」
//
// 3.3.0 的 Things 版把策略漏掉了（`ThingsCategory` 里根本没有这个分类）。
// 3.4.0 补回来，并且把它接进真实接口：
//   GET    /api/v1/templates            列表（含 mood_tags）
//   GET    /api/v1/templates/{id}       单条
//   POST   /api/v1/templates            新建
//   PATCH  /api/v1/templates/{id}       改（APIClient 用的是 PATCH）
//   DELETE /api/v1/templates/{id}       删
//   POST   /api/v1/templates/{id}/duplicate
//   POST   /api/v1/templates/{id}/reset
//
// 一个策略有四块内容，界面上也按四块显示：
//   入场条件 entry_criteria（key + label）
//   离场规则 exit_rules（纯文字行）
//   止损规则 stop_rules（纯文字行）
//   心态自查 psych_checks（key + label，可单独记答案）

// MARK: - 三级：策略详情

struct ThingsStrategyDetail: View {
    let strategyID: Int
    @ObservedObject var store: ThingsStore

    @State private var strategy: StrategyTemplate?
    @State private var loading = true
    @State private var errorText: String?
    @State private var editing = false
    @State private var confirmSpec: ThingsConfirmSpec?

    private var api: APIClient { store.api }

    var body: some View {
        ZStack {
            ThingsTheme.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if loading && strategy == nil {
                        ProgressView()
                            .padding(.top, 40)
                    } else if let strategy = strategy {
                        content(strategy)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(errorText ?? "读取策略失败")
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.up)
                            Button("重试") {
                                Haptics.tap()
                                Task { await load() }
                            }
                            .font(ThingsTheme.actionFont())
                            .foregroundColor(ThingsTheme.accent)
                        }
                        .padding(.horizontal, ThingsMetric.hPad)
                        .padding(.top, 28)
                    }
                }
                // 3.6.0：行高 48→52 之后 100pt 不够，底部动作条（safeAreaInset）
                // 会压住最后一行。与 ThingsHome / ThingsCategoryScreen 统一到 120。
                .padding(.bottom, 120)
            }
        }
        .navigationTitle("策略")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .tint(ThingsTheme.accent)
        .safeAreaInset(edge: .bottom) {
            if strategy != nil {
                ThingsActionBar(primary: "编辑", secondary: "删除",
                                onPrimary: { editing = true },
                                onSecondary: { askDelete() })
            }
        }
        .sheet(isPresented: $editing) {
            if let strategy = strategy {
                ThingsStrategyEditSheet(api: api,
                                        strategyID: strategy.id,
                                        existing: strategy) {
                    Task { await load() }
                }
            }
        }
        .sheet(item: $confirmSpec) { spec in
            ThingsConfirmSheet(title: spec.title, message: spec.message,
                               confirmTitle: spec.confirmTitle,
                               destructive: spec.destructive,
                               onConfirm: spec.action)
        }
        .task {
            await load()
        }
    }

    @ViewBuilder
    private func content(_ strategy: StrategyTemplate) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(strategy.name)
                    .font(ThingsTheme.heroFont())
                    .foregroundColor(ThingsTheme.title)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Text(strategy.kindLabel.isEmpty ? ThingsTheme.dash : strategy.kindLabel)
                        .font(ThingsTheme.smallFont())
                        .foregroundColor(ThingsTheme.accent)
                    if strategy.isBuiltin {
                        Text("内置")
                            .font(ThingsTheme.tinyFont())
                            .foregroundColor(ThingsTheme.secondary)
                    }
                }
            }
            .padding(.horizontal, ThingsMetric.hPad)
            .padding(.top, 12)
            .padding(.bottom, 8)

            if !strategy.description.isEmpty {
                Text(strategy.description)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.bottom, 8)
            }

            ThingsSectionTitle(title: "入场条件")
            if strategy.entryCriteria.isEmpty {
                emptyLine("还没有入场条件")
            } else {
                ForEach(Array(strategy.entryCriteria.enumerated()), id: \.offset) { pair in
                    ThingsDotRow(title: pair.element.label, detail: "")
                }
            }

            ThingsSectionTitle(title: "离场规则")
            if strategy.exitRules.isEmpty {
                emptyLine("还没有离场规则")
            } else {
                ForEach(Array(strategy.exitRules.enumerated()), id: \.offset) { pair in
                    bulletLine(pair.element)
                }
            }

            ThingsSectionTitle(title: "止损规则")
            if strategy.stopRules.isEmpty {
                emptyLine("还没有止损规则")
            } else {
                ForEach(Array(strategy.stopRules.enumerated()), id: \.offset) { pair in
                    bulletLine(pair.element)
                }
            }

            ThingsSectionTitle(title: "心态自查")
            if strategy.psychChecks.isEmpty {
                emptyLine("还没有自查项")
            } else {
                ForEach(Array(strategy.psychChecks.enumerated()), id: \.offset) { pair in
                    ThingsDotRow(title: pair.element.label, detail: "")
                }
            }
        }
    }

    private func bulletLine(_ text: String) -> some View {
        HStack(alignment: .top, spacing: ThingsMetric.gap) {
            Text("·")
                .font(ThingsTheme.itemFont())
                .foregroundColor(ThingsTheme.secondary)
                .frame(width: ThingsMetric.icon, alignment: .leading)
            Text(text)
                .font(ThingsTheme.itemFont())
                .foregroundColor(ThingsTheme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: ThingsMetric.rowHeight)
        .padding(.horizontal, ThingsMetric.hPad)
    }

    private func emptyLine(_ text: String) -> some View {
        Text(text)
            .font(ThingsTheme.smallFont())
            .foregroundColor(ThingsTheme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ThingsMetric.hPad)
            .padding(.vertical, 6)
    }

    private func askDelete() {
        confirmSpec = ThingsConfirmSpec(
            title: "删除策略？",
            message: "引用它的计划会失去策略名。",
            confirmTitle: "删除",
            destructive: true,
            action: {
                Task {
                    do {
                        try await api.deleteTemplate(id: strategyID)
                        await store.load()
                        Haptics.success()
                    } catch {
                        errorText = thingsErrorText(error)
                        Haptics.error()
                    }
                }
            })
    }

    private func load() async {
        await MainActor.run {
            loading = true
            errorText = nil
        }
        do {
            let loaded = try await api.template(id: strategyID)
            await MainActor.run {
                strategy = loaded
                loading = false
            }
        } catch {
            let message = thingsErrorText(error)
            await MainActor.run {
                loading = false
                errorText = message
            }
        }
    }
}

// MARK: - 新建 / 编辑表单

struct ThingsStrategyEditSheet: View {
    @Environment(\.presentationMode) private var presentationMode

    let api: APIClient
    /// nil = 新建。
    let strategyID: Int?
    let existing: StrategyTemplate?
    let onSaved: () -> Void

    @State private var name = ""
    @State private var kind = StrategyKind.custom.rawValue
    @State private var summary = ""
    @State private var entryLines: [String] = [""]
    @State private var exitLines: [String] = [""]
    @State private var stopLines: [String] = [""]
    @State private var psychLines: [String] = [""]
    @State private var saving = false
    @State private var errorText: String?
    @State private var loaded = false

    private var isNew: Bool { return strategyID == nil }

    var body: some View {
        NavigationStack {
            ZStack {
                ThingsTheme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(isNew ? "写清入场、离场、止损与自查。"
                                   : "保存后引用它的计划同步生效。")
                            .font(ThingsTheme.smallFont())
                            .foregroundColor(ThingsTheme.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        ThingsTextFieldRow(label: "名称 *", placeholder: "例如：回踩 20 日线", text: $name)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("类别")
                                .font(ThingsTheme.tinyFont())
                                .foregroundColor(ThingsTheme.secondary)
                            Picker("类别", selection: $kind) {
                                ForEach(StrategyKind.allCases, id: \.rawValue) { option in
                                    Text(option.label).tag(option.apiValue)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            // 3.6.0：换类别是选项切换，挂 select。
                            .onChange(of: kind) { _ in Haptics.select() }
                        }

                        ThingsTextArea(label: "说明", placeholder: "这套做法在什么行情里用",
                                       text: $summary, minHeight: 80)

                        lineEditor(title: "入场条件", placeholder: "例如：回踩到 20 日线且缩量",
                                   lines: $entryLines)
                        lineEditor(title: "离场规则", placeholder: "例如：跌破 20 日线收盘就走",
                                   lines: $exitLines)
                        lineEditor(title: "止损规则", placeholder: "例如：跌破前低 -3% 无条件止损",
                                   lines: $stopLines)
                        lineEditor(title: "心态自查", placeholder: "例如：这笔是不是追高",
                                   lines: $psychLines)

                        if let errorText = errorText {
                            Text(errorText)
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.up)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        ThingsPrimaryButton(title: saving ? "保存中…" : "保存",
                                            disabled: saving) {
                            save()
                        }
                    }
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle(isNew ? "新建策略" : "编辑策略")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") {
                        Haptics.select()
                        presentationMode.wrappedValue.dismiss()
                    }
                    .foregroundColor(ThingsTheme.accent)
                }
            }
        }
        .tint(ThingsTheme.accent)
        .preferredColorScheme(.light)
        .task {
            guard !loaded else { return }
            loaded = true
            fill()
        }
    }

    /// 一组「一行一条」的编辑区：每条一个输入框 + 一个「加一条」。
    ///
    /// 为什么不做一个大 TextArea 让用户自己敲换行：服务端存的是**数组**，
    /// 一个空行会被存成一条空规则，详情页就会出现一行空白。分行输入让
    /// 「一条 = 一个元素」这件事在界面上就是真的。
    private func lineEditor(title: String, placeholder: String,
                            lines: Binding<[String]>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(ThingsTheme.tinyFont())
                .foregroundColor(ThingsTheme.secondary)
            ForEach(Array(lines.wrappedValue.enumerated()), id: \.offset) { pair in
                HStack(spacing: 8) {
                    ThingsTextFieldRow(label: "", placeholder: placeholder,
                                       text: lineBinding(lines, index: pair.offset))
                    Button {
                        Haptics.commit()
                        lines.wrappedValue.remove(at: pair.offset)
                        if lines.wrappedValue.isEmpty { lines.wrappedValue = [""] }
                    } label: {
                        Image(systemName: "minus.circle")
                            .font(ThingsTheme.iconFont(16))
                            .foregroundColor(ThingsTheme.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            Button {
                Haptics.tap()
                lines.wrappedValue.append("")
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(ThingsTheme.iconFont(13, weight: .medium))
                    Text("加一条")
                        .font(ThingsTheme.smallFont())
                }
                .foregroundColor(ThingsTheme.accent)
            }
            .buttonStyle(.plain)
        }
    }

    /// 单条规则的 Binding。不用 `Binding` 的集合下标：这里只关心
    /// 「第几条」，手写 get/set 比依赖下标语义更直白，也不受越界影响。
    private func lineBinding(_ lines: Binding<[String]>, index: Int) -> Binding<String> {
        return Binding(
            get: {
                let list = lines.wrappedValue
                return index < list.count ? list[index] : ""
            },
            set: { newValue in
                var list = lines.wrappedValue
                if index < list.count {
                    list[index] = newValue
                } else {
                    list.append(newValue)
                }
                lines.wrappedValue = list
            })
    }

    private func fill() {
        guard let existing = existing else { return }
        name = existing.name
        kind = existing.kind.isEmpty ? StrategyKind.custom.rawValue : existing.kind
        summary = existing.description
        entryLines = existing.entryCriteria.map { $0.label }.isEmpty
            ? [""] : existing.entryCriteria.map { $0.label }
        exitLines = existing.exitRules.isEmpty ? [""] : existing.exitRules
        stopLines = existing.stopRules.isEmpty ? [""] : existing.stopRules
        psychLines = existing.psychChecks.map { $0.label }.isEmpty
            ? [""] : existing.psychChecks.map { $0.label }
    }

    /// 把「一行一条」的文本变成 `CheckItem`。
    ///
    /// `key` 必须稳定且唯一：服务端用 `key` 关联计划里存的自查答案，
    /// 每次保存都换 key 会让历史答案对不上。这里用**小写化的内容**做 key，
    /// 内容不变 key 就不变；内容变了本来就是另一条规则。
    private func items(_ lines: [String], prefix: String) -> [CheckItem] {
        var out: [CheckItem] = []
        var used: Set<String> = []
        for (index, raw) in lines.enumerated() {
            let label = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if label.isEmpty { continue }
            var key = prefix + "-" + slug(label)
            if key.count > 48 { key = prefix + "-" + String(index + 1) }
            var unique = key
            var n = 2
            while used.contains(unique) {
                unique = key + "-" + String(n)
                n += 1
            }
            used.insert(unique)
            out.append(CheckItem(key: unique, label: label))
        }
        return out
    }

    private func slug(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            if scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar)) {
                out.append(Character(scalar))
            }
        }
        if out.isEmpty { out = String(text.count) }
        return out.lowercased()
    }

    private func plain(_ lines: [String]) -> [String] {
        return lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorText = "请给策略起个名字"
            Haptics.warning()
            return
        }
        saving = true
        errorText = nil
        let body = TemplateBody(
            name: trimmedName,
            kind: kind,
            description: summary.trimmingCharacters(in: .whitespacesAndNewlines),
            entryCriteria: items(entryLines, prefix: "e"),
            exitRules: plain(exitLines),
            stopRules: plain(stopLines),
            psychChecks: items(psychLines, prefix: "p"))

        Task {
            do {
                if let strategyID = strategyID {
                    _ = try await api.updateTemplate(id: strategyID, body: body)
                } else {
                    _ = try await api.createTemplate(body)
                }
                await MainActor.run {
                    saving = false
                    Haptics.success()
                    onSaved()
                    presentationMode.wrappedValue.dismiss()
                }
            } catch {
                let message = thingsErrorText(error)
                await MainActor.run {
                    saving = false
                    errorText = message
                    Haptics.error()
                }
            }
        }
    }
}
