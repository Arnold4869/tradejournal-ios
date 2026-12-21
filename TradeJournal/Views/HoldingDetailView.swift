import SwiftUI

/// 持仓详情页（1.22.0 新增）。
///
/// 持仓页的行此前点了没反应——整个持仓页最核心的卡没有入口。
/// 这里补上：头部 + K 线（**成本线 + 每笔成交点**，这是「可点」的核心价值：
/// 持仓没有计划里的止损/目标价，成本线就是这张图上最重要的参考）+
/// 持仓摘要 + 这只的历史成交 + 「记一笔」快捷入口。
///
/// 数据现场取：账户（拿最新口径，记完一笔后摘要跟着变）+ 该标的的成交。
/// 成交走 `?symbol=&market=` 过滤接口，但**旧服务端会忽略过滤参数**、
/// 返回全部成交，所以拿到之后客户端必须**再按 symbol+market 过滤一遍**
/// ——这个过滤幂等，服务端上线前后都正确（任务书 §4）。
///
/// 当日涨跌字段（`chg`/`chg_pct`）也是 0.15.0 才有：缺失时「当日」行
/// 整行不渲染，绝不画 0。
struct HoldingDetailView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    /// 导航传入的那只持仓。账户取回来后若能对上 id，用最新的那份
    /// （记一笔之后数量/成本/市值要跟着变）。
    var holding: Holding

    @State private var account: Account?
    @State private var fills: [AccountFill] = []
    @State private var state: LoadState = .loading
    /// 一次只开一个 sheet（AccountView / PlanDetailView 同一个坑）。
    @State private var showAddFill = false

    /// 展示用的那只：优先用服务端返回的最新持仓，找不到退回导航传入的。
    private var current: Holding {
        if let account = account,
           let fresh = account.holdings.first(where: { $0.id == holding.id }) {
            return fresh
        }
        return holding
    }

    /// 客户端兜底过滤：旧服务端忽略 `?symbol=`，返回的是全部成交。
    /// 服务端上线过滤后这里依然正确（幂等）。
    private var holdingFills: [AccountFill] {
        return fills.filter { $0.symbol == holding.symbol && $0.market == holding.market }
    }

    var body: some View {
        PageScroll {
            switch state {
            case .loading:
                LoadingCards(count: 3, height: 200)
            case .failed(let message):
                ErrorBanner(message: message, retry: {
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
            // 记完一笔服务端已重算账户；回来重拉，摘要和成交列表才不会停在旧数。
            reload()
        }) {
            AccountFillEditView(account: account, editing: nil, prefill: holding, onSave: { body in
                await addFill(body)
            })
            .environmentObject(session)
        }
    }

    // MARK: 已加载

    @ViewBuilder
    private func loadedBody(_ h: Holding) -> some View {
        // 1. 头部：名称 + 代码 + T+0（详情页用完整 Pill）+ 右侧现价。
        TJSectionGroup {
            headerCard(h)
        }

        // 2. K 线：成本线（中性色虚线）+ 每笔成交点。PlanDetailView 同款排法。
        TJSectionGroup {
            KLineCard(symbol: h.symbol, name: h.name, market: h.market,
                      overlays: KOverlays.forHolding(h, fills: holdingFills))
        }

        // 3. 持仓摘要。
        TJSection(SectionHeader(1, "持仓摘要")) {
            summaryCard(h)
        }

        // 4. 这只的历史成交。最多 20 条，超出写明「还有 N 笔」，不静默截断。
        if !holdingFills.isEmpty {
            TJSection(SectionHeader(2, "这只的历史成交",
                                    subtitle: "\(holdingFills.count) 笔")) {
                fillsCard(holdingFills)
            }
        }

        // 5. 快捷操作。「改本金」在持仓页概览卡右下角，不在此页重复。
        TJSectionGroup {
            Button(action: {
                Haptics.tap()
                showAddFill = true
            }) {
                Text("＋ 记一笔")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    // MARK: 卡片

    private func headerCard(_ h: Holding) -> some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(h.displayName)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(2)
                    Text(h.symbol)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                    // 详情页用完整版 Pill，不用列表行的紧凑 T0Tag。
                    if h.isDayTrade {
                        Pill("T+0", tint: theme.accent)
                    }
                    Spacer(minLength: 4)
                    NumText(TJFormat.price(h.last), size: 17, weight: .bold)
                }

                // 无行情说明：现价是「—」时必须给原因，不能让人以为坏了。
                if h.last == nil && !h.quoteNote.isEmpty {
                    Text(h.quoteNote)
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink3)
                }
            }
        }
    }

    /// 数量 · 成本 · 市值 / 浮动盈亏（带%）/ 占比 / 已实现 + 当日。
    /// 所有数字来自服务端，App 只排版；无行情画「—」不画 0。
    private func summaryCard(_ h: Holding) -> some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    MetricCell("数量",
                               "\(TJFormat.qty(h.qty)) \(TJFormat.qtyUnit(market: h.market, symbol: h.symbol))",
                               color: theme.ink)
                    MetricCell("成本", TJFormat.price(h.avgCost), color: theme.ink)
                    MetricCell("市值", TJFormat.money(h.marketValue), color: theme.ink)
                }

                HStack(spacing: 10) {
                    MetricCell("浮动盈亏", pnlText(h), color: theme.pnlColor(h.pnl))
                    MetricCell("占比", TJFormat.pct(h.weight), color: theme.ink2)
                    MetricCell("已实现", TJFormat.signedMoney(h.realized),
                               color: theme.pnlColor(h.realized))
                }

                // 当日：服务端 0.15.0 才下发，缺失时**整行不渲染**。
                if let dayText = dayText(h) {
                    KeyValueRow("当日", dayText.text, mono: true, color: theme.pnlColor(dayText.value))
                }
            }
        }
    }

    private func fillsCard(_ rows: [AccountFill]) -> some View {
        FloatingCard(padding: 0) {
            VStack(spacing: 0) {
                ForEach(Array(rows.prefix(20).enumerated()), id: \.element.id) { pair in
                    fillRow(pair.element)
                    if pair.offset != min(rows.count, 20) - 1 {
                        Hairline()
                    }
                }
                if rows.count > 20 {
                    Hairline()
                    Text("还有 \(rows.count - 20) 笔")
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink3)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
            }
        }
    }

    /// 只读的历史成交行（买入绿、卖出红）。改/删在持仓页的流水区，
    /// 这里只负责「这只标的买卖过什么」，不放菜单。
    private func fillRow(_ fill: AccountFill) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(fill.sideLabel)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(fill.side == "sell" ? theme.down : theme.up)
                .frame(width: 34, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    NumText(TJFormat.price(fill.price), size: 13, weight: .medium)
                    Text("×")
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink3)
                    NumText(TJFormat.qty(fill.qty), size: 12, color: theme.ink2)
                    if fill.isDayTrade {
                        T0Tag()
                    }
                }
                Text(TJFormat.dateTime(fill.tradedAt)
                     + (fill.fee > 0 ? " · 费 \(TJFormat.money(fill.fee))" : ""))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(theme.ink3)
                if !fill.note.isEmpty {
                    Text(fill.note)
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink2)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: 文案

    /// 浮动盈亏带百分比：`+123.45 (+2.02%)`。百分比缺失只画金额。
    private func pnlText(_ h: Holding) -> String {
        let amount = TJFormat.signedMoney(h.pnl)
        if let pct = h.pnlPct, pct.isFinite {
            return amount + " (" + TJFormat.signedPct(pct) + ")"
        }
        return amount
    }

    /// 当日涨跌：有额有百分比画 `+1.23 · +2.02%`；只给得出一个就画那个；
    /// 都没有返回 nil——调用方整行不渲染，绝不画 0。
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

    // MARK: 数据

    private func reload() {
        state = .loading
        Task {
            await load()
        }
    }

    /// 先成交、再账户（串行，同 AccountView 的保守原则：只多一个 RTT，
    /// 不为它引入并发诊断风险）。成交失败才整页报错；账户取不到只影响
    /// 「摘要跟随最新口径」，用导航传入的那份顶上，不算失败。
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

    /// 详情页的「记一笔」。返回 nil = 成功（sheet 自己关），
    /// 字符串 = 失败原因（原地显示，同 AccountView 的协议）。
    private func addFill(_ body: AccountFillBody) async -> String? {
        do {
            _ = try await session.api.addAccountFill(body)
            return nil
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
