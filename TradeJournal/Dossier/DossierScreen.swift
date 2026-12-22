import SwiftUI

// MARK: - 主屏状态

enum DossierRoute: Hashable {
    case column(ColumnKey)
    case cabinet
    case settings
}

enum DossierAlert: Identifiable {
    case message(String)

    var id: String {
        switch self {
        case .message(let text): return text
        }
    }
}

final class DossierStore: ObservableObject {
    let api: APIClient

    @Published var items: [DossierListItem] = []
    @Published var total: Int = 0
    @Published var page: Int = 1
    @Published var pageSize: Int = 50
    @Published var selectedID: String?
    @Published var search: String = ""
    @Published var columns = DossierColumns()
    @Published var current: DossierRound?
    @Published var history: [DossierRound] = []
    @Published var roundTotal: Int = 0
    @Published var detailName: String = ""
    @Published var detailMarket: String = ""
    @Published var detailDayTrade: Bool = false
    @Published var loading: Bool = true
    @Published var errorMessage: String?

    init(api: APIClient) {
        self.api = api
    }

    var selectedItem: DossierListItem? {
        guard let id = selectedID else { return nil }
        return items.first(where: { $0.id == id })
    }

    var globalIndex: Int {
        guard let id = selectedID,
              let offset = items.firstIndex(where: { $0.id == id }) else { return 0 }
        return (page - 1) * pageSize + offset + 1
    }

    var currentRoundSeq: Int {
        if let current = current { return current.seq }
        return history.last?.seq ?? 0
    }

    // MARK: 列表

    func loadList() async {
        loading = true
        errorMessage = nil
        do {
            let response = try await api.dossiers(search: search, page: page, pageSize: pageSize)
            // 50+ 时档案脊退化为检索 + 分页，每页 10 份。
            if response.total >= 50 && pageSize != 10 {
                pageSize = 10
                page = 1
                await loadList()
                return
            }
            items = response.items
            total = response.total
            if items.isEmpty {
                selectedID = nil
                loading = false
                return
            }
            if selectedID == nil || !items.contains(where: { $0.id == selectedID }) {
                selectedID = items[0].symbol
            }
            loading = false
            await loadDetail()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
            loading = false
        }
    }

    func applySearch(_ text: String) async {
        search = text
        page = 1
        await loadList()
    }

    func goPage(_ target: Int) async {
        let count = DossierPager.pageCount(total: total, pageSize: pageSize)
        let capped = max(1, min(count, target))
        page = capped
        await loadList()
    }

    /// 档案脊翻页：目标超出当前页就换页，再选中对应标的。
    func move(to newIndex: Int) async {
        guard total > 0 else { return }
        let target = max(1, min(total, newIndex))
        let targetPage = (target - 1) / pageSize + 1
        if targetPage != page {
            page = targetPage
            await loadList()
        }
        let offset = (page - 1) * pageSize
        let position = target - offset - 1
        if position >= 0 && position < items.count {
            selectedID = items[position].symbol
            await loadDetail()
        }
    }

    // MARK: 明细

