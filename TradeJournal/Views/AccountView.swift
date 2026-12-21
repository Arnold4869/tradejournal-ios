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
                    .font(.system(size: 16, weight: .semibold))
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
        TJBlock {
            summaryCard(account)
        }

        TJSec("持仓", subtitle: holdingsSubtitle(account)) {
            holdingsCard(account)
        }

        Button(action: {
            Haptics.tap()
            sheet = .addFill
        }) {
            Text("＋ 记一笔成交")
        }
        .buttonStyle(TJSecondaryButtonStyle())

        if !fills.isEmpty {
            TJSec("成交流水", subtitle: "\(fills.count) 笔") {
                TJCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(fills.enumerated()), id: \.element.id) { pair in
                            fillRow(pair.element)
                            if pair.offset != fills.count - 1 {
                                TJDivider().padding(.leading, TJSpace.lg)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Summary

    private func summaryCard(_ account: Account) -> some View {
        return TJCard {
            if account.initialCapital <= 0 {
                VStack(alignment: .leading, spacing: TJSpace.sm) {
                    Text("还没填本金")
                        .font(TJType.headline())
                        .foregroundColor(theme.ink)
                    Text("填了才能算余额、收益率和每只标的的占比。")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(action: {
                        Haptics.tap()
                        sheet = .capital
                    }) {
                        Text("填写本金")
                    }
                    .buttonStyle(TJSecondaryButtonStyle())
                }
            } else {
                VStack(alignment: .leading, spacing: TJSpace.md) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("总资产")
                            .font(TJType.caption())
                            .foregroundColor(theme.ink3)
                        Spacer(minLength: 4)
                        Button(action: {
                            Haptics.tap()
                            sheet = .capital
                        }) {
                            Text("改本金")
                                .font(TJType.captionMedium())
                                .foregroundColor(theme.accent)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                    TJNum(TJFormat.money(account.totalAssets), size: 28, weight: .bold, color: theme.ink)

                    if let dayPnL = account.dayPnL, dayPnL.isFinite {
                        HStack(alignment: .firstTextBaseline, spacing: TJSpace.xs) {
                            Text("今日")
                                .font(TJType.caption())
                                .foregroundColor(theme.ink3)
                            TJNum(TJFormat.signedMoney(dayPnL), size: 14, weight: .medium,
                                  color: theme.pnlColor(dayPnL))
                            Spacer(minLength: 0)
                        }
                    }

                    HStack(alignment: .top, spacing: TJSpace.sm) {
                        TJStat("持仓市值", TJFormat.money(account.marketValue), color: theme.ink, size: 14)
                        TJStat("可用余额", TJFormat.money(account.cash), color: theme.ink, size: 14)
                        TJStat("总盈亏", TJFormat.signedMoney(account.totalPnL),
                               color: theme.pnlColor(account.totalPnL), size: 14)
                    }

                    HStack(alignment: .top, spacing: TJSpace.sm) {
                        TJStat("本金", TJFormat.money(account.initialCapital), color: theme.ink2, size: 13)
                        TJStat("已实现", TJFormat.signedMoney(account.realized),
                               color: theme.pnlColor(account.realized), size: 13)
                        TJStat("浮动盈亏", TJFormat.signedMoney(account.unrealized),
                               color: theme.pnlColor(account.unrealized), size: 13)
                    }

                    if let pct = account.pnlPct, pct.isFinite {
                        Text("总收益率 \(TJFormat.signedPct(pct))")
                            .font(TJType.caption())
                            .foregroundColor(theme.pnlColor(pct))
                    }

                    if account.pricesMissing > 0 {
                        Text("\(account.pricesMissing) 只无行情，未计入市值")
                            .font(TJType.caption())
                            .foregroundColor(theme.ink3)
                    } else if !account.quoteNote.isEmpty {
                        Text(account.quoteNote)
                            .font(TJType.caption())
                            .foregroundColor(theme.ink3)
                    }
                }
            }
        }
    }

    // MARK: - Holdings

    private func holdingsSubtitle(_ account: Account) -> String {
        if account.holdings.isEmpty { return "还没有持仓" }
        return "\(account.holdings.count) 只"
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
    private func holdingsCard(_ account: Account) -> some View {
        let rows = sortedHoldings(account.holdings)
        TJCard(padding: 0) {
            if account.holdings.isEmpty {
                VStack(alignment: .leading, spacing: TJSpace.xs) {
                    Text("还没记任何成交")
                        .font(TJType.bodyMedium())
                        .foregroundColor(theme.ink2)
                    Text("记一笔买入，这里就有了持仓。")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                }
                .padding(TJSpace.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { pair in
                        NavigationLink(destination: HoldingDetailView(holding: pair.element)
                            .environmentObject(session)) {
                            holdingRow(pair.element)
                        }
                        .buttonStyle(PlainButtonStyle())
                        .hapticTap()
                        if pair.offset != rows.count - 1 {
                            TJDivider().padding(.leading, TJSpace.lg)
                        }
                    }
                }
            }
        }
    }

    private func holdingRow(_ holding: Holding) -> some View {
        return VStack(alignment: .leading, spacing: TJSpace.xs + 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(holding.displayName)
                    .font(TJType.bodyMedium())
                    .foregroundColor(theme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(2)
                Text(holding.symbol)
                    .font(TJType.number(11, weight: .medium))
                    .foregroundColor(theme.ink3)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                if holding.isDayTrade {
                    TJT0Tag()
                }
                Spacer(minLength: 4)
                TJNum(TJFormat.price(holding.last), size: 14, weight: .semibold,
                      color: holding.last == nil ? theme.ink3 : theme.ink)
                dayChgText(holding)
            }

            Text("\(TJFormat.qty(holding.qty)) \(TJFormat.qtyUnit(market: holding.market, symbol: holding.symbol))"
                 + " · 成本 \(TJFormat.price(holding.avgCost))"
                 + " · 市值 \(TJFormat.money(holding.marketValue))")
                .font(TJType.number(11, weight: .regular))
                .foregroundColor(theme.ink3)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            HStack(spacing: 6) {
                TJNum(TJFormat.signedMoney(holding.pnl), size: 13, weight: .medium,
                      color: theme.pnlColor(holding.pnl))
                if let pct = holding.pnlPct, pct.isFinite {
                    Text("(\(TJFormat.signedPct(pct)))")
                        .font(TJType.number(12, weight: .regular))
                        .foregroundColor(theme.pnlColor(holding.pnl))
                }
                Spacer(minLength: 4)
                Text("已实现 \(TJFormat.signedMoney(holding.realized))")
                    .font(TJType.number(11, weight: .regular))
                    .foregroundColor(theme.pnlColor(holding.realized))
                    .lineLimit(1)
                if let weight = holding.weight, weight.isFinite {
                    Text("· 占 \(TJFormat.pct(weight))")
                        .font(TJType.number(11, weight: .regular))
                        .foregroundColor(theme.ink3)
                        .lineLimit(1)
                }
            }

            if holding.last == nil && !holding.quoteNote.isEmpty {
                Text(holding.quoteNote)
                    .font(TJType.micro())
                    .foregroundColor(theme.ink3)
            }
        }
        .padding(.horizontal, TJSpace.lg)
        .padding(.vertical, TJSpace.md)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func dayChgText(_ holding: Holding) -> some View {
        if let pct = holding.chgPct, pct.isFinite {
            Text(TJFormat.signedPct(pct))
                .font(TJType.number(11, weight: .regular))
                .foregroundColor(theme.pnlColor(pct))
                .fixedSize(horizontal: true, vertical: false)
        } else if let chg = holding.chg, chg.isFinite {
            Text(TJFormat.signedMoney(chg))
                .font(TJType.number(11, weight: .regular))
                .foregroundColor(theme.pnlColor(chg))
                .fixedSize(horizontal: true, vertical: false)
        } else {
            Text("—")
                .font(TJType.number(11, weight: .regular))
                .foregroundColor(theme.ink3)
        }
    }

    // MARK: - Fills

    private func fillRow(_ fill: AccountFill) -> some View {
        return HStack(alignment: .top, spacing: TJSpace.sm) {
            VStack(alignment: .leading, spacing: TJSpace.xs) {
                HStack(spacing: 5) {
                    Text(fill.sideLabel)
                        .font(TJType.captionMedium())
                        .foregroundColor(fill.side == "sell" ? theme.down : theme.up)
                    Text(fill.name.isEmpty ? fill.symbol : fill.name)
                        .font(TJType.subheadMedium())
                        .foregroundColor(theme.ink)
                        .lineLimit(1)
                    if fill.isDayTrade {
                        TJT0Tag()
                    }
                }
                Text("\(TJFormat.day(fill.tradedAt)) · \(TJFormat.qty(fill.qty)) @ \(TJFormat.price(fill.price))"
                     + (fill.fee > 0 ? " · 费 \(TJFormat.money(fill.fee))" : ""))
                    .font(TJType.number(11, weight: .regular))
                    .foregroundColor(theme.ink3)
                if !fill.note.isEmpty {
                    Text(fill.note)
                        .font(TJType.serifSmall())
                        .foregroundColor(theme.ink2)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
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
                        .frame(width: 32, height: 28)
                        .contentShape(Rectangle())
                }
            }
        }
        .padding(.horizontal, TJSpace.lg)
        .padding(.vertical, TJSpace.md)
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
