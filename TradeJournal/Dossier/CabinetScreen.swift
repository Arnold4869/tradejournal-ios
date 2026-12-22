import SwiftUI

// MARK: - 档案柜（H8）

struct CabinetScreen: View {
    @EnvironmentObject private var session: SessionStore

    let api: APIClient

    enum SortMode: String, CaseIterable, Identifiable {
        case activity, pnl, recent

        var id: String { return rawValue }

        var label: String {
            switch self {
            case .activity: return "按活跃度"
            case .pnl: return "按累计盈亏"
            case .recent: return "按最近操作"
            }
        }
    }

    @State private var items: [DossierListItem] = []
    @State private var total = 0
    @State private var summary = DossierSummaryResponse()
    @State private var sort: SortMode = .activity
    @State private var search = ""
    @State private var page = 1
    @State private var loading = true
    @State private var debounceTask: Task<Void, Never>?

    private let pageSize = 10

    var body: some View {
        ScrollView {
            header
            segmented

            if total >= 50 {
                searchRow
            }

            DossierSectionTitle(title: "按标的汇总", note: "当前排序 · \(sort.label)")
            table
            sortNote

            DossierSectionTitle(title: "轮次分布", note: "按持有天数")
            distribution
        }
        .background(DossierTheme.paper)
        .navigationTitle("档案柜")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onDisappear { debounceTask?.cancel() }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("CABINET · BY SYMBOL")
                .font(DossierTheme.kicker())
                .foregroundColor(DossierTheme.faint)
            Text("档案柜")
                .font(.system(size: 27, weight: .semibold, design: .serif))
                .foregroundColor(DossierTheme.ink)
                .padding(.top, 5)
            Text(summaryText)
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink2)
                .padding(.top, 7)
                .padding(.bottom, 11)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .overlay(alignment: .bottom) {
            DossierTheme.ink.frame(height: 1.5)
        }
    }

    private var summaryText: String {
        let winRate = summary.winRate.map { String(format: "%.0f%%", $0 * 100) } ?? DossierTheme.dash
        return "\(summary.total) 份档案 · \(summary.totalRounds) 轮 · 平仓 \(summary.closedRounds) 轮 · 胜率 \(winRate) · 平均 \(TJFormat.r(summary.avgR))"
    }

    private var segmented: some View {
        HStack(spacing: 18) {
            ForEach(SortMode.allCases) { option in
                Button {
                    sort = option
                } label: {
                    Text(option.label)
                        .font(DossierTheme.body())
                        .foregroundColor(sort == option ? DossierTheme.accent : DossierTheme.faint)
                        .overlay(alignment: .bottom) {
                            if sort == option {
                                DossierTheme.accent.frame(height: 2)
                                    .offset(y: 6)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) {
            DossierTheme.line.frame(height: 1)
        }
    }

    private var searchRow: some View {
        HStack(spacing: 8) {
            Text("检索").font(DossierTheme.bodySmall()).foregroundColor(DossierTheme.ink2)
            TextField("代码 / 名称", text: $search)
                .font(DossierTheme.number(10))
                .onChange(of: search) { newValue in
                    debounceTask?.cancel()
                    debounceTask = Task {
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        guard !Task.isCancelled else { return }
                        page = 1
                        await load()
                    }
                }
        }
        .padding(.horizontal, 20)
        .padding(.top, 9)
    }

    // MARK: 表

    private var sortedItems: [DossierListItem] {
        switch sort {
        case .activity:
            return items.sorted {
                if $0.rounds != $1.rounds { return $0.rounds > $1.rounds }
                return ($0.lastActivityAt ?? "") > ($1.lastActivityAt ?? "")
            }
        case .pnl:
            return items.sorted {
                let a = $0.totalPnl ?? -Double.infinity
                let b = $1.totalPnl ?? -Double.infinity
                return a > b
            }
        case .recent:
            return items.sorted { ($0.lastActivityAt ?? "") > ($1.lastActivityAt ?? "") }
        }
    }

    private var table: some View {
        VStack(spacing: 0) {
            tableHeader
            ForEach(sortedItems) { item in
                cabinetRow(item)
            }
            if total > pageSize {
                pager
            }
        }
        .padding(.horizontal, 20)
    }

    private var tableHeader: some View {
        HStack(spacing: 5) {
            Text("标的").font(DossierTheme.number(9)).frame(width: 60, alignment: .leading)
            Text("名称").font(DossierTheme.number(9)).frame(maxWidth: .infinity, alignment: .leading)
            Text("轮次").font(DossierTheme.number(9)).frame(width: 34, alignment: .trailing)
            Text("胜").font(DossierTheme.number(9)).frame(width: 34, alignment: .trailing)
            Text("累计盈亏").font(DossierTheme.number(9)).frame(width: 66, alignment: .trailing)
            Text("R").font(DossierTheme.number(9)).frame(width: 44, alignment: .trailing)
        }
        .foregroundColor(DossierTheme.faint)
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) {
            DossierTheme.line.frame(height: 1)
        }
    }

    private func cabinetRow(_ item: DossierListItem) -> some View {
        HStack(spacing: 5) {
            Text(item.symbol)
                .font(DossierTheme.number(10))
                .foregroundColor(DossierTheme.faint)
                .frame(width: 60, alignment: .leading)
            HStack(spacing: 5) {
                Text(item.name)
                    .font(.system(size: 11))
                    .foregroundColor(DossierTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                DossierMarketBadge(dayTrade: item.dayTrade)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(DossierPager.two(item.rounds))
                .font(DossierTheme.number(10.5))
                .frame(width: 34, alignment: .trailing)
            Text(item.closedRounds > 0 ? "\(item.wins)" : DossierTheme.dash)
                .font(DossierTheme.number(10.5))
                .foregroundColor(item.closedRounds > 0 ? DossierTheme.ink : DossierTheme.faint)
                .frame(width: 34, alignment: .trailing)
            Text(DossierHeader.signedCompact(item.totalPnl))
                .font(DossierTheme.number(10.5))
                .foregroundColor(DossierTheme.pnlColor(item.totalPnl))
                .frame(width: 66, alignment: .trailing)
            Text(TJFormat.r(item.avgR))
                .font(DossierTheme.number(10.5))
                .foregroundColor(DossierTheme.pnlColor(item.avgR))
                .frame(width: 44, alignment: .trailing)
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            DossierTheme.line.frame(height: 1)
        }
    }

    private var pager: some View {
        HStack {
            Text("\(DossierPager.label(page: page, pageSize: pageSize, total: total)) · 下一页 ›")
                .font(DossierTheme.number(9))
                .foregroundColor(DossierTheme.faint)
            Spacer(minLength: 6)
            Button("‹") { Task { await goPage(page - 1) } }.disabled(page <= 1)
            Button("下一页 ›") { Task { await goPage(page + 1) } }
                .disabled(page >= DossierPager.pageCount(total: total, pageSize: pageSize))
        }
        .font(DossierTheme.number(10))
        .foregroundColor(DossierTheme.accent)
        .padding(.top, 8)
    }

    private var sortNote: some View {
        Text("活跃度 = 最近 30 日写入次数 · 累计盈亏 = 已平仓合计 · 最近操作 = 最后写入时间；切换只改顺序，不改字段。50+ 份时先检索再排序。")
            .font(DossierTheme.number(9))
            .foregroundColor(DossierTheme.faint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 10)
    }

    private var distribution: some View {
        VStack(alignment: .leading, spacing: 4) {
            let d = summary.distribution
            Text("1–3 日 \(d.d1To3) 轮 · 4–7 日 \(d.d4To7) 轮 · 8–14 日 \(d.d8To14) 轮 · >14 日 \(d.over14) 轮")
            Text("最长 \(summary.longestDays.map(String.init) ?? DossierTheme.dash) 日 · 中位 \(summary.medianDays.map(String.init) ?? DossierTheme.dash) 日 · 单轮最大 \(DossierHeader.signedCompact(summary.maxRoundPnL)) / \(TJFormat.r(summary.maxRoundR))")
        }
        .font(DossierTheme.bodySmall())
        .foregroundColor(DossierTheme.ink2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }

    // MARK: 加载

    private func load() async {
        loading = true
        do {
            async let listTask = api.dossiers(search: search, page: page, pageSize: pageSize)
            async let summaryTask = api.dossierSummary()
            let response = try await listTask
            let stats = try await summaryTask
            items = response.items
            total = response.total
            summary = stats
        } catch {
            items = []
        }
        loading = false
    }

    private func goPage(_ target: Int) async {
        let count = DossierPager.pageCount(total: total, pageSize: pageSize)
        page = max(1, min(count, target))
        await load()
    }
}
