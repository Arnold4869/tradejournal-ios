import SwiftUI

/// 关注列表，按关注度优先。展示触发条件、区间与距触发（服务端口径）。
struct WatchListView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    @State private var watches: [Watch] = []
    @State private var state: LoadState = .loading
    @State private var tab: WatchTab = .watching
    @State private var sheet: WatchEditSheet?

    var body: some View {
        NavigationView {
            TJPage {
                TJSegmented(items: WatchTab.allCases,
                            label: { $0.label },
                            selection: $tab)

                switch state {
                case .loading:
                    TJLoading(count: 3, height: 110)
                case .failed(let message):
                    TJErrorState(message: message, retry: {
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
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(theme.accent)
            }
            .accessibilityLabel("新增关注"))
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
                TJEmptyState(icon: "eye",
                             title: "还没有在关注的标的",
                             message: "去关注一只：写下触发条件，等它到位再决定要不要立项。",
                             actionTitle: "新增关注",
                             action: {
                                 Haptics.tap()
                                 sheet = .create
                             })
            case .converted:
                TJEmptyState(icon: "arrow.turn.down.right",
                             title: "还没有转成计划的关注",
                             message: "在关注列表里点开一只，立项之后就会出现在这里。")
            case .dropped:
                TJEmptyState(icon: "archivebox",
                             title: "没有作废的关注",
                             message: "放弃一个机会时写清原因，以后回看才知道当时在想什么。")
            }
        } else {
            TJSec(tab.label, subtitle: "\(rows.count) 只") {
                TJCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { pair in
                            NavigationLink(destination: WatchDetailView(watchID: pair.element.id)) {
                                TJWatchRow(watch: pair.element)
                            }
                            .buttonStyle(PlainButtonStyle())
                            .contentShape(Rectangle())
                            .hapticTap()
                            .contextMenu {
                                Button(action: {
                                    Haptics.tap()
                                    sheet = .edit(pair.element)
                                }) {
                                    Label("编辑", systemImage: "pencil")
                                }
                                if pair.element.status == "dropped" {
                                    Button(action: {
                                        Haptics.tap()
                                        restore(pair.element)
                                    }) {
                                        Label("恢复关注", systemImage: "arrow.uturn.backward")
                                    }
                                }
                            }
                            if pair.offset != rows.count - 1 {
                                TJDivider().padding(.leading, TJSpace.lg)
                            }
                        }
                    }
                }
            }
        }
    }

    private func reload() {
        state = .loading
        Task {
            await load()
        }
    }

    private func load() async {
        do {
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

    var status: String { return rawValue }
}
