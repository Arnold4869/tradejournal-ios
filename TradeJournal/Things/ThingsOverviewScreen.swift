import SwiftUI

// MARK: - 概览（服务端已有、3.3.0 界面没有的那些功能）
//
// 任务书 §5.6：「服务端已有的功能，全部在 App 上体现出来，风格统一。」
//
// 3.3.0 的 Things 界面只用了 57 个接口方法里的 35 个。这一页把剩下的接进来，
// 每一项都对应一个真实接口，不是占位：
//   /api/v1/dashboard      本月战绩、活跃计划、待办关注
//   /api/v1/account        账户总览（本金 / 现金 / 市值 / 盈亏）
//   /api/v1/account/equity 净值曲线（服务端算好的每日点）
//   /api/v1/stats          按策略 / 按是否按计划 / 按月 / 按标的
//   /api/v1/reviews/pending 平仓但还没复盘的
//   /api/v1/reviews        复盘流（带计划上下文的联合视图）
//   /api/v1/account/trades 成交流水（可删）
//   /api/v1/keys           长期 API 密钥列表
//   /api/v1/symbols/{code}/meta       T+0 属性
//   /api/v1/symbols/{code}/timeline   这只票的时间线
//   /api/v1/dossiers/summary          档案柜总览与持有天数分布
//
// 全部按「一块一块加载、失败就只把这一块标成不可用」处理：任何一个接口
// 404 或超时都不该让整页变成错误页。

struct ThingsOverview: View {
    @ObservedObject var store: ThingsStore

    @State private var dashboard: Dashboard?
    @State private var account: Account?
    @State private var equity: EquityResponse?
    @State private var stats: Stats?
    @State private var pending: PendingReviewsResponse?
    @State private var reviews: [ReviewRow] = []
    @State private var fills: [AccountFill] = []
    @State private var keys: [APIKeyInfo] = []
    @State private var dossierSummary: DossierSummaryResponse?
    @State private var serverVersion = ""
    @State private var loading = true
    @State private var errorText: String?
    /// 撤销密钥的二次确认。`/keys` 能列出密钥就必须能撤销——
    /// 老板丢了设备时这是唯一的止损手段，只能看不能撤等于没做。
    @State private var revokeSpec: ThingsConfirmSpec?

    private var api: APIClient { return store.api }

