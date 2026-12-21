import SwiftUI

/// 计划列表的三个分段：在建仓 / 已计划 / 已平仓。
enum PlanSegment: Int, CaseIterable, Identifiable {
    case holding = 0
    case planned = 1
    case closed = 2

    var id: Int { return rawValue }

    var title: String {
        switch self {
        case .holding: return "在建仓"
        case .planned: return "已计划"
        case .closed: return "已平仓"
        }
    }

    var statuses: [String] {
        switch self {
        case .holding: return ["entered"]
        case .planned: return ["planned"]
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
            TJPage {
                TJSegmented(items: PlanSegment.allCases,
                            label: { $0.title },
                            selection: $segment)

                switch state {
                case .loading:
                    TJLoading(count: 3, height: 120)
                case .failed(let message):
                    TJErrorState(message: message, retry: {
                        reload()
                    })
                case .loaded:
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
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(theme.accent)
            }
            .accessibilityLabel("新建计划"))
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
            TJEmptyState(icon: "list.bullet.rectangle",
                         title: segment.emptyTitle,
                         message: searchText.isEmpty ? segment.emptyMessage : "没有匹配「\(searchText)」的计划。",
                         actionTitle: searchText.isEmpty ? "新建计划" : nil,
                         action: searchText.isEmpty ? { showCreate = true } : nil)
        } else {
            TJBand(segment.title, subtitle: "按服务端状态分组", trailing: "\(rows.count) 笔")
            TJTableHeader("标的 / 策略", columns: [("现价", TJGrid.quote),
                                                   ("已实现", TJGrid.money),
                                                   ("R", TJGrid.r)])
            TJList {
                ForEach(Array(rows.enumerated()), id: \.element.id) { pair in
                    NavigationLink(destination: PlanDetailView(planID: pair.element.id)) {
                        TJPlanRow(plan: pair.element)
                    }
                    .buttonStyle(PlainButtonStyle())
                    .contentShape(Rectangle())
                    .hapticTap()
                    if pair.offset != rows.count - 1 {
                        TJRowDivider()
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
