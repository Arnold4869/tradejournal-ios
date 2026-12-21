import SwiftUI

/// 策略列表：按策略族分组，支持新建 / 编辑 / 复制 / 删除（内置不可删）。
struct StrategyListView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    @State private var strategies: [StrategyTemplate] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var sheet: StrategySheet?
    @State private var pendingDelete: StrategyTemplate?
    @State private var busy = false

    var body: some View {
        TJPage {
            if loading && strategies.isEmpty {
                TJLoading(count: 2, height: 100)
            } else if let errorText = errorText, strategies.isEmpty {
                TJErrorState(message: errorText, retry: {
                    Task { await load() }
                })
            } else if strategies.isEmpty {
                TJEmptyState(icon: "square.stack.3d.up",
                             title: "还没有策略",
                             message: "策略是计划的骨架：买点条件、止损规则、心理自检。先建一套，立项时就能直接套用。")
                createButton
            } else {
                if let errorText = errorText {
                    TJErrorState(message: errorText, retry: {
                        Task { await load() }
                    })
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
                        .foregroundColor(theme.accent)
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

    private var groupedList: some View {
        return VStack(alignment: .leading, spacing: TJSpace.md) {
            ForEach(StrategyKind.allCases, id: \.self) { kind in
                let items = strategies.filter { $0.kind == kind.rawValue || (kind == .arbitrage && $0.kind == "arbitrage") }
                if !items.isEmpty {
                    section(kind: kind, items: items)
                }
            }
            let known = Set(StrategyKind.allCases.map { $0.rawValue } + ["arbitrage"])
            let unknown = strategies.filter { !known.contains($0.kind) }
            if !unknown.isEmpty {
                section(kind: nil, items: unknown)
            }
        }
    }

    private func section(kind: StrategyKind?, items: [StrategyTemplate]) -> some View {
        return VStack(spacing: 0) {
            TJBand(kind?.label ?? "其它", subtitle: "策略族", trailing: "\(items.count) 套")
            TJList {
                ForEach(Array(items.enumerated()), id: \.element.id) { pair in
                    row(pair.element)
                    if pair.offset < items.count - 1 {
                        TJRowDivider()
                    }
                }
            }
        }
    }

    private func row(_ tpl: StrategyTemplate) -> some View {
        return Button(action: {
            sheet = .edit(tpl)
            Haptics.tap()
        }) {
            HStack(alignment: .top, spacing: TJSpace.sm) {
                VStack(alignment: .leading, spacing: TJSpace.xs) {
                    HStack(spacing: 6) {
                        Text(tpl.name)
                            .font(TJType.bodyMedium())
                            .foregroundColor(theme.ink)
                        if tpl.isBuiltin {
                            TJPill("内置", tint: theme.ink3)
                        }
                    }
                    if !tpl.description.isEmpty {
                        Text(tpl.description)
                            .font(TJType.caption())
                            .foregroundColor(theme.ink3)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(counts(tpl))
                        .font(TJType.micro())
                        .foregroundColor(theme.ink3)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(theme.ink3)
                    .padding(.top, 3)
            }
            .padding(.horizontal, TJSpace.page)
            .padding(.vertical, TJSpace.rowV)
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

    private var createButton: some View {
        return Button(action: {
            Haptics.tap()
            sheet = .create
        }) {
            Text("＋ 新建策略")
        }
        .buttonStyle(TJSecondaryButtonStyle())
        .padding(.horizontal, TJSpace.page)
        .padding(.top, TJSpace.md)
    }

    private func load() async {
        errorText = nil
        do {
            let r = try await session.api.templates()
            strategies = r.templates
        } catch {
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
