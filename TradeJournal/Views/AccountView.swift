import SwiftUI

/// 持仓（实仓账户）。所有数字来自 `GET /api/v1/account` 与成交流水，
/// App 只排版与转发，不重算市值/盈亏/权重。T+0 由服务端下发，只展示。
struct AccountView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    @State private var account: Account?
    @State private var fills: [AccountFill] = []
    @State private var state: LoadState = .loading
    @State private var sheet: AccountSheet?
    @State private var pendingDelete: AccountFill?
    @State private var busy = false

    var body: some View {
        NavigationView {
            TJPage {
                switch state {
                case .loading:
                    TJLoading(count: 3, height: 200)
                case .failed(let message):
                    TJErrorState(message: message, retry: {
                        reload()
                    })
                case .loaded:
                    if let account = account {
                        loadedBody(account)
                    }
                }
            }
            .navigationBarTitle("持仓", displayMode: .large)
            .navigationBarItems(trailing: Button(action: {
                Haptics.tap()
                sheet = .addFill
            }) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(theme.accent)
            }
            .accessibilityLabel("记一笔成交"))
            .refreshable {
                await load()
            }
            .onAppear {
                if account == nil {
                    reload()
                }
            }
            .sheet(item: $sheet, onDismiss: {
                reload()
            }) { which in
                switch which {
                case .capital:
                    AccountCapitalSheet(current: account?.initialCapital ?? 0, onSave: { value in
                        await saveCapital(value)
                    })
                case .addFill:
                    AccountFillEditView(account: account, editing: nil, onSave: { body in
                        await submitFill(body, editing: nil)
                    })
                    .environmentObject(session)
                case .editFill(let fill):
                    AccountFillEditView(account: account, editing: fill, onSave: { body in
                        await submitFill(body, editing: fill)
                    })
                    .environmentObject(session)
                }
            }
            .alert(item: $pendingDelete) { fill in
                Alert(title: Text("删除这笔成交？"),
                      message: Text("\(fill.sideLabel) \(TJFormat.qty(fill.qty)) \(fill.symbol) @ \(TJFormat.price(fill.price))，删除后余额和持仓会重新计算。"),
                      primaryButton: .destructive(Text("删除"), action: {
                          deleteFill(fill)
                      }),
                      secondaryButton: .cancel(Text("取消")))
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    // MARK: - Loaded

    @ViewBuilder
    private func loadedBody(_ account: Account) -> some View {
        TJBand("账户", subtitle: "实仓 · 全部数字来自服务端")
        TJAccountStatement(account: account,
                           actionTitle: account.initialCapital <= 0 ? "填写本金" : "改本金",
                           onAction: {
                               Haptics.tap()
                               sheet = .capital
                           })

        TJSpan(padding: TJSpace.md) {
            Button(action: {
                Haptics.tap()
                sheet = .addFill
            }) {
                HStack(spacing: TJSpace.sm) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                    Text("记一笔成交")
                        .font(TJType.subheadMedium())
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(TJSecondaryButtonStyle())
        }

        holdingsSection(account)

        if !fills.isEmpty {
            TJBand("成交流水", subtitle: "按时间倒序", trailing: "\(fills.count) 笔")
            TJList {
                ForEach(Array(fills.enumerated()), id: \.element.id) { pair in
                    fillRow(pair.element)
                    if pair.offset != fills.count - 1 {
                        TJRowDivider()
                    }
                }
            }
        }
    }

    // MARK: - Holdings

    private func holdingsSubtitle(_ account: Account) -> String {
        if account.holdings.isEmpty { return "还没有持仓" }
        return "\(account.holdings.count) 只 · 按浮动盈亏排序"
    }

    private func sortedHoldings(_ holdings: [Holding]) -> [Holding] {
        return holdings.sorted { lhs, rhs in
            switch (lhs.pnl, rhs.pnl) {
            case let (l?, r?):
                return l > r
            case (nil, _?):
                return false
            case (_?, nil):
                return true
            default:
                return false
            }
        }
    }

    @ViewBuilder
    private func holdingsSection(_ account: Account) -> some View {
        let rows = sortedHoldings(account.holdings)
        TJBand("持仓", subtitle: holdingsSubtitle(account))
        if account.holdings.isEmpty {
            TJSpan(bottomRule: true) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("还没记任何成交")
                        .font(TJType.bodyMedium())
                        .foregroundColor(theme.ink2)
                    Text("记一笔买入，这里就有了持仓。")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                }
            }
        } else {
            TJTableHeader("标的 / 数量 · 成本 · 市值",
                          columns: [("现价", TJGrid.quote),
                                    ("浮动盈亏", TJGrid.money)])
            TJList {
                ForEach(Array(rows.enumerated()), id: \.element.id) { pair in
                    NavigationLink(destination: HoldingDetailView(holding: pair.element)
                        .environmentObject(session)) {
                        holdingRow(pair.element)
                    }
                    .buttonStyle(PlainButtonStyle())
                    .hapticTap()
                    if pair.offset != rows.count - 1 {
                        TJRowDivider()
                    }
                }
            }
        }
    }

    private func holdingRow(_ holding: Holding) -> some View {
        let day = dayChange(holding)
        let lastText = holding.last == nil ? "—" : TJFormat.price(holding.last)
        let lastColor: Color = holding.last == nil ? theme.ink3 : day.color
        let pnlSecondary: String = {
            guard let pct = holding.pnlPct, pct.isFinite else { return "—" }
            return TJFormat.signedPct(pct)
        }()
        let pnlSecondaryColor: Color = {
            guard let pct = holding.pnlPct, pct.isFinite else { return theme.ink3 }
            return theme.pnlColor(pct)
        }()
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(holding.displayName)
                            .font(TJType.headline())
                            .foregroundColor(theme.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .layoutPriority(2)
                        if holding.isDayTrade {
                            TJT0Tag()
                        }
                    }
                    Text(positionLine(holding))
                        .font(TJType.number(10, weight: .regular))
                        .foregroundColor(theme.ink3)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, TJGrid.gutter)

                TJStackedCell(primary: lastText, primaryColor: lastColor,
                              secondary: day.text, secondaryColor: day.color,
                              width: TJGrid.quote)
                TJStackedCell(primary: TJFormat.signedMoney(holding.pnl),
                              primaryColor: theme.pnlColor(holding.pnl),
                              secondary: pnlSecondary,
                              secondaryColor: pnlSecondaryColor,
                              width: TJGrid.money)
            }

            HStack(spacing: TJSpace.xs) {
                Text("已实现")
                    .font(TJType.label())
                    .foregroundColor(theme.ink3)
                TJNum(TJFormat.signedMoney(holding.realized), size: 10, weight: .medium,
                      color: theme.pnlColor(holding.realized))
                if holding.last == nil && !holding.quoteNote.isEmpty {
                    Text("· \(holding.quoteNote)")
                        .font(TJType.micro())
                        .foregroundColor(theme.ink3)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, TJSpace.page)
        .padding(.vertical, TJSpace.rowV)
        .contentShape(Rectangle())
    }

    private func positionLine(_ holding: Holding) -> String {
        var parts: [String] = []
        parts.append("\(TJFormat.qty(holding.qty)) \(TJFormat.qtyUnit(market: holding.market, symbol: holding.symbol))")
        parts.append("成本 \(TJFormat.price(holding.avgCost))")
        parts.append("市值 \(TJFormat.money(holding.marketValue))")
        if let weight = holding.weight, weight.isFinite {
            parts.append("占 \(TJFormat.pct(weight))")
        }
        return parts.joined(separator: " · ")
    }

    private func dayChange(_ holding: Holding) -> (text: String, color: Color) {
        if let pct = holding.chgPct, pct.isFinite {
            return (TJFormat.signedPct(pct), theme.pnlColor(pct))
        }
        if let chg = holding.chg, chg.isFinite {
            return (TJFormat.signedMoney(chg), theme.pnlColor(chg))
        }
        return ("—", theme.ink3)
    }

    // MARK: - Fills

    private func fillRow(_ fill: AccountFill) -> some View {
        return HStack(alignment: .top, spacing: TJGrid.gutter) {
            Text(fill.sideLabel)
                .font(TJType.label())
                .foregroundColor(fill.side == "sell" ? theme.down : theme.up)
                .frame(width: 22, alignment: .leading)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(fill.name.isEmpty ? fill.symbol : fill.name)
                        .font(TJType.bodyMedium())
                        .foregroundColor(theme.ink)
                        .lineLimit(1)
                    if fill.isDayTrade {
                        TJT0Tag()
                    }
                }
                Text(TJFormat.day(fill.tradedAt)
                     + (fill.fee > 0 ? " · 费 \(TJFormat.money(fill.fee))" : ""))
                    .font(TJType.number(10, weight: .regular))
                    .foregroundColor(theme.ink3)
                    .lineLimit(1)
                if !fill.note.isEmpty {
                    Text(fill.note)
                        .font(TJType.readingSmall())
                        .foregroundColor(theme.ink2)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            TJStackedCell(primary: TJFormat.price(fill.price),
                          primaryColor: theme.ink,
                          secondary: "× \(TJFormat.qty(fill.qty))",
                          secondaryColor: theme.ink3,
                          width: 76)

            if !busy {
                Menu {
                    Button(action: {
                        Haptics.tap()
                        sheet = .editFill(fill)
                    }) {
                        Label("改", systemImage: "pencil")
                    }
                    Button(role: .destructive, action: {
                        Haptics.tap()
                        pendingDelete = fill
                    }) {
                        Label("删", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(theme.ink3)
                        .frame(width: 28, height: 26)
                        .contentShape(Rectangle())
                }
            } else {
                ProgressView()
                    .scaleEffect(0.7)
                    .frame(width: 28, height: 26)
            }
        }
        .padding(.horizontal, TJSpace.page)
        .padding(.vertical, TJSpace.rowV)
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
            let loadedAccount = try await session.api.account()
            let loadedFills = try await session.api.accountFills()
            await MainActor.run {
                account = loadedAccount
                fills = loadedFills.sorted { lhs, rhs in
                    if lhs.tradedAt != rhs.tradedAt { return lhs.tradedAt > rhs.tradedAt }
                    return lhs.id > rhs.id
                }
                state = .loaded
            }
        } catch {
            let message = accountErrorMessage(error)
            await MainActor.run {
                state = .failed(message)
            }
        }
    }

    private func accountErrorMessage(_ error: Error) -> String {
        if let apiError = error as? APIError, apiError.isUnavailable {
            return "服务端还没有持仓功能，需要先升级服务端。"
        }
        return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private func saveCapital(_ value: Double) async -> String? {
        do {
            let updated = try await session.api.setAccountCapital(value)
            await MainActor.run {
                account = updated
                state = .loaded
            }
            return nil
        } catch {
            return accountErrorMessage(error)
        }
    }

    private func submitFill(_ body: AccountFillBody, editing: AccountFill?) async -> String? {
        do {
            let updated: Account
            if let editing = editing {
                updated = try await session.api.updateAccountFill(id: editing.id, body)
            } else {
                updated = try await session.api.addAccountFill(body)
            }
            await MainActor.run {
                account = updated
                state = .loaded
            }
            return nil
        } catch {
            return accountErrorMessage(error)
        }
    }

    private func deleteFill(_ fill: AccountFill) {
        busy = true
        Task {
            do {
                let updated = try await session.api.deleteAccountFill(id: fill.id)
                await MainActor.run {
                    account = updated
                    busy = false
                    Haptics.success()
                }
                await load()
            } catch {
                let message = accountErrorMessage(error)
                await MainActor.run {
                    busy = false
                    state = .failed(message)
                }
            }
        }
    }
}

enum AccountSheet: Identifiable {
    case capital
    case addFill
    case editFill(AccountFill)

    var id: String {
        switch self {
        case .capital: return "capital"
        case .addFill: return "add"
        case .editFill(let fill): return "edit-\(fill.id)"
        }
    }
}
