import SwiftUI

/// The three list segments fixed by the spec: positions, planned, closed.
enum PlanSegment: Int, CaseIterable, Identifiable {
    case holding = 0
    case planned = 1
    case closed = 2

    var id: Int { return rawValue }

    var title: String {
        switch self {
        // 1.21.0：「持仓中」→「在建仓」。主导航第 5 个 Tab 叫「持仓」（实仓
        // 账户），分段再叫「持仓中」就是同名不同义；状态词表里的
        // PlanStatus.entered「持仓中」保留（见 Plan.swift，那是状态标签）。
        case .holding: return "在建仓"
        case .planned: return "已计划"
        case .closed: return "已平仓"
        }
    }

    /// Server-side statuses making up this segment.
    var statuses: [String] {
        switch self {
        case .holding: return ["entered"]
        // 只有 planned。`watching` 是 watch 表的状态，不是 plan 的：
        // 服务端 planStatuses 白名单是 planned/entered/closed/reviewed/cancelled，
        // 带上 watching 会被整条查询拒掉。
        case .planned: return ["planned"]
        // cancelled is the server's plan-level 放弃 state; dropped belongs to
        // the watchlist and never appears on a plan.
        case .closed: return ["closed", "reviewed", "cancelled"]
        }
    }

    var emptyTitle: String {
        switch self {
        case .holding: return "还没有在建仓的计划"
        case .planned: return "还没有待进场的计划"
        case .closed: return "还没有平仓记录"
        }
    }

    var emptyMessage: String {
        switch self {
        case .holding: return "进场后成交会记录在这里，盈亏按实际成交计算。"
        case .planned: return "写下买点、止损和理由，等于先跟自己签一份合同。"
        case .closed: return "平仓并复盘后，历史会留在这里供以后对照。"
        }
    }
}

struct PlanListView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    @State private var plans: [Plan] = []
    @State private var state: LoadState = .loading
    @State private var segment: PlanSegment = .holding
    @State private var searchText: String = ""
    @State private var showCreate: Bool = false

    var body: some View {
        NavigationView {
            PageScroll {
                // 1.21.0：分段控件与关注列表统一为手写按钮条（公共组件
                // SegmentedBar，样式即原 WatchListView.segmentButton）。
                // 系统胶囊被三个「持仓中/已计划/已平仓」压得太窄，见 P0-1。
                FloatingCard(padding: 0) {
                    SegmentedBar(items: PlanSegment.allCases,
                                 label: { $0.title },
                                 selection: $segment)
                        .padding(8)
                }

                if case .loading = state {
                    LoadingCards(count: 3, height: 120)
                } else if case .failed(let message) = state {
                    ErrorBanner(message: message, retry: {
                        reload()
                    })
                } else {
                    content
                }
            }
            .navigationBarTitle("计划", displayMode: .large)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "代码 / 名称 / 策略")
            .navigationBarItems(trailing: Button(action: {
                showCreate = true
                Haptics.tap()
            }) {
                Image(systemName: "plus")
                    .foregroundColor(theme.accent)
            })
            .refreshable {
                await load()
            }
            .onAppear {
                if plans.isEmpty && !isLoaded {
                    reload()
                }
            }
            .sheet(isPresented: $showCreate, onDismiss: {
                reload()
            }) {
                PlanEditView(mode: .create)
                    .environmentObject(session)
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var isLoaded: Bool {
        if case .loaded = state { return true }
        return false
    }

    private var filtered: [Plan] {
        let bySegment = plans.filter { plan in
            segment.statuses.contains(plan.status)
        }
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !keyword.isEmpty else {
            return bySegment
        }
        return bySegment.filter { plan in
            return plan.symbol.lowercased().contains(keyword)
                || plan.name.lowercased().contains(keyword)
                || plan.strategyName.lowercased().contains(keyword)
                || plan.thesis.lowercased().contains(keyword)
        }
    }

    @ViewBuilder
    private var content: some View {
        let rows = filtered
        if rows.isEmpty {
            EmptyStateView(icon: "list.bullet.rectangle",
                           title: segment.emptyTitle,
                           message: searchText.isEmpty ? segment.emptyMessage : "没有匹配「\(searchText)」的计划。",
                           actionTitle: searchText.isEmpty ? "新建计划" : nil,
                           action: searchText.isEmpty ? { showCreate = true } : nil)
        } else {
            ForEach(rows) { plan in
                NavigationLink(destination: PlanDetailView(planID: plan.id)) {
                    PlanRow(plan: plan)
                }
                .buttonStyle(PlainButtonStyle())
                // 1.19.0：点缩略图也要能进详情（老板：「我的意思是点那个 K 线
                // 也能进到详情」）。`PlanRow` 内部已经给自己的 VStack 加了
                // `.contentShape(Rectangle())`，这里在 NavigationLink 的 label
                // 外面再兜一层：两处叠加不冲突，任一处生效就够——
                // 这一条是「即使某天有人把 Row 内部的 contentShape 删了，
                // 列表页仍然点得动」的保险。
                .contentShape(Rectangle())
                .hapticTap()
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
            let loaded = try await session.api.plans()
            await MainActor.run {
                plans = loaded
                state = .loaded
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                state = .failed(message)
            }
        }
    }
}
