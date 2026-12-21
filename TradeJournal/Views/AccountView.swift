import SwiftUI

/// 持仓（1.19.0 新模块）。
///
/// 老板原话：「再单独做一个实仓的功能。比如说我将来计划某个标的买了多少股，
/// 然后我总持仓总金额多少钱，然后每个股他买了多少手多少股……就能计算出来
/// 我整个账户的标的还有余额……就按照一般那种股票软件的那种样子。」
///
/// 2026-12-21 老板纠正：名字叫「持仓」，此前那个叫法作废。上面引用的原话逐字保留，
/// 但展示文案（Tab、标题、提示）一律用「持仓」；代码标识符（`Account*`）沿用不变。
///
/// 结构照股票软件的持仓页：概览 → 持仓表 → 记一笔 → 流水。
///
/// **App 一个数都不算**：总资产、市值、盈亏、权重全部来自
/// `GET /api/v1/account`。两端各算一遍一定漂移，而且这里的口径（含不含
/// 手续费、无行情算不算市值）只有服务端说了算。App 只负责格式化与排版。
struct AccountView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    @State private var account: Account?
    @State private var fills: [AccountFill] = []
    @State private var state: LoadState = .loading
    /// 一次只开一个 sheet：多个 `.sheet` 叠在同一个视图上时 SwiftUI 只认
    /// 最后一个（和 WatchDetailView 同一个坑），所以全部走这一个槽。
    @State private var sheet: AccountSheet?
    /// 删流水前的确认。和 sheet 分开：`alert` 与 `sheet` 是两套呈现机制，
    /// 可以同时挂（WatchDetailView 也是这么分的）。
    @State private var pendingDelete: AccountFill?
    @State private var busy = false

    var body: some View {
        NavigationView {
            PageScroll {
                switch state {
                case .loading:
                    // 1.21.0（P2-2）：骨架数量与真实首屏（概览卡 + 持仓卡 +
                    // 「记一笔」按钮 ≈ 3 张卡的高度）对齐，加载完少跳一下。
                    // height 传概览卡的 200pt 记录意图；注意 LoadingCards
                    // 目前的实现只用了 count（height 存了没画），要真正
                    // 改变骨架高度得动它的实现——按约定不动。
                    LoadingCards(count: 3, height: 200)
                case .failed(let message):
                    ErrorBanner(message: message, retry: {
                        reload()
                    })
                case .loaded:
                    if let account = account {
                        loadedBody(account)
                    }
                }
            }
            .navigationBarTitle("持仓", displayMode: .large)
            .refreshable {
                await load()
            }
            .onAppear {
                if account == nil {
                    reload()
                }
            }
            .sheet(item: $sheet, onDismiss: {
                // 记完/改完一笔，服务端已经把账户重算好了；这里再拉一次
                // 是为了拿到**流水**（写接口只返回 Account，不返回 fills）。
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

    // MARK: 已加载

    @ViewBuilder
    private func loadedBody(_ account: Account) -> some View {
        // 1. 账户概览。
        TJSectionGroup {
            summaryCard(account)
        }

        // 2. 持仓表。
        TJSection(SectionHeader(1, "持仓", subtitle: holdingsSubtitle(account))) {
            holdingsCard(account)
        }

        // 3. 记一笔。
        TJSectionGroup {
            Button(action: {
                Haptics.tap()
                sheet = .addFill
            }) {
                Text("＋ 记一笔成交")
            }
            .buttonStyle(SecondaryButtonStyle())
        }

        // 4. 流水。
        if !fills.isEmpty {
            TJSection(SectionHeader(2, "流水", subtitle: "最近 \(min(fills.count, 20)) 笔")) {
                FloatingCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(fills.prefix(20).enumerated()), id: \.element.id) { pair in
                            fillRow(pair.element)
                            if pair.offset != min(fills.count, 20) - 1 {
                                Hairline()
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: 概览卡

    /// 总资产 + 两行三格 + 收益率 + 无行情提示。
    ///
    /// **本金为 0 时绝不显示「总资产 0.00」**：那看起来像账户空了，
    /// 而事实是还没填本金。整块换成一个可点的「还没填本金 · 点此填写」。
    private func summaryCard(_ account: Account) -> some View {
        FloatingCard {
            if account.initialCapital <= 0 {
                VStack(alignment: .leading, spacing: 6) {
                    Button(action: {
                        Haptics.tap()
                        sheet = .capital
                    }) {
                        HStack(spacing: 6) {
                            Text("还没填本金")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(theme.accent)
                            Text("· 点此填写")
                                .font(.system(size: 13))
                                .foregroundColor(theme.accent)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                    Text("填了才能算余额、收益率和每只标的的占比。")
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("总资产")
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)
                        NumText(TJFormat.money(account.totalAssets), size: 24, weight: .bold,
                                color: theme.ink)
                    }

                    // 1.22.0：当日盈亏。服务端 0.15.0 才下发，缺失（nil）时
                    // **整行不渲染**——不画「今日 +0.00」的假数字。
                    // 百分比暂不显示：契约只下发 day_pnl 金额，没有当日
                    // 百分比字段，App 按「一个数都不算」的铁律不自己拿
                    // 总资产当分母算口径，等服务端补字段后再接。
                    if let dayPnL = account.dayPnL, dayPnL.isFinite {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("今日")
                                .font(.system(size: 11))
                                .foregroundColor(theme.ink3)
                            Text(TJFormat.signedMoney(dayPnL))
                                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                                .foregroundColor(theme.pnlColor(dayPnL))
                            Spacer(minLength: 0)
                        }
                    }

                    // 第一行：账户的三个口径。颜色只给盈亏，余额/市值恒色。
                    HStack(spacing: 10) {
                        MetricCell("持仓市值", TJFormat.money(account.marketValue), color: theme.ink)
                        MetricCell("可用余额", TJFormat.money(account.cash), color: theme.ink)
                        MetricCell("总盈亏", TJFormat.signedMoney(account.totalPnL),
                                   color: theme.pnlColor(account.totalPnL))
                    }

                    // 第二行：本金 / 已实现 / 浮动。三格与上面同一套 MetricCell，
                    // 字号 13——它们是明细，不该和上面的口径抢注意力。
                    HStack(spacing: 10) {
                        MetricCell("本金", TJFormat.money(account.initialCapital), color: theme.ink2, size: 13)
                        MetricCell("已实现", TJFormat.signedMoney(account.realized),
                                   color: theme.pnlColor(account.realized), size: 13)
                        MetricCell("浮动盈亏", TJFormat.signedMoney(account.unrealized),
                                   color: theme.pnlColor(account.unrealized), size: 13)
                    }

                    // 收益率：服务端给了才算。nil = 本金为 0 之类的无分母情形，
                    // 这时整句不出现——不显示「0.00%」。
                    if let pct = account.pnlPct, pct.isFinite {
                        Text("总收益率 \(TJFormat.signedPct(pct))")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(theme.pnlColor(pct))
                    }

                    // 无行情提示：市值/盈亏里不含这几只，必须写出来。
                    if account.pricesMissing > 0 {
                        Text("\(account.pricesMissing) 只无行情，未计入市值")
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)
                    } else if !account.quoteNote.isEmpty {
                        Text(account.quoteNote)
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)
                    }

                    // 改本金的小入口。概览卡右下角，不抢「记一笔」的位置。
                    HStack {
                        Spacer(minLength: 0)
                        Button(action: {
                            Haptics.tap()
                            sheet = .capital
                        }) {
                            Text("改本金")
                                .font(.system(size: 12))
                                .foregroundColor(theme.accent)
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
            }
        }
    }

    // MARK: 持仓

    private func holdingsSubtitle(_ account: Account) -> String {
        if account.holdings.isEmpty { return "还没有持仓" }
        return "\(account.holdings.count) 只"
    }

    /// 1.22.0：持仓按**浮动盈亏降序**（赚得最多的在最上面）。
    ///
    /// 纯展示层排序：服务端 `/api/v1/account` 的持仓顺序是成交时间序，
    /// 网页端持仓表依赖那个顺序，App 在这边自己排，两边互不影响。
    /// 不改 `Holding` 模型、不动解码。
    ///
    /// 无行情（`pnl == nil`）的沉底：不能让一排「—」堆在顶部，
    /// 那等于让最没有信息量的行占据黄金位置。都无行情时返回 false
    /// 保持服务端原序（Swift 5 的 `sorted` 是稳定归并，相等元素不换位）。
    private func sortedHoldings(_ holdings: [Holding]) -> [Holding] {
        return holdings.sorted { lhs, rhs in
            switch (lhs.pnl, rhs.pnl) {
            case let (l?, r?):
                return l > r
            case (nil, _?):
                return false      // 无行情沉底
            case (_?, nil):
                return true
            default:
                return false      // 都无行情：保持服务端顺序（stable）
            }
        }
    }

    @ViewBuilder
    private func holdingsCard(_ account: Account) -> some View {
        // 1.22.0：先排好序再进 ForEach，不在 body 的 ForEach 里现算。
        let rows = sortedHoldings(account.holdings)
        FloatingCard {
            if account.holdings.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("还没记任何成交")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(theme.ink2)
                    Text("记一笔买入，这里就有了持仓。")
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink3)
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    // 列名只给一次：下面是两/三行式的行，不逐列对齐——
                    // 390pt 宽塞不下 6 列（任务书也要求不要塞）。
                    Text("名称 / 数量 · 成本 · 市值 / 盈亏")
                        .font(.system(size: 10))
                        .foregroundColor(theme.ink3)
                        .padding(.bottom, 6)
                    ForEach(Array(rows.enumerated()), id: \.element.id) { pair in
                        // 1.22.0：整行可点，进持仓详情页（成本线 + 成交点 + 摘要 +
                        // 这只的历史成交）。样式与 HomeView 的 PlanRow 一致：
                        // PlainButtonStyle 去掉默认蓝字，hapticTap 给触感反馈。
                        // destination 必须 .environmentObject(session)——
                        // HoldingDetailView 需要 session 取数，漏了运行时崩。
                        NavigationLink(destination: HoldingDetailView(holding: pair.element)
                                        .environmentObject(session)) {
                            holdingRow(pair.element)
                        }
                        .buttonStyle(PlainButtonStyle())
                        .hapticTap()
                        if pair.offset != rows.count - 1 {
                            Hairline()
                        }
                    }
                }
            }
        }
    }

    /// 一只持仓：三行式。
    ///
    /// 第一行：名称（名在前，与 1.19.0 第 4 项一致）+ 代码 + T+0 + 右侧现价
    /// 第二行：数量 · 成本 · 市值
    /// 第三行：盈亏（带百分比）
    ///
    /// 无行情时现价/市值/盈亏全部 `—`：契约规定它们是 JSON null，
    /// 不是 0；显示 0 会被读成「价格真的是 0」。
    private func holdingRow(_ holding: Holding) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(holding.displayName)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(theme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(2)
                Text(holding.symbol)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundColor(theme.ink2)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                // 1.21.0：改读 isDayTrade —— 服务端字段缺失时用本地兜底；
                // 持仓行同样换紧凑版 T0Tag（P1-3）。
                if holding.isDayTrade {
                    T0Tag()
                }
                Spacer(minLength: 4)
                NumText(TJFormat.price(holding.last), size: 13,
                        weight: .semibold, color: priceColor(holding.last))
                // 1.22.0：现价右侧的当日涨跌。11pt mono，别抢现价的视觉。
                dayChgText(holding)
            }

            // 1.21.0：单位按市场映射（fund 份 / futures 手 / 可转债 张 /
            // 其余 股），见 TJFormat.qtyUnit —— 原来的 fund?份:股 两分法
            // 会把可转债和期货显示成「股」。只改展示，不动数量口径。
            Text("\(TJFormat.qty(holding.qty)) \(TJFormat.qtyUnit(market: holding.market, symbol: holding.symbol))"
                 + " · 成本 \(TJFormat.price(holding.avgCost))"
                 + " · 市值 \(TJFormat.money(holding.marketValue))")
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(theme.ink3)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            HStack(spacing: 6) {
                Text(TJFormat.signedMoney(holding.pnl))
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundColor(theme.pnlColor(holding.pnl))
                if let pct = holding.pnlPct, pct.isFinite {
                    Text("(\(TJFormat.signedPct(pct)))")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(theme.pnlColor(holding.pnl))
                }
                Spacer(minLength: 0)
                if let weight = holding.weight, weight.isFinite {
                    Text("占 \(TJFormat.pct(weight))")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(theme.ink3)
                }
            }

            if holding.last == nil && !holding.quoteNote.isEmpty {
                Text(holding.quoteNote)
                    .font(.system(size: 10))
                    .foregroundColor(theme.ink3)
            }
        }
        .padding(.vertical, 8)
    }

    /// 现价的颜色只由「有没有行情」决定：没有就是灰的 `—`，
    /// 有就按盈亏方向（涨红跌绿）。不做「比成本高就红」这种二次判断——
    /// 服务端已经把 `pnl` 的符号算好了，这里不重算。
    private func priceColor(_ last: Double?) -> Color {
        guard let last = last, last.isFinite else { return theme.ink3 }
        return theme.ink
    }

    /// 1.22.0：持仓行的当日涨跌。
    ///
    /// 390pt 的行宽塞不下「绝对额 + 百分比」两个数（名称/代码/T+0/现价
    /// 已经占了大半），按任务书「空间不够时只显示百分比」执行：
    ///   - 有百分比 → 画带符号百分比（`+1.23%`），这是任务书给的格式；
    ///   - 只给了绝对额（极少见）→ 退而画带符号金额，信息不丢；
    ///   - 都没有（旧服务端 / 无行情）→ 画「—」，绝不画 0。
    /// 颜色同盈亏：涨 up、跌 down、零/缺失 ink3。
    @ViewBuilder
    private func dayChgText(_ holding: Holding) -> some View {
        if let pct = holding.chgPct, pct.isFinite {
            Text(TJFormat.signedPct(pct))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(theme.pnlColor(pct))
                .fixedSize(horizontal: true, vertical: false)
        } else if let chg = holding.chg, chg.isFinite {
            Text(TJFormat.signedMoney(chg))
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(theme.pnlColor(chg))
                .fixedSize(horizontal: true, vertical: false)
        } else {
            Text("—")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(theme.ink3)
        }
    }

    // MARK: 流水

    private func fillRow(_ fill: AccountFill) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(fill.sideLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(fill.side == "sell" ? theme.down : theme.up)
                    Text(fill.name.isEmpty ? fill.symbol : fill.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(theme.ink)
                        .lineLimit(1)
                    // 1.21.0：改读 isDayTrade —— 服务端字段缺失时用本地兜底；
                    // 流水行紧凑版 T0Tag（P1-3）。
                    if fill.isDayTrade {
                        T0Tag()
                    }
                }
                Text("\(TJFormat.day(fill.tradedAt)) · \(TJFormat.qty(fill.qty)) @ \(TJFormat.price(fill.price))"
                     + (fill.fee > 0 ? " · 费 \(TJFormat.money(fill.fee))" : ""))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(theme.ink3)
                if !fill.note.isEmpty {
                    Text(fill.note)
                        .font(.system(size: 11, design: .serif))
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
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: 数据

    private func reload() {
        state = .loading
        Task {
            await load()
        }
    }

    /// 先账户、再流水。**串行而不是 `async let`**：
    /// 两条语句的写法在老 Swift 版本 / 严格并发检查下最容易出
    /// 「capture of non-sendable」之类的诊断，而这里只多一个 RTT
    /// （同一台局域网服务器，两个请求的差别在 10ms 量级），
    /// 不值得为它引入并发诊断风险（第 12 项的保守原则）。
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

    /// 把「服务端还没有这个端点」翻译成人话。
    ///
    /// 服务端还在 0.12.x 时 `GET /api/v1/account` 是 404，
    /// `APIError.server(status: 404, message: "记录不存在")` 读起来像
    /// 「我的账户没了」。这里按状态码覆盖成一句可操作的提示。
    private func accountErrorMessage(_ error: Error) -> String {
        // 先 `as? APIError` 再 `if case`：`error` 是 `Error` 存在类型，
        // 不能直接和 `APIError.server` 模式匹配（那种写法 `-parse` 查不出、
        // 只有真编译才报）。这是第 12 项要的那种保守写法。
        if let apiError = error as? APIError,
           case .server(let status, _) = apiError,
           status == 404 || status == 503 || status == 501 {
            return "服务端还没有持仓功能，需要先升级服务端。"
        }
        return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    /// 本金 PATCH 失败的原因直接返回给 sheet 原地显示（见 AccountCapitalSheet 的协议）。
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

    /// 新增/修改一笔成交。返回 nil = 成功（sheet 自己关），
    /// 字符串 = 失败原因（原地显示，用户改完再试）。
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

/// 持仓页的 sheet 槽位。`Identifiable` 的 id 必须区分「新增」和
/// 「改某一条」：只用一个 Bool 的话，连着点两条不同流水会复用同一个
/// sheet 身份，表单不会重新灌值。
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
