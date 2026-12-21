import SwiftUI

/// 持仓详情：头部 → K 线（成本线 + 成交点）→ 持仓摘要 → 历史成交 → 记一笔。
struct HoldingDetailView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    var holding: Holding

    @State private var account: Account?
    @State private var fills: [AccountFill] = []
    @State private var state: LoadState = .loading
    @State private var showAddFill = false

    private var current: Holding {
        if let account = account,
           let fresh = account.holdings.first(where: { $0.id == holding.id }) {
            return fresh
        }
        return holding
    }

    private var holdingFills: [AccountFill] {
        return fills.filter { $0.symbol == holding.symbol && $0.market == holding.market }
    }

    var body: some View {
        TJPage {
            switch state {
            case .loading:
                TJLoading(count: 3, height: 200)
            case .failed(let message):
                TJErrorState(message: message, retry: {
                    reload()
                })
            case .loaded:
                loadedBody(current)
            }
        }
        .navigationBarTitle(current.displayName, displayMode: .inline)
        .background(theme.ground.ignoresSafeArea())
        .refreshable {
            await load()
        }
        .onAppear {
            if account == nil && fills.isEmpty {
                reload()
            }
        }
        .sheet(isPresented: $showAddFill, onDismiss: {
            reload()
        }) {
            AccountFillEditView(account: account, editing: nil, prefill: holding, onSave: { body in
                await addFill(body)
            })
            .environmentObject(session)
        }
    }

    @ViewBuilder
    private func loadedBody(_ h: Holding) -> some View {
        TJBlock {
            headerCard(h)
        }

        TJBlock {
            KLineCard(symbol: h.symbol, name: h.name, market: h.market,
                      overlays: KOverlays.forHolding(h, fills: holdingFills))
        }

        TJSec("持仓摘要") {
            summaryCard(h)
        }

        if !holdingFills.isEmpty {
            TJSec("这只的历史成交", subtitle: "\(holdingFills.count) 笔") {
                fillsCard(holdingFills)
            }
        }

        NavigationLink(destination: TimelineView(symbol: h.symbol,
                                                 market: h.market,
                                                 name: h.name)
            .environmentObject(session)) {
            Text("查看这只票的时间线")
        }
        .buttonStyle(TJSecondaryButtonStyle())

        Button(action: {
            Haptics.tap()
            showAddFill = true
        }) {
            Text("＋ 记一笔")
        }
        .buttonStyle(TJSecondaryButtonStyle())
    }

    private func headerCard(_ h: Holding) -> some View {
        return TJCard {
            VStack(alignment: .leading, spacing: TJSpace.sm) {
                HStack(alignment: .firstTextBaseline, spacing: TJSpace.sm) {
                    Text(h.displayName)
                        .font(TJType.title())
                        .foregroundColor(theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(2)
                    Text(h.symbol)
                        .font(TJType.number(13, weight: .semibold))
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                    if h.isDayTrade {
                        TJPill("T+0", tint: theme.accent)
                    }
                    Spacer(minLength: 4)
                    TJNum(TJFormat.price(h.last), size: 17, weight: .bold)
                    dayChgText(h)
                }

                if h.last == nil && !h.quoteNote.isEmpty {
                    Text(h.quoteNote)
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                }
            }
        }
    }

    private func summaryCard(_ h: Holding) -> some View {
        return TJCard {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                HStack(spacing: TJSpace.sm) {
                    TJStat("数量",
                           "\(TJFormat.qty(h.qty)) \(TJFormat.qtyUnit(market: h.market, symbol: h.symbol))",
                           color: theme.ink, size: 14)
                    TJStat("成本", TJFormat.price(h.avgCost), color: theme.ink, size: 14)
                    TJStat("市值", TJFormat.money(h.marketValue), color: theme.ink, size: 14)
                }

                HStack(spacing: TJSpace.sm) {
                    TJStat("浮动盈亏", pnlText(h), color: theme.pnlColor(h.pnl), size: 14)
                    TJStat("占比", TJFormat.pct(h.weight), color: theme.ink2, size: 14)
                    TJStat("已实现", TJFormat.signedMoney(h.realized),
                           color: theme.pnlColor(h.realized), size: 14)
                }

                if let dayText = dayText(h) {
                    TJKVRow("当日", dayText.text, mono: true, color: theme.pnlColor(dayText.value))
                }
            }
        }
    }

    private func fillsCard(_ rows: [AccountFill]) -> some View {
        return TJCard(padding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { pair in
                    fillRow(pair.element)
                    if pair.offset != rows.count - 1 {
                        TJDivider().padding(.leading, TJSpace.lg)
                    }
                }
            }
        }
    }

    private func fillRow(_ fill: AccountFill) -> some View {
        return HStack(alignment: .top, spacing: TJSpace.sm) {
            Text(fill.sideLabel)
                .font(TJType.captionMedium())
                .foregroundColor(fill.side == "sell" ? theme.down : theme.up)
                .frame(width: 34, alignment: .leading)
            VStack(alignment: .leading, spacing: TJSpace.xs) {
                HStack(spacing: 6) {
                    TJNum(TJFormat.price(fill.price), size: 13, weight: .medium)
                    Text("×")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                    TJNum(TJFormat.qty(fill.qty), size: 12, weight: .regular, color: theme.ink2)
                    if fill.isDayTrade {
                        TJT0Tag()
                    }
                }
                Text(TJFormat.dateTime(fill.tradedAt)
                     + (fill.fee > 0 ? " · 费 \(TJFormat.money(fill.fee))" : ""))
                    .font(TJType.number(11, weight: .regular))
                    .foregroundColor(theme.ink3)
                if !fill.note.isEmpty {
                    Text(fill.note)
                        .font(TJType.caption())
                        .foregroundColor(theme.ink2)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, TJSpace.lg)
        .padding(.vertical, TJSpace.md)
    }

    @ViewBuilder
    private func dayChgText(_ h: Holding) -> some View {
        if let pct = h.chgPct, pct.isFinite {
            Text(TJFormat.signedPct(pct))
                .font(TJType.number(12, weight: .regular))
                .foregroundColor(theme.pnlColor(pct))
        } else if let chg = h.chg, chg.isFinite {
            Text(TJFormat.signedMoney(chg))
                .font(TJType.number(12, weight: .regular))
                .foregroundColor(theme.pnlColor(chg))
        }
    }

    private func pnlText(_ h: Holding) -> String {
        let amount = TJFormat.signedMoney(h.pnl)
        if let pct = h.pnlPct, pct.isFinite {
            return amount + " (" + TJFormat.signedPct(pct) + ")"
        }
        return amount
    }

    private func dayText(_ h: Holding) -> (text: String, value: Double)? {
        if let chg = h.chg, chg.isFinite {
            var text = TJFormat.signedMoney(chg)
            if let pct = h.chgPct, pct.isFinite {
                text += " · " + TJFormat.signedPct(pct)
            }
            return (text, chg)
        }
        if let pct = h.chgPct, pct.isFinite {
            return (TJFormat.signedPct(pct), pct)
        }
        return nil
    }

    // MARK: - Data

    private func reload() {
        state = .loading
        Task {
            await load()
        }
    }

    private func load() async {
        do {
            let loadedFills = try await session.api.accountFills(symbol: holding.symbol,
                                                                 market: holding.market)
            let loadedAccount = try? await session.api.account()
            await MainActor.run {
                fills = loadedFills.sorted { lhs, rhs in
                    if lhs.tradedAt != rhs.tradedAt { return lhs.tradedAt > rhs.tradedAt }
                    return lhs.id > rhs.id
                }
                account = loadedAccount
                state = .loaded
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                state = .failed(message)
            }
        }
    }

    private func addFill(_ body: AccountFillBody) async -> String? {
        do {
            _ = try await session.api.addAccountFill(body)
            return nil
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
