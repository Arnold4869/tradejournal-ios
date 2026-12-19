import SwiftUI

/// Watch list, highest priority first. Shows the trigger condition, the watch
/// range and how many days the idea has been sitting there.
struct WatchListView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    @State private var watches: [Watch] = []
    @State private var state: LoadState = .loading
    @State private var showDropped = false
    /// One sheet slot: 新建 and 编辑 share the same form, and stacking two
    /// `.sheet` modifiers on one view makes only the last one presentable.
    @State private var sheet: WatchEditSheet?

    var body: some View {
        NavigationView {
            PageScroll {
                FloatingCard(padding: 0) {
                    HStack(spacing: 0) {
                        segmentButton("关注中", selected: !showDropped) {
                            showDropped = false
                        }
                        segmentButton("已作废", selected: showDropped) {
                            showDropped = true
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
        let filtered = watches.filter { showDropped ? $0.status == "dropped" : $0.status == "watching" }
        return filtered.sorted { lhs, rhs in
            if lhs.priorityRank != rhs.priorityRank { return lhs.priorityRank < rhs.priorityRank }
            return lhs.createdAt > rhs.createdAt
        }
    }

    @ViewBuilder
    private var content: some View {
        let rows = visible
        if rows.isEmpty {
            if showDropped {
                EmptyStateView(icon: "archivebox",
                               title: "没有作废的关注",
                               message: "放弃一个机会时写清原因，以后回看才知道当时在想什么。")
            } else {
                EmptyStateView(icon: "eye",
                               title: "还没有在关注的标的",
                               message: "去关注一只：写下触发条件，等它到位再决定要不要立项。",
                               actionTitle: "新增关注",
                               action: {
                                   Haptics.tap()
                                   sheet = .create
                               })
            }
        } else {
            ForEach(rows) { watch in
                NavigationLink(destination: WatchDetailView(watchID: watch.id)) {
                    WatchRow(watch: watch)
                }
                .buttonStyle(PlainButtonStyle())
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
