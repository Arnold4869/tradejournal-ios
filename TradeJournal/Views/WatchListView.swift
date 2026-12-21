import SwiftUI

/// Watch list, highest priority first. Shows the trigger condition, the watch
/// range and how many days the idea has been sitting there.
struct WatchListView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    @State private var watches: [Watch] = []
    @State private var state: LoadState = .loading
    /// 三个分段：关注中 / 已立项 / 已作废。
    ///
    /// 原本是一个 Bool（关注中 / 已作废），`converted` 的记录两个分支都进不去，
    /// 转完计划回头看列表就像那条记录被删了。服务端 0.12.0 的 watch 状态
    /// 正好是 watching / converted / dropped 三个，一一对应。
    @State private var tab: WatchTab = .watching
    /// One sheet slot: 新建 and 编辑 share the same form, and stacking two
    /// `.sheet` modifiers on one view makes only the last one presentable.
    @State private var sheet: WatchEditSheet?

    var body: some View {
        NavigationView {
            PageScroll {
                FloatingCard(padding: 0) {
                    HStack(spacing: 0) {
                        ForEach(WatchTab.allCases) { item in
                            segmentButton(item.label, selected: tab == item) {
                                tab = item
                            }
                        }
                    }
                    .padding(8)
                }

                switch state {
                case .loading:
                    LoadingCards(count: 3, height: 110)
                case .failed(let message):
                    ErrorBanner(message: message, retry: {
                        reload()
                    })
                case .loaded:
                    content
                }
            }
            .navigationBarTitle("关注", displayMode: .large)
            .navigationBarItems(trailing: Button(action: {
                sheet = .create
                Haptics.tap()
            }) {
                Image(systemName: "plus")
                    .foregroundColor(theme.accent)
            })
            .refreshable {
                await load()
            }
            .onAppear {
                if !isLoaded {
                    reload()
                }
            }
            .sheet(item: $sheet, onDismiss: {
                reload()
            }) { which in
                switch which {
                case .create:
                    WatchEditView(mode: .create)
                        .environmentObject(session)
                case .edit(let watch):
                    WatchEditView(mode: .edit(watch))
                        .environmentObject(session)
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var isLoaded: Bool {
        if case .loaded = state { return true }
        return false
    }

    private var visible: [Watch] {
        let filtered = watches.filter { $0.status == tab.status }
        return filtered.sorted { lhs, rhs in
            if lhs.priorityRank != rhs.priorityRank { return lhs.priorityRank < rhs.priorityRank }
            return lhs.createdAt > rhs.createdAt
        }
    }

    @ViewBuilder
    private var content: some View {
        let rows = visible
        if rows.isEmpty {
            switch tab {
            case .watching:
                EmptyStateView(icon: "eye",
                               title: "还没有在关注的标的",
                               message: "去关注一只：写下触发条件，等它到位再决定要不要立项。",
                               actionTitle: "新增关注",
                               action: {
                                   Haptics.tap()
                                   sheet = .create
                               })
            case .converted:
                EmptyStateView(icon: "arrow.turn.down.right",
                               title: "还没有转成计划的关注",
                               message: "在关注列表里点开一只，立项之后就会出现在这里。")
            case .dropped:
                EmptyStateView(icon: "archivebox",
                               title: "没有作废的关注",
                               message: "放弃一个机会时写清原因，以后回看才知道当时在想什么。")
            }
        } else {
            ForEach(rows) { watch in
                NavigationLink(destination: WatchDetailView(watchID: watch.id)) {
                    WatchRow(watch: watch)
                }
                .buttonStyle(PlainButtonStyle())
                // 1.19.0：同 PlanListView——点缩略图也能进详情。
                .contentShape(Rectangle())
                .hapticTap()
                .contextMenu {
                    Button(action: {
                        Haptics.tap()
                        sheet = .edit(watch)
                    }) {
                        Label("编辑", systemImage: "pencil")
                    }
                    if watch.status == "dropped" {
                        Button(action: {
                            Haptics.tap()
                            restore(watch)
                        }) {
                            Label("恢复关注", systemImage: "arrow.uturn.backward")
                        }
                    }
                }
            }
        }
    }

    private func segmentButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: {
            if !selected { Haptics.select() }
            action()
        }) {
            Text(title)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? theme.card : theme.ink2)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(selected ? theme.accent : Color.clear)
                )
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func reload() {
        state = .loading
        Task {
            await load()
        }
    }

    private func load() async {
        do {
            // Both groups in one request keeps the two tabs consistent.
            let loaded = try await session.api.watches()
            await MainActor.run {
                watches = loaded
                state = .loaded
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                state = .failed(message)
            }
        }
    }

    private func restore(_ watch: Watch) {
        Task {
            do {
                _ = try await session.api.restoreWatch(id: watch.id)
                await load()
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    state = .failed(message)
                }
            }
        }
    }
}

/// 新建 / 编辑关注共用同一张表单，因此共用一个 sheet 槽位。
enum WatchEditSheet: Identifiable {
    case create
    case edit(Watch)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let watch): return "edit-\(watch.id)"
        }
    }
}

/// 关注列表的三个分段。rawValue 直接用服务端的状态字符串，不另做映射表。
enum WatchTab: String, CaseIterable, Identifiable {
    case watching
    case converted
    case dropped

    var id: String { return rawValue }

    var label: String {
        switch self {
        case .watching: return "关注中"
        case .converted: return "已立项"
        case .dropped: return "已作废"
        }
    }

    /// 该分段显示哪些记录。与服务端 0.12.0 的 watch 状态集合一一对应
    /// （`planned` 已被服务端删除，这里也不出现）。
    var status: String { return rawValue }
}
