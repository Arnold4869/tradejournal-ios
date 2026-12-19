import SwiftUI

/// The strategy list. Strategies used to be invisible: they only appeared
/// embedded inside a plan's form, so there was no way to review what you had,
/// fix a checklist that stopped matching reality, or keep one around that no
/// plan referenced yet.
struct StrategyListView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    @State private var strategies: [StrategyTemplate] = []
    @State private var loading = true
    @State private var errorText: String?
    /// 新建 / 编辑策略共用一个 sheet 槽位（同一视图只能有一个 `.sheet`）。
    @State private var sheet: StrategySheet?
    @State private var pendingDelete: StrategyTemplate?
    @State private var busy = false

    var body: some View {
        PageScroll {
            if loading && strategies.isEmpty {
                loadingCard
            } else if let errorText = errorText, strategies.isEmpty {
                errorCard(errorText)
            } else if strategies.isEmpty {
                EmptyStateView(icon: "square.stack.3d.up",
                               title: "还没有策略",
                               message: "策略是计划的骨架：买点条件、止损规则、心理自检。先建一套，立项时就能直接套用。")
                createButton
            } else {
                // Copy and delete failures used to be swallowed whenever the
                // list had rows: errorText was only rendered on an empty list,
                // so a failed duplicate looked like nothing happened at all.
                if let errorText = errorText {
                    errorCard(errorText)
                }
                groupedList
                createButton
            }
        }
        .navigationTitle("策略")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: {
                    sheet = .create
                    Haptics.tap()
                }) {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                }
                .accessibilityLabel("新建策略")
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $sheet) { which in
            switch which {
            case .create:
                StrategyEditView(mode: .create) { saved in
                    strategies.append(saved)
                    strategies.sort { $0.id < $1.id }
                }
                .environmentObject(session)
            case .edit(let tpl):
                StrategyEditView(mode: .edit(tpl)) { saved in
                    replace(saved)
                }
                .environmentObject(session)
            }
        }
        .alert(item: $pendingDelete) { tpl in
            Alert(title: Text("删除「\(tpl.name)」？"),
                  message: Text(tpl.isBuiltin
                                ? "内置策略不能删除，可以先复制一份再改。"
                                : "已经用了这套策略的计划不受影响，但之后不能再选它。"),
                  primaryButton: .destructive(Text(tpl.isBuiltin ? "知道了" : "删除")) {
                      if !tpl.isBuiltin { performDelete(tpl) }
                  },
                  secondaryButton: .cancel(Text("取消")))
        }
    }

    // MARK: Sections

    /// Grouped by strategy family, because that is how you think about them:
    /// "my trend plays" is a set, not a flat list sorted by database id.
    private var groupedList: some View {
        VStack(alignment: .leading, spacing: TJLayout.cardSpacing) {
            ForEach(StrategyKind.allCases, id: \.self) { kind in
                let items = strategies.filter { $0.kind == kind.rawValue || (kind == .arbitrage && $0.kind == "arbitrage") }
                if !items.isEmpty {
                    section(kind: kind, items: items)
                }
            }
            // Anything with a kind the enum does not know about still has to be
            // visible; hiding it would look like the strategy vanished.
            let known = Set(StrategyKind.allCases.map { $0.rawValue } + ["arbitrage"])
            let unknown = strategies.filter { !known.contains($0.kind) }
            if !unknown.isEmpty {
                section(kind: nil, items: unknown)
            }
        }
    }

    private func section(kind: StrategyKind?, items: [StrategyTemplate]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(kind?.label ?? "其它")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(theme.ink3)
                .padding(.horizontal, 4)

            FloatingCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, tpl in
                        row(tpl)
                        if index < items.count - 1 {
                            Rectangle()
                                .fill(theme.divider)
                                .frame(height: 0.5)
                                .padding(.leading, TJLayout.cardPadding)
                        }
                    }
                }
            }
        }
    }

    private func row(_ tpl: StrategyTemplate) -> some View {
        Button(action: {
            sheet = .edit(tpl)
            Haptics.tap()
        }) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(tpl.name)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(theme.ink)
                        if tpl.isBuiltin {
                            Text("内置")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundColor(theme.ink3)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(
                                    Capsule().fill(theme.divider.opacity(0.5))
                                )
                        }
                    }
                    if !tpl.description.isEmpty {
                        Text(tpl.description)
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(counts(tpl))
                        .font(.system(size: 10))
                        .foregroundColor(theme.ink3)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(theme.ink3.opacity(0.6))
                    .padding(.top, 2)
            }
            .padding(.horizontal, TJLayout.cardPadding)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(action: {
                Haptics.tap()
                sheet = .edit(tpl)
            }) {
                Label("编辑", systemImage: "pencil")
            }
            Button(action: {
                Haptics.tap()
                duplicate(tpl)
            }) {
                Label("复制一份", systemImage: "doc.on.doc")
            }
            if !tpl.isBuiltin {
                Button(role: .destructive, action: {
                    Haptics.tap()
                    pendingDelete = tpl
                }) {
                    Label("删除", systemImage: "trash")
                }
            }
        }
        .disabled(busy)
    }

    private func counts(_ tpl: StrategyTemplate) -> String {
        var parts: [String] = []
        if !tpl.entryCriteria.isEmpty { parts.append("买点 \(tpl.entryCriteria.count)") }
        if !tpl.stopRules.isEmpty { parts.append("止损 \(tpl.stopRules.count)") }
        if !tpl.exitRules.isEmpty { parts.append("止盈 \(tpl.exitRules.count)") }
        if !tpl.psychChecks.isEmpty { parts.append("自检 \(tpl.psychChecks.count)") }
        return parts.isEmpty ? "还没有内容" : parts.joined(separator: " · ")
    }

    // MARK: States

    private var loadingCard: some View {
        FloatingCard {
            HStack(spacing: 10) {
                ProgressView()
                Text("正在读取策略…")
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink3)
            }
        }
    }

    private func errorCard(_ message: String) -> some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("读不到策略")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(theme.ink)
                Text(message)
                    .font(.system(size: 11))
                    .foregroundColor(theme.ink3)
                Button("重试") { Task { await load() } }
                    .font(.system(size: 12, weight: .medium))
            }
        }
    }

    private var createButton: some View {
        Button(action: {
            Haptics.tap()
            sheet = .create
        }) {
            Text("新建策略")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: TJLayout.cardRadius, style: .continuous)
                        .fill(theme.card)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: Actions

    private func load() async {
        errorText = nil
        do {
            let r = try await session.api.templates()
            strategies = r.templates
        } catch {
            // Keep whatever rows are already on screen: a failed refresh must
            // not look like an empty list, and the banner above now explains
            // the failure either way.
            errorText = describe(error)
        }
        loading = false
    }

    private func replace(_ saved: StrategyTemplate) {
        if let i = strategies.firstIndex(where: { $0.id == saved.id }) {
            strategies[i] = saved
        } else {
            strategies.append(saved)
        }
    }

    private func duplicate(_ tpl: StrategyTemplate) {
        busy = true
        Task {
            defer { busy = false }
            do {
                let copy = try await session.api.duplicateTemplate(id: tpl.id, name: "")
                replace(copy)
            } catch {
                errorText = describe(error)
            }
        }
    }

    private func performDelete(_ tpl: StrategyTemplate) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await session.api.deleteTemplate(id: tpl.id)
                strategies.removeAll { $0.id == tpl.id }
            } catch {
                errorText = describe(error)
            }
        }
    }

    private func describe(_ error: Error) -> String {
        return (error as? APIError)?.errorDescription ?? error.localizedDescription
    }
}

/// 新建 / 编辑策略共用一张表单，共用一个 sheet 槽位。
enum StrategySheet: Identifiable {
    case create
    case edit(StrategyTemplate)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let tpl): return "edit-\(tpl.id)"
        }
    }
}
