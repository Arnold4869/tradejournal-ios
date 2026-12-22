import SwiftUI

// MARK: - 轮次表（H4）
//
// 三态：
//   A 一轮未平：只有当前轮次一行，平仓列「—」，R 列「持仓」；历史区不渲染
//   B 全平：所有行有平仓日期与 R；当前轮次区「—」
//   C 10+：每页 10 轮，底部分页「01–10 / 21 · 下一页 ›」
//
// 轮次序号一律用服务端返回的 seq，客户端不数。

struct RoundTable: View {
    let api: APIClient
    let symbol: String
    let current: DossierRound?
    let history: [DossierRound]
    let total: Int

    @State private var page = 1
    @State private var loadedHistory: [DossierRound] = []
    @State private var loadedTotal = 0
    @State private var loadedCurrent: DossierRound?

    var body: some View {
        VStack(spacing: 0) {
            currentSection
            historySection
        }
        .task(id: symbol) {
            page = 1
            loadedHistory = history
            loadedTotal = total
            loadedCurrent = current
            await load(1)
        }
    }

    private func load(_ targetPage: Int) async {
        guard !symbol.isEmpty else { return }
        do {
            let response = try await api.dossierRounds(symbol: symbol, page: targetPage, pageSize: 10)
            await MainActor.run {
                loadedHistory = response.history
                loadedTotal = response.total
                loadedCurrent = response.current
                page = response.page
            }
        } catch {
            // 保留当前页已有数据，不把整页打成错误页。
        }
    }

    // MARK: 当前轮次

    private var currentSection: some View {
        VStack(spacing: 0) {
            DossierSectionTitle(title: "当前轮次", note: currentNote)

            if let round = activeCurrent, round.isOpen {
                Text("\(DossierPager.two(round.seq)) · \(Self.shortDate(round.entryAt)) 起始 · \(TJFormat.qty(round.qty)) 股 · 名义 \(TJFormat.num(round.notional)) · 浮盈 \(TJFormat.signedMoney(round.pnl)) · 止损 \(TJFormat.price(round.stop)) · 风险额 \(TJFormat.num(round.riskAmount))")
                    .font(DossierTheme.bodySmall())
                    .foregroundColor(DossierTheme.ink2)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(DossierTheme.dash)
                    .font(DossierTheme.number(12))
                    .foregroundColor(DossierTheme.faint)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var activeCurrent: DossierRound? { loadedCurrent ?? current }

    private var effectiveTotal: Int { max(loadedTotal, total) }

    private var currentNote: String {
        guard let round = activeCurrent, round.isOpen else { return DossierTheme.dash }
        return "轮次 \(DossierPager.two(round.seq)) / \(DossierPager.two(effectiveTotal)) · 进行中"
    }

    // MARK: 历史轮次

    private var historySection: some View {
        VStack(spacing: 0) {
            DossierSectionTitle(title: "历史轮次", note: "平仓后结案")

            if allRows.isEmpty {
                Text(DossierTheme.dash)
                    .font(DossierTheme.number(12))
                    .foregroundColor(DossierTheme.faint)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                tableHeader
                ForEach(allRows) { row in
                    roundRow(row)
                }
                .padding(.horizontal, 20)

                if effectiveTotal > 10 {
                    pager
                }
            }
        }
    }

    /// 当前页的 history（服务端已按 seq 倒序分页），第一页额外并入当前轮次。
    private var allRows: [DossierRound] {
        let rows = loadedHistory.isEmpty ? history : loadedHistory
        var seen = Set<Int>()
        if page == 1, let cur = activeCurrent {
            return ([cur] + rows).filter { seen.insert($0.seq).inserted }
                .sorted { $0.seq < $1.seq }
        }
        return rows.filter { seen.insert($0.seq).inserted }
                   .sorted { $0.seq < $1.seq }
    }

    private var tableHeader: some View {
        HStack(spacing: 5) {
            Text("轮次").font(DossierTheme.number(9)).frame(width: 34, alignment: .leading)
            Text("建仓").font(DossierTheme.number(9)).frame(width: 62, alignment: .leading)
            Text("平仓").font(DossierTheme.number(9)).frame(width: 62, alignment: .leading)
            Text("持有").font(DossierTheme.number(9)).frame(width: 42, alignment: .leading)
            Text("盈亏").font(DossierTheme.number(9)).frame(maxWidth: .infinity, alignment: .leading)
            Text("R").font(DossierTheme.number(9)).frame(width: 54, alignment: .trailing)
        }
        .foregroundColor(DossierTheme.faint)
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) {
            DossierTheme.line.frame(height: 1).padding(.horizontal, 20)
        }
    }

    private func roundRow(_ round: DossierRound) -> some View {
        let isCurrent = activeCurrent?.seq == round.seq
        let hasClose = Self.hasText(round.closeAt)
        return HStack(spacing: 5) {
            Text(DossierPager.two(round.seq))
                .font(DossierTheme.number(10))
                .foregroundColor(isCurrent ? DossierTheme.accent : DossierTheme.faint)
                .frame(width: 34, alignment: .leading)
            Text(Self.shortDate(round.entryAt))
                .font(DossierTheme.number(10))
                .frame(width: 62, alignment: .leading)
            Text(hasClose ? Self.shortDate(round.closeAt) : DossierTheme.dash)
                .font(DossierTheme.number(10))
                .foregroundColor(hasClose ? DossierTheme.ink : DossierTheme.faint)
                .frame(width: 62, alignment: .leading)
            Text(round.holdingDays.map { "\($0) 日" } ?? DossierTheme.dash)
                .font(DossierTheme.number(10))
                .frame(width: 42, alignment: .leading)
            Text(TJFormat.signedMoney(round.pnl))
                .font(DossierTheme.number(10.5))
                .foregroundColor(DossierTheme.pnlColor(round.pnl))
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(round.isOpen ? "持仓" : TJFormat.r(round.r))
                .font(DossierTheme.number(10.5))
                .foregroundColor(round.isOpen ? DossierTheme.accent : DossierTheme.pnlColor(round.r))
                .frame(width: 54, alignment: .trailing)
        }
        .foregroundColor(DossierTheme.ink)
        .fontWeight(isCurrent ? .semibold : .regular)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            DossierTheme.line.frame(height: 1)
        }
    }

    private var pager: some View {
        HStack {
            Text("\(DossierPager.label(page: page, pageSize: 10, total: effectiveTotal)) · 下一页 ›")
                .font(DossierTheme.number(9))
                .foregroundColor(DossierTheme.faint)
            Spacer(minLength: 6)
            Button("‹") { Task { await load(max(1, page - 1)) } }
                .disabled(page <= 1)
            Button("下一页 ›") {
                Task { await load(min(DossierPager.pageCount(total: effectiveTotal, pageSize: 10), page + 1)) }
            }
            .disabled(page >= DossierPager.pageCount(total: effectiveTotal, pageSize: 10))
        }
        .font(DossierTheme.number(10))
        .foregroundColor(DossierTheme.accent)
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    // MARK: 工具

    static func hasText(_ text: String?) -> Bool {
        guard let text = text else { return false }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func shortDate(_ text: String?) -> String {
        guard let text = text, !text.isEmpty else { return DossierTheme.dash }
        if text.count >= 10 {
            return String(text.prefix(10).dropFirst(5))
        }
        return text
    }
}