    func loadDetail() async {
        guard let symbol = selectedID else { return }
        do {
            async let colsTask = api.dossierColumns(symbol: symbol)
            async let roundsTask = api.dossierRounds(symbol: symbol, page: 1, pageSize: 10)
            let cols = try await colsTask
            let rounds = try await roundsTask
            columns = cols.columns
            current = cols.currentRound ?? rounds.current
            history = rounds.history
            roundTotal = rounds.total
            detailName = cols.name
            detailMarket = cols.market
            detailDayTrade = cols.dayTrade
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - 主屏

struct DossierScreen: View {
    @EnvironmentObject private var session: SessionStore
    @StateObject private var store: DossierStore
    @State private var path = NavigationPath()
    @State private var showRecord = false
    @State private var showReview = false
    @State private var createMode: DossierCreateSheet.Mode?
    @State private var alertItem: DossierAlert?

    init(api: APIClient) {
        _store = StateObject(wrappedValue: DossierStore(api: api))
    }

    var body: some View {
        Group {
            if store.loading && store.items.isEmpty {
                ProgressView("读取档案…")
                    .foregroundColor(DossierTheme.ink2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(DossierTheme.paper)
            } else if let error = store.errorMessage, store.items.isEmpty {
                VStack(spacing: 16) {
                    Text(error)
                        .font(DossierTheme.bodySmall())
                        .foregroundColor(DossierTheme.ink2)
                        .multilineTextAlignment(.center)
                    Button("重试") {
                        Task { await store.loadList() }
                    }
                    .font(DossierTheme.body())
                    .foregroundColor(DossierTheme.accent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DossierTheme.paper)
            } else if store.items.isEmpty {
                DossierEmpty(
                    onWatch: { createMode = .watch },
                    onPlan: { createMode = .plan },
                    onTrade: { showRecord = true }
                )
            } else {
                mainContent
            }
        }
        .navigationDestination(for: DossierRoute.self) { route in
            switch route {
            case .column(let key):
                ColumnDetail(
                    symbol: store.selectedID ?? "",
                    name: store.detailName,
                    dayTrade: store.detailDayTrade,
                    roundSeq: store.currentRoundSeq,
                    planID: store.current?.planID ?? store.columns.thesis.planID,
                    key: key,
                    columns: store.columns,
                    api: store.api,
                    onChanged: { Task { await store.loadList() } }
                )
                .environmentObject(session)
            case .cabinet:
                CabinetScreen(api: store.api)
                    .environmentObject(session)
            case .settings:
                DossierSettings(api: store.api)
                    .environmentObject(session)
            }
        }
        .sheet(isPresented: $showRecord) {
            RecordSheet(
                api: store.api,
                symbol: store.selectedID ?? "",
                name: store.detailName,
                dossierMarket: store.detailMarket,
                dayTrade: store.detailDayTrade,
                roundSeq: store.currentRoundSeq,
                planID: store.current?.planID,
                onSaved: { Task { await store.loadList() } }
            )
            .environmentObject(session)
        }
        .sheet(isPresented: $showReview) {
            ReviewSheet(
                api: store.api,
                symbol: store.selectedID ?? "",
                name: store.detailName,
                dayTrade: store.detailDayTrade,
                roundSeq: store.currentRoundSeq,
                planID: store.current?.planID,
                onSaved: { Task { await store.loadList() } }
            )
            .environmentObject(session)
        }
        .sheet(item: $createMode) { mode in
            DossierCreateSheet(
                mode: mode,
                api: store.api,
                onCreated: { Task { await store.loadList() } }
            )
            .environmentObject(session)
        }
        // 同一视图只挂一个 .alert，用 enum 驱动，避免被最后一个覆盖。
        .alert(item: $alertItem) { item in
            Alert(title: Text("档案"), message: Text(item.id))
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button("记成交") { showRecord = true }
                    .foregroundColor(DossierTheme.accent)
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button("档案柜") { path.append(DossierRoute.cabinet) }
                    Button("复盘") { showReview = true }
                    Button("设置") { path.append(DossierRoute.settings) }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundColor(DossierTheme.accent)
                }
            }
        }
        .task {
            await store.loadList()
        }
    }

    private var mainContent: some View {
        ScrollView {
            DossierRidge(
                current: store.globalIndex,
                total: store.total,
                onMove: { index in Task { await store.move(to: index) } },
                search: $store.search,
                onSearch: { text in Task { await store.applySearch(text) } },
                page: store.page,
                pageCount: DossierPager.pageCount(total: store.total, pageSize: store.pageSize),
                onPage: { page in Task { await store.goPage(page) } }
            )

            if let item = store.selectedItem {
                DossierHeader(item: item, index: store.globalIndex, total: store.total)
            }

            ColumnList(columns: store.columns) { key in
                path.append(DossierRoute.column(key))
            }

            RoundTable(
                api: store.api,
                symbol: store.selectedID ?? "",
                current: store.current,
                history: store.history,
                total: store.roundTotal
            )
        }
        .background(DossierTheme.paper)
    }
}