    var body: some View {
        ZStack {
            ThingsTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if loading {
                        ProgressView()
                            .padding(.top, 40)
                    } else {
                        content
                    }
                    if let errorText = errorText {
                        Text(errorText)
                            .font(ThingsTheme.tinyFont())
                            .foregroundColor(ThingsTheme.up)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, ThingsMetric.hPad)
                            .padding(.top, 12)
                    }
                }
                .padding(.bottom, 40)
            }
        }
        .navigationTitle("概览")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .tint(ThingsTheme.accent)
        .task {
            await load()
        }
        .refreshable {
            await load()
        }
        .sheet(item: $revokeSpec) { spec in
            ThingsConfirmSheet(title: spec.title,
                               message: spec.message,
                               confirmTitle: spec.confirmTitle,
                               destructive: spec.destructive,
                               onConfirm: spec.action)
        }
    }

    @ViewBuilder
    private var content: some View {
        if let dashboard = dashboard {
            monthBlock(dashboard)
        }
        if let account = account {
            accountBlock(account)
        }
        if let equity = equity, !equity.points.isEmpty {
            equityBlock(equity)
        }
        if let pending = pending, pending.count > 0 {
            pendingBlock(pending)
        }
        if let stats = stats {
            statsBlock(stats)
        }
        if let summary = dossierSummary {
            dossierBlock(summary)
        }
        if !reviews.isEmpty {
            reviewFeedBlock
        }
        if !fills.isEmpty {
            fillsBlock
        }
        if !keys.isEmpty {
            keysBlock
        }
        if !serverVersion.isEmpty {
            ThingsSectionTitle(title: "服务端")
            ThingsInfoRow(label: "版本", value: serverVersion)
        }
    }

    // MARK: 本月

    private func monthBlock(_ dashboard: Dashboard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ThingsSectionTitle(title: "本月")
            ThingsInfoRow(label: "已复盘", value: "\(dashboard.monthCount) 笔")
            ThingsInfoRow(label: "胜率", value: TJFormat.pct(dashboard.monthWinRate))
            ThingsInfoRow(label: "平均 R", value: TJFormat.r(dashboard.monthAvgR),
                          valueColor: ThingsTheme.pnlColor(dashboard.monthAvgR))
            ThingsInfoRow(label: "本月盈亏", value: TJFormat.signedMoney(dashboard.monthPnL),
                          valueColor: ThingsTheme.pnlColor(dashboard.monthPnL))
            ThingsInfoRow(label: "待复盘", value: "\(dashboard.pendingCount) 笔")
            ThingsInfoRow(label: "持仓中", value: "\(dashboard.positionCount) 个")
            if !dashboard.topTags.isEmpty {
                HStack(spacing: 8) {
                    Text("高频偏差")
                        .font(ThingsTheme.smallFont())
                        .foregroundColor(ThingsTheme.secondary)
                        .frame(width: 76, alignment: .leading)
                    Text(dashboard.topTags.prefix(3).map { "\($0.tag) \($0.count)" }.joined(separator: " · "))
                        .font(ThingsTheme.smallFont())
                        .foregroundColor(ThingsTheme.text)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, ThingsMetric.hPad)
                .padding(.vertical, 5)
            }
        }
    }

    // MARK: 账户

    private func accountBlock(_ account: Account) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ThingsSectionTitle(title: "账户")
            ThingsInfoRow(label: "本金", value: TJFormat.money(account.initialCapital))
            ThingsInfoRow(label: "总资产", value: TJFormat.money(account.totalAssets))
            ThingsInfoRow(label: "现金", value: TJFormat.money(account.cash))
            ThingsInfoRow(label: "市值", value: TJFormat.money(account.marketValue))
            ThingsInfoRow(label: "总盈亏", value: TJFormat.signedMoney(account.totalPnL),
                          valueColor: ThingsTheme.pnlColor(account.totalPnL))
            if let pct = account.pnlPct {
                ThingsInfoRow(label: "收益率", value: TJFormat.signedPct(pct),
                              valueColor: ThingsTheme.pnlColor(pct))
            }
            if let day = account.dayPnL {
                ThingsInfoRow(label: "今日盈亏", value: TJFormat.signedMoney(day),
                              valueColor: ThingsTheme.pnlColor(day))
            }
            if !account.quoteNote.isEmpty {
                ThingsInfoRow(label: "行情", value: account.quoteNote)
            }
            if !account.holdings.isEmpty {
                ForEach(account.holdings) { holding in
                    HStack(spacing: ThingsMetric.gap) {
                        Circle()
                            .fill(ThingsTheme.accent)
                            .frame(width: 8, height: 8)
                            .frame(width: ThingsMetric.icon, height: ThingsMetric.icon)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(holding.displayName)
                                .font(ThingsTheme.itemFont())
                                .foregroundColor(ThingsTheme.text)
                                .lineLimit(1)
                            Text("\(TJFormat.qty(holding.qty))\(TJFormat.qtyUnit(market: holding.market, symbol: holding.symbol)) · 成本 \(TJFormat.price(holding.avgCost))")
                                .font(ThingsTheme.tinyFont())
                                .foregroundColor(ThingsTheme.secondary)
                        }
                        Spacer(minLength: 8)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(TJFormat.signedMoney(holding.pnl))
                                .font(ThingsTheme.numberFont(13))
                                .foregroundColor(ThingsTheme.pnlColor(holding.pnl))
                            if let pct = holding.pnlPct {
                                Text(TJFormat.signedPct(pct))
                                    .font(ThingsTheme.tinyFont())
                                    .foregroundColor(ThingsTheme.pnlColor(pct))
                            }
                        }
                    }
                    .frame(minHeight: ThingsMetric.rowHeight)
                    .padding(.horizontal, ThingsMetric.hPad)
                }
            }
        }
    }

    // MARK: 净值曲线
    //
    // 服务端返回的是每日一个点（`total` 可能为 null = 当天没行情），
    // 所以这里只画折线，不自己算任何收益率。

    private func equityBlock(_ equity: EquityResponse) -> some View {
        let points = equity.points
        let totals: [Double] = points.compactMap { $0.total }
        var low = totals.min() ?? 0
        var high = totals.max() ?? 0
        if high - low < 0.0001 { high = low + 1 }
        let range = high - low

        return VStack(alignment: .leading, spacing: 0) {
            ThingsSectionTitle(title: "净值（近 \(equity.days) 天）")
            GeometryReader { geo in
                let width = geo.size.width
                let height = geo.size.height
                let step: CGFloat = points.count > 1
                    ? width / CGFloat(points.count - 1) : 0
                Path { path in
                    var started = false
                    for (index, point) in points.enumerated() {
                        guard let total = point.total else { continue }
                        let x = CGFloat(index) * step
                        let y = height - CGFloat((total - low) / range) * (height - 8) - 4
                        if !started {
                            path.move(to: CGPoint(x: x, y: y))
                            started = true
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(ThingsTheme.accent, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
            }
            .frame(height: 120)
            .padding(.horizontal, ThingsMetric.hPad)

            HStack(spacing: 16) {
                Text("低 \(TJFormat.money(low))")
                Text("高 \(TJFormat.money(high))")
                if let last = totals.last {
                    Text("最新 \(TJFormat.money(last))")
                }
                Spacer(minLength: 0)
            }
            .font(ThingsTheme.tinyFont())
            .foregroundColor(ThingsTheme.secondary)
            .padding(.horizontal, ThingsMetric.hPad)
            .padding(.top, 6)

            if !equity.note.isEmpty {
                Text(equity.note)
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 4)
            }
        }
    }

    // MARK: 待复盘

    private func pendingBlock(_ pending: PendingReviewsResponse) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ThingsSectionTitle(title: "待复盘（\(pending.count)）")
            ForEach(pending.pending.prefix(8)) { item in
                NavigationLink(value: ThingsRoute.planDetail(item.planID)) {
                    HStack(spacing: ThingsMetric.gap) {
                        Circle()
                            .fill(ThingsTheme.up)
                            .frame(width: 8, height: 8)
                            .frame(width: ThingsMetric.icon, height: ThingsMetric.icon)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name.isEmpty ? item.symbol : item.name)
                                .font(ThingsTheme.itemFont())
                                .foregroundColor(ThingsTheme.text)
                                .lineLimit(1)
                            Text("\(item.symbol) · \(item.holdingDays) 天 · \(item.tradesCount) 笔成交")
                                .font(ThingsTheme.tinyFont())
                                .foregroundColor(ThingsTheme.secondary)
                        }
                        Spacer(minLength: 8)
                        Text(TJFormat.r(item.systemR))
                            .font(ThingsTheme.numberFont(13))
                            .foregroundColor(ThingsTheme.pnlColor(item.systemR))
                    }
                    .frame(minHeight: ThingsMetric.rowHeight)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hapticTap()
            }
        }
    }

    // MARK: 统计

    private func statsBlock(_ stats: Stats) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ThingsSectionTitle(title: "统计")
            ThingsInfoRow(label: "计划总数", value: "\(stats.totalPlans)")
            ThingsInfoRow(label: "成交总数", value: "\(stats.totalTrades)")
            ThingsInfoRow(label: "已复盘", value: "\(stats.totalReview)")
            ThingsInfoRow(label: "未平仓", value: "\(stats.totalOpen)")
            ThingsInfoRow(label: "总胜率", value: TJFormat.pct(stats.overallWin))
            ThingsInfoRow(label: "平均 R", value: TJFormat.r(stats.overallAvgR),
                          valueColor: ThingsTheme.pnlColor(stats.overallAvgR))

            if !stats.strategies.isEmpty {
                Text("按策略")
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 12)
                ForEach(stats.strategies) { item in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.strategyName.isEmpty ? "未指定" : item.strategyName)
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.text)
                                .lineLimit(1)
                            Text("\(item.reviewed) 笔复盘 · 胜率 \(TJFormat.pct(item.winRate))")
                                .font(ThingsTheme.tinyFont())
                                .foregroundColor(ThingsTheme.secondary)
                        }
                        Spacer(minLength: 8)
                        Text(TJFormat.signedMoney(item.sumPnL))
                            .font(ThingsTheme.numberFont(13))
                            .foregroundColor(ThingsTheme.pnlColor(item.sumPnL))
                    }
                    .frame(minHeight: ThingsMetric.rowHeight)
                    .padding(.horizontal, ThingsMetric.hPad)
                }
            }

            if !stats.follow.isEmpty {
                Text("按是否按计划")
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 12)
                ForEach(stats.follow) { item in
                    ThingsInfoRow(label: item.label,
                                  value: "\(item.reviewed) 笔 · 胜率 \(TJFormat.pct(item.winRate)) · \(TJFormat.r(item.avgR))")
                }
            }

            if !stats.months.isEmpty {
                Text("按月")
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 12)
                ForEach(stats.months.prefix(6)) { item in
                    ThingsInfoRow(label: item.month,
                                  value: "\(item.reviewed) 笔 · \(TJFormat.pct(item.winRate)) · \(TJFormat.signedMoney(item.sumPnL))")
                }
            }

            if !stats.symbols.isEmpty {
                Text("按标的")
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 12)
                ForEach(stats.symbols.prefix(8)) { item in
                    NavigationLink(value: ThingsRoute.dossierDetail(item.symbol)) {
                        HStack(spacing: 8) {
                            Text(item.name.isEmpty ? item.symbol : item.name)
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.text)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text("\(item.reviewed) 笔 · \(TJFormat.pct(item.winRate))")
                                .font(ThingsTheme.numberFont(12))
                                .foregroundColor(ThingsTheme.secondary)
                        }
                        .frame(minHeight: ThingsMetric.rowHeight)
                        .padding(.horizontal, ThingsMetric.hPad)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hapticTap()
                }
            }
        }
    }

    // MARK: 档案柜总览

    private func dossierBlock(_ summary: DossierSummaryResponse) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ThingsSectionTitle(title: "档案柜")
            ThingsInfoRow(label: "档案数", value: "\(summary.total)")
            ThingsInfoRow(label: "总轮次", value: "\(summary.totalRounds)")
            ThingsInfoRow(label: "已平仓", value: "\(summary.closedRounds)")
            ThingsInfoRow(label: "胜率", value: summary.winRate.map { TJFormat.pct($0) } ?? ThingsTheme.dash)
            ThingsInfoRow(label: "平均 R", value: TJFormat.r(summary.avgR),
                          valueColor: ThingsTheme.pnlColor(summary.avgR))
            ThingsInfoRow(label: "持有天数中位", value: summary.medianDays.map { "\($0) 天" } ?? ThingsTheme.dash)
            ThingsInfoRow(label: "最长持有", value: summary.longestDays.map { "\($0) 天" } ?? ThingsTheme.dash)

            let dist = summary.distribution
            Text("持有天数分布")
                .font(ThingsTheme.tinyFont())
                .foregroundColor(ThingsTheme.secondary)
                .padding(.horizontal, ThingsMetric.hPad)
                .padding(.top, 12)
            ThingsInfoRow(label: "1–3 天", value: "\(dist.d1To3) 轮")
            ThingsInfoRow(label: "4–7 天", value: "\(dist.d4To7) 轮")
            ThingsInfoRow(label: "8–14 天", value: "\(dist.d8To14) 轮")
            ThingsInfoRow(label: "14 天以上", value: "\(dist.over14) 轮")
        }
    }

    // MARK: 复盘流

    private var reviewFeedBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            ThingsSectionTitle(title: "复盘流")
            ForEach(reviews.prefix(10)) { row in
                NavigationLink(value: ThingsRoute.planDetail(row.planID)) {
                    HStack(alignment: .top, spacing: ThingsMetric.gap) {
                        Circle()
                            .fill(ThingsTheme.accent)
                            .frame(width: 8, height: 8)
                            .frame(width: ThingsMetric.icon, height: ThingsMetric.icon)
                            .padding(.top, 6)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(row.name.isEmpty ? row.symbol : row.name)
                                    .font(ThingsTheme.itemFont())
                                    .foregroundColor(ThingsTheme.text)
                                    .lineLimit(1)
                                Text(row.resultLabel)
                                    .font(ThingsTheme.tinyFont())
                                    .foregroundColor(ThingsTheme.secondary)
                            }
                            if !row.lesson.isEmpty {
                                Text(row.lesson)
                                    .font(ThingsTheme.tinyFont())
                                    .foregroundColor(ThingsTheme.secondary)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Text("\(ThingsRoundFormat.shortDate(row.reviewedAt)) · \(row.followedLabel)")
                                .font(ThingsTheme.tinyFont())
                                .foregroundColor(ThingsTheme.secondary)
                        }
                        Spacer(minLength: 8)
                        Text(TJFormat.signedMoney(row.pnl))
                            .font(ThingsTheme.numberFont(13))
                            .foregroundColor(ThingsTheme.pnlColor(row.pnl))
                    }
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hapticTap()
            }
        }
    }

    // MARK: 成交流水

    private var fillsBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            ThingsSectionTitle(title: "成交流水")
            ForEach(fills.prefix(12)) { fill in
                HStack(spacing: ThingsMetric.gap) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fill.name.isEmpty ? fill.symbol : fill.name)
                            .font(ThingsTheme.smallFont())
                            .foregroundColor(ThingsTheme.text)
                            .lineLimit(1)
                        Text("\(fill.sideLabel) \(TJFormat.qty(fill.qty))\(TJFormat.qtyUnit(market: fill.market, symbol: fill.symbol)) @ \(TJFormat.price(fill.price))")
                            .font(ThingsTheme.tinyFont())
                            .foregroundColor(ThingsTheme.secondary)
                    }
                    Spacer(minLength: 8)
                    Button {
                        Haptics.commit()
                        deleteFill(fill)
                    } label: {
                        Image(systemName: "trash")
                            .font(ThingsTheme.iconFont(15))
                            .foregroundColor(ThingsTheme.secondary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("删除这笔成交")
                }
                .frame(minHeight: ThingsMetric.rowHeight)
                .padding(.horizontal, ThingsMetric.hPad)
            }
        }
    }

    // MARK: 密钥

    private var keysBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            ThingsSectionTitle(title: "长期密钥")
            ForEach(keys) { key in
                HStack(spacing: ThingsMetric.gap) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(key.label.isEmpty ? "未命名" : key.label)
                            .font(ThingsTheme.smallFont())
                            .foregroundColor(ThingsTheme.text)
                        Text("\(key.prefix)… · 建于 \(ThingsRoundFormat.shortDate(key.createdAt))")
                            .font(ThingsTheme.tinyFont())
                            .foregroundColor(ThingsTheme.secondary)
                    }
                    Spacer(minLength: 8)
                    if let used = key.lastUsedAt, !used.isEmpty {
                        Text("最近 \(ThingsRoundFormat.shortDate(used))")
                            .font(ThingsTheme.tinyFont())
                            .foregroundColor(ThingsTheme.secondary)
                    }
                }
                .frame(minHeight: ThingsMetric.rowHeight)
                .padding(.horizontal, ThingsMetric.hPad)
                .contentShape(Rectangle())
                .contextMenu {
                    Button {
                        Haptics.commit()
                        askRevokeKey(key)
                    } label: {
                        Label("撤销这个密钥", systemImage: "xmark.circle")
                    }
                }
            }
        }
    }

    /// 撤销密钥：先确认，再删，删完重拉列表。
    ///
    /// 走 `DELETE /api/v1/keys/{id}`。撤销的是**长期凭据**，
    /// 撤掉之后那台设备下次请求就是 401，必须重新登录。
    private func askRevokeKey(_ key: APIKeyInfo) {
        let label = key.label.isEmpty ? "未命名" : key.label
        revokeSpec = ThingsConfirmSpec(
            title: "撤销密钥？",
            message: "「\(label)」（\(key.prefix)…）会立即失效。用它的设备下次请求就要重新登录，撤掉之后找不回来。",
            confirmTitle: "撤销",
            destructive: true,
            action: {
                Task {
                    do {
                        try await api.revokeAPIKey(id: key.id)
                        let refreshed = try? await api.apiKeys()
                        await MainActor.run {
                            if let refreshed = refreshed { keys = refreshed }
                            Haptics.success()
                        }
                    } catch {
                        await MainActor.run {
                            errorText = thingsErrorText(error)
                            Haptics.error()
                        }
                    }
                }
            })
    }

    // MARK: 数据

    private func load() async {
        await MainActor.run {
            loading = true
            errorText = nil
        }
        var errors: [String] = []

        var nextDashboard: Dashboard?
        do {
            nextDashboard = try await api.dashboard()
        } catch {
            errors.append(thingsErrorText(error))
        }

        var nextAccount: Account?
        do {
            nextAccount = try await api.account()
        } catch {
            errors.append(thingsErrorText(error))
        }

        var nextEquity: EquityResponse?
        do {
            nextEquity = try await api.equity(days: 90)
        } catch {
            // 净值是 2.0.0 的端点，老服务端没有就是 404：静默隐藏这一块。
            if !((error as? APIError)?.isUnavailable ?? false) {
                errors.append(thingsErrorText(error))
            }
        }

        var nextStats: Stats?
        do {
            nextStats = try await api.stats()
        } catch {
            errors.append(thingsErrorText(error))
        }

        var nextPending: PendingReviewsResponse?
        do {
            nextPending = try await api.pendingReviews()
        } catch {
            if !((error as? APIError)?.isUnavailable ?? false) {
                errors.append(thingsErrorText(error))
            }
        }

        var nextReviews: [ReviewRow] = []
        do {
            nextReviews = try await api.reviews(limit: 30)
        } catch {
            errors.append(thingsErrorText(error))
        }

        var nextFills: [AccountFill] = []
        do {
            nextFills = try await api.accountFills()
        } catch {
            if !((error as? APIError)?.isUnavailable ?? false) {
                errors.append(thingsErrorText(error))
            }
        }

        var nextKeys: [APIKeyInfo] = []
        do {
            nextKeys = try await api.apiKeys()
        } catch {
            if !((error as? APIError)?.isUnavailable ?? false) {
                errors.append(thingsErrorText(error))
            }
        }

        var nextSummary: DossierSummaryResponse?
        do {
            nextSummary = try await api.dossierSummary()
        } catch {
            errors.append(thingsErrorText(error))
        }

        var version = ""
        do {
            version = try await api.serverVersion()
        } catch {
            version = ""
        }

        let finalError = errors.isEmpty ? nil : errors[0]
        // 先转成 `let` 再进 `MainActor.run`：`var` 在并发闭包里被引用是
        // Swift 6 的硬错误（Swift 5.9 是警告），而且这几个值进闭包时已经
        // 不会再变——用 `let` 表达这个事实，顺手把并发捕获问题一起消掉。
        let finalDashboard = nextDashboard
        let finalAccount = nextAccount
        let finalEquity = nextEquity
        let finalStats = nextStats
        let finalPending = nextPending
        let finalReviews = nextReviews
        let finalFills = nextFills
        let finalKeys = nextKeys
        let finalSummary = nextSummary
        let finalVersion = version
        await MainActor.run {
            dashboard = finalDashboard
            account = finalAccount
            equity = finalEquity
            stats = finalStats
            pending = finalPending
            reviews = finalReviews
            fills = finalFills
            keys = finalKeys
            dossierSummary = finalSummary
            serverVersion = finalVersion
            loading = false
            errorText = finalError
        }
    }

    private func deleteFill(_ fill: AccountFill) {
        Task {
            do {
                let updated = try await api.deleteAccountFill(id: fill.id)
                let refreshed = try await api.accountFills()
                await MainActor.run {
                    account = updated
                    fills = refreshed
                    Haptics.success()
                }
            } catch {
                let message = thingsErrorText(error)
                await MainActor.run {
                    errorText = message
                    Haptics.error()
                }
            }
        }
    }
}
