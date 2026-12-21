import SwiftUI

/// 2.0.0 概览页：账户概览 → 净值曲线 → 待复盘 → 本月 → 在建仓 → 观察池。
/// 新端点（account / equity / pending）都按「取不到就整块不显示」处理，
/// 服务端还没上线时页面仍可用。
struct HomeView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var router: TabRouter
    @EnvironmentObject private var themeStore: ThemeStore
    @EnvironmentObject private var updates: UpdateChecker
    @Environment(\.theme) private var theme

    @State private var dashboard: Dashboard?
    @State private var account: Account?
    @State private var equity: EquityResponse?
    @State private var pending: PendingReviewsResponse?
    @State private var state: LoadState = .loading

    var body: some View {
        NavigationView {
            TJPage {
                switch state {
                case .loading:
                    TJLoading(count: 3, height: 110)
                case .failed(let message):
                    TJErrorState(message: message, retry: {
                        reload()
                    })
                case .loaded:
                    if let dashboard = dashboard {
                        loadedBody(dashboard)
                    }
                }
            }
            .navigationBarTitle("概览", displayMode: .large)
            .navigationBarItems(trailing: settingsLink)
            .refreshable {
                await load()
            }
            .onAppear {
                if dashboard == nil {
                    reload()
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    private var settingsLink: some View {
        return NavigationLink(destination: SettingsView(embedInStack: false)
            .environmentObject(session)
            .environmentObject(themeStore)
            .environmentObject(updates)) {
            Image(systemName: "gearshape")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(theme.ink2)
        }
        .accessibilityLabel("设置")
    }

    @ViewBuilder
    private func loadedBody(_ dashboard: Dashboard) -> some View {
        if let account = account {
            accountCard(account)
        }

        if let equity = equity {
            let valid = validEquityPoints(equity.points)
            if valid.count >= 2 {
                equityCard(equity, points: valid)
            }
        }

        pendingSection(dashboard)
        monthCard(dashboard)

        TJSec("在建仓", subtitle: "\(dashboard.positionCount) 笔在建仓") {
            if dashboard.activePlans.isEmpty {
                TJEmptyState(icon: "tray",
                             title: "还没有进行中的计划",
                             message: "立项后在这里跟进进场、加减仓和平仓。",
                             actionTitle: "去计划列表",
                             action: {
                                 Haptics.tap()
                                 router.selected = .plans
                             })
            } else {
                TJCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(dashboard.activePlans.enumerated()), id: \.element.id) { pair in
                            NavigationLink(destination: PlanDetailView(planID: pair.element.id)) {
                                TJPlanRow(plan: pair.element)
                            }
                            .buttonStyle(PlainButtonStyle())
                            .hapticTap()
                            if pair.offset != dashboard.activePlans.count - 1 {
                                TJDivider().padding(.leading, TJSpace.lg)
                            }
                        }
                    }
                }
            }
        }

        TJSec("观察池", subtitle: "\(dashboard.openWatch) 只在等触发条件") {
            if dashboard.watchTodos.isEmpty {
                TJEmptyState(icon: "eye",
                             title: "没有在关注的标的",
                             message: "把想等的机会记下来，到点再决定要不要立项。",
                             actionTitle: "去关注",
                             action: {
                                 Haptics.tap()
                                 router.selected = .watches
                             })
            } else {
                let rows = sortedWatches(dashboard.watchTodos)
                TJCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { pair in
                            NavigationLink(destination: WatchDetailView(watchID: pair.element.id)) {
                                TJWatchRow(watch: pair.element)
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
    }

    // MARK: - 账户概览

    private func accountCard(_ account: Account) -> some View {
        return TJCard {
            if account.initialCapital <= 0 {
                VStack(alignment: .leading, spacing: TJSpace.sm) {
                    Text("还没填账户本金")
                        .font(TJType.headline())
                        .foregroundColor(theme.ink)
                    Text("填了才能算余额、收益率和每只标的的占比。")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(action: {
                        Haptics.tap()
                        router.selected = .account
                    }) {
                        Text("去填写本金")
                    }
                    .buttonStyle(TJSecondaryButtonStyle())
                    .padding(.top, TJSpace.xs)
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
                            router.selected = .account
                        }) {
                            Text("查看持仓")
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
                        }
                    }
                    HStack(alignment: .top, spacing: TJSpace.sm) {
                        TJStat("持仓市值", TJFormat.money(account.marketValue), color: theme.ink, size: 14)
                        TJStat("可用余额", TJFormat.money(account.cash), color: theme.ink, size: 14)
                        TJStat("总盈亏", TJFormat.signedMoney(account.totalPnL),
                               color: theme.pnlColor(account.totalPnL), size: 14)
                    }
                    TJDivider()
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

    // MARK: - 净值曲线

    private func validEquityPoints(_ points: [EquityPoint]) -> [EquityPoint] {
        return points.filter { point in
            guard let total = point.total else { return false }
            return total.isFinite
        }
    }

    private func equityCard(_ equity: EquityResponse, points: [EquityPoint]) -> some View {
        let latest = points[points.count - 1]
        return TJCard {
            VStack(alignment: .leading, spacing: TJSpace.sm) {
                TJCardTitle("净值曲线", trailing: "近 \(equity.days) 天")
                HStack(alignment: .firstTextBaseline, spacing: TJSpace.sm) {
                    TJNum(TJFormat.money(latest.total), size: 22, weight: .bold, color: theme.ink)
                    if let pnl = latest.pnl, pnl.isFinite {
                        TJNum(TJFormat.signedMoney(pnl), size: 13, weight: .medium,
                              color: theme.pnlColor(pnl))
                    }
                    if let pct = latest.pnlPct, pct.isFinite {
                        Text(TJFormat.signedPct(pct))
                            .font(TJType.number(12, weight: .medium))
                            .foregroundColor(theme.pnlColor(pct))
                    }
                    Spacer(minLength: 0)
                }
                EquityCurveView(points: points)
                    .frame(height: 132)
                if latest.missing > 0 {
                    Text("当日有 \(latest.missing) 只持仓无行情，未计入市值")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                }
                if !equity.note.isEmpty {
                    Text(equity.note)
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - 待复盘

    @ViewBuilder
    private func pendingSection(_ dashboard: Dashboard) -> some View {
        let list = pending?.pending ?? []
        let count = pending?.count ?? dashboard.pendingCount
        if count > 0 {
            TJSec("待复盘", subtitle: "\(count) 笔已平仓尚未复盘") {
                if list.isEmpty {
                    TJCard {
                        VStack(alignment: .leading, spacing: TJSpace.sm) {
                            Text("趁记忆还清楚，把当时的判断和实际执行写下来。")
                                .font(TJType.subhead())
                                .foregroundColor(theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                            Button(action: {
                                Haptics.tap()
                                router.selected = .plans
                            }) {
                                Text("去计划里复盘")
                            }
                            .buttonStyle(TJSecondaryButtonStyle())
                        }
                    }
                } else {
                    TJCard(padding: 0) {
                        VStack(spacing: 0) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { pair in
                                NavigationLink(destination: PlanDetailView(planID: pair.element.planID)) {
                                    TJPendingRow(row: pair.element)
                                }
                                .buttonStyle(PlainButtonStyle())
                                .hapticTap()
                                if pair.offset != list.count - 1 {
                                    TJDivider().padding(.leading, TJSpace.lg)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 本月

    private func monthCard(_ dashboard: Dashboard) -> some View {
        return TJSec("本月复盘", subtitle: "\(dashboard.monthWins) 胜 / \(max(dashboard.monthCount - dashboard.monthWins, 0)) 负，按系统 R 统计") {
            TJCard {
                HStack(alignment: .top, spacing: TJSpace.sm) {
                    TJStat("已复盘", "\(dashboard.monthCount)", color: theme.ink, size: 20)
                    TJStat("胜率",
                           dashboard.monthCount == 0 ? "—" : TJFormat.pct(dashboard.monthWinRate),
                           color: theme.ink, size: 20)
                    TJStat("平均R", TJFormat.r(dashboard.monthAvgR),
                           color: theme.pnlColor(dashboard.monthAvgR), size: 20)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text("本月已实现")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                    Spacer(minLength: 4)
                    TJNum(dashboard.monthCount == 0 ? "—" : TJFormat.signedMoney(dashboard.monthPnL),
                          size: 14, weight: .medium,
                          color: theme.pnlColor(dashboard.monthCount == 0 ? nil : dashboard.monthPnL))
                }
                .padding(.top, TJSpace.xs)
            }
        }
    }

    // MARK: - 数据

    private func sortedWatches(_ watches: [Watch]) -> [Watch] {
        return watches.sorted { lhs, rhs in
            if lhs.priorityRank != rhs.priorityRank { return lhs.priorityRank < rhs.priorityRank }
            return lhs.createdAt > rhs.createdAt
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
            let loadedDashboard = try await session.api.dashboard()

            var loadedAccount: Account?
            do {
                loadedAccount = try await session.api.account()
            } catch {
                loadedAccount = nil
            }

            var loadedEquity: EquityResponse?
            do {
                loadedEquity = try await session.api.equity(days: 90)
            } catch {
                loadedEquity = nil
            }

            var loadedPending: PendingReviewsResponse?
            do {
                loadedPending = try await session.api.pendingReviews()
            } catch {
                loadedPending = nil
            }

            await MainActor.run {
                dashboard = loadedDashboard
                account = loadedAccount
                equity = loadedEquity
                pending = loadedPending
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

// MARK: - Rows

/// 计划列表行（2.0.0 版）。列表与概览共用同一套层次：
/// 名称主、代码次、右侧现价与状态；下面一行三个服务端口径的指标。
struct TJPlanRow: View {
    @Environment(\.theme) private var theme
    var plan: Plan

    var body: some View {
        return VStack(alignment: .leading, spacing: TJSpace.sm) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(plan.name)
                    .font(TJType.headline())
                    .foregroundColor(theme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(2)
                Text(plan.symbol)
                    .font(TJType.number(12, weight: .medium))
                    .foregroundColor(theme.ink3)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                if plan.isDayTrade {
                    TJT0Tag()
                }
                Spacer(minLength: 4)
                TJQuoteLine(plan.quote, size: 13)
                TJStatusBadge(status: plan.status)
            }

            HStack(alignment: .top, spacing: TJSpace.sm) {
                TJStat("加权成本",
                       plan.pnl.hasTrades ? TJFormat.price(plan.pnl.avgCost) : "—",
                       color: plan.pnl.hasTrades ? theme.ink : theme.ink3, size: 13)
                TJStat("已实现",
                       plan.pnl.hasTrades ? TJFormat.signedMoney(plan.pnl.realized) : "—",
                       color: plan.pnl.hasTrades ? theme.pnlColor(plan.pnl.realized) : theme.ink3,
                       size: 13)
                TJStat("R",
                       plan.pnl.hasR ? TJFormat.r(plan.pnl.rMultiple) : "—",
                       color: plan.pnl.hasR ? theme.pnlColor(plan.pnl.rMultiple) : theme.ink3,
                       size: 13)
            }

            KLineMini(symbol: plan.symbol, market: plan.market, height: 24)

            HStack(spacing: 6) {
                if plan.direction == "short" {
                    Text(plan.directionLabel)
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                    Text("·").foregroundColor(theme.ink3)
                }
                Text(plan.timeframe.isEmpty ? "—" : plan.timeframe)
                    .font(TJType.caption())
                    .foregroundColor(theme.ink3)
                Text("·").foregroundColor(theme.ink3)
                Text(plan.strategyName.isEmpty ? "无策略" : plan.strategyName)
                    .font(TJType.caption())
                    .foregroundColor(theme.ink3)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if !plan.planSnapshot.isEmpty {
                    Text("已冻结")
                        .font(TJType.micro())
                        .foregroundColor(theme.ink3)
                }
            }
        }
        .padding(.horizontal, TJSpace.lg)
        .padding(.vertical, TJSpace.md)
        .contentShape(Rectangle())
    }
}

struct TJWatchRow: View {
    @Environment(\.theme) private var theme
    var watch: Watch

    var body: some View {
        return VStack(alignment: .leading, spacing: TJSpace.sm) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(watch.name.isEmpty ? watch.symbol : watch.name)
                    .font(TJType.headline())
                    .foregroundColor(theme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(2)
                Text(watch.symbol)
                    .font(TJType.number(12, weight: .medium))
                    .foregroundColor(theme.ink3)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                if watch.isDayTrade {
                    TJT0Tag()
                }
                Spacer(minLength: 4)
                TJQuoteLine(watch.quote, size: 13)
                if let level = PriorityLevel(rawValue: watch.priority) {
                    StarRating(level: level)
                }
            }

            if !watch.triggerCondition.isEmpty {
                Text(watch.triggerCondition)
                    .font(TJType.subhead())
                    .foregroundColor(theme.ink)
                    .lineLimit(2)
            }

            KLineMini(symbol: watch.symbol, market: watch.market, height: 24)

            HStack(spacing: 6) {
                if let signal = watch.signal,
                   signal.isDisplayable, signal.state != "no_range", signal.isInRange {
                    TJPill(signal.text, tint: theme.up, filled: true)
                }
                Text("区间 \(watch.rangeText)")
                    .font(TJType.number(11, weight: .regular))
                    .foregroundColor(theme.ink3)
                    .lineLimit(1)
                Text("·").foregroundColor(theme.ink3)
                Text("观察 \(watch.watchingDays) 天")
                    .font(TJType.number(11, weight: .regular))
                    .foregroundColor(theme.ink3)
                    .lineLimit(1)
                if let signal = watch.signal,
                   signal.isDisplayable, signal.state != "no_range", !signal.isInRange {
                    Text("·").foregroundColor(theme.ink3)
                    Text(signal.text)
                        .font(TJType.number(11, weight: .regular))
                        .foregroundColor(theme.ink3)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, TJSpace.lg)
        .padding(.vertical, TJSpace.md)
        .contentShape(Rectangle())
    }
}

struct TJPendingRow: View {
    @Environment(\.theme) private var theme
    var row: PendingReview

    var body: some View {
        return VStack(alignment: .leading, spacing: TJSpace.xs + 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(row.name.isEmpty ? row.symbol : row.name)
                    .font(TJType.bodyMedium())
                    .foregroundColor(theme.ink)
                    .lineLimit(1)
                Text(row.symbol)
                    .font(TJType.number(11, weight: .medium))
                    .foregroundColor(theme.ink3)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 4)
                if let realized = row.realized {
                    TJNum(TJFormat.signedMoney(realized), size: 13, weight: .medium,
                          color: theme.pnlColor(realized))
                } else {
                    TJNum("—", size: 13, weight: .medium, color: theme.ink3)
                }
            }
            HStack(spacing: TJSpace.sm) {
                Text(TJFormat.day(row.closedAt))
                    .font(TJType.number(11, weight: .regular))
                    .foregroundColor(theme.ink3)
                if let r = row.systemR {
                    Text(TJFormat.r(r))
                        .font(TJType.number(11, weight: .regular))
                        .foregroundColor(theme.pnlColor(r))
                } else {
                    Text("R —")
                        .font(TJType.number(11, weight: .regular))
                        .foregroundColor(theme.ink3)
                }
                if row.holdingDays > 0 {
                    Text("持有 \(row.holdingDays) 天")
                        .font(TJType.number(11, weight: .regular))
                        .foregroundColor(theme.ink3)
                }
                Spacer(minLength: 0)
                Text("去复盘")
                    .font(TJType.captionMedium())
                    .foregroundColor(theme.accent)
            }
        }
        .padding(.horizontal, TJSpace.lg)
        .padding(.vertical, TJSpace.md)
        .contentShape(Rectangle())
    }
}

// MARK: - Equity curve

/// 轻量净值折线：只用 SwiftUI `Path`，不引入任何图表依赖。
/// 传入的点已经过 `total != nil` 过滤，这里不发明缺失值。
struct EquityCurveView: View {
    @Environment(\.theme) private var theme
    var points: [EquityPoint]

    var body: some View {
        GeometryReader { geo in
            let pts = plotPoints(size: geo.size)
            ZStack {
                if pts.count >= 2 {
                    Path { path in
                        path.move(to: pts[0])
                        for index in 1..<pts.count {
                            path.addLine(to: pts[index])
                        }
                    }
                    .stroke(theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                    Path { path in
                        path.move(to: CGPoint(x: pts[0].x, y: geo.size.height))
                        for point in pts {
                            path.addLine(to: point)
                        }
                        path.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: geo.size.height))
                        path.closeSubpath()
                    }
                    .fill(theme.accent.opacity(0.10))

                    Circle()
                        .fill(theme.accent)
                        .frame(width: 6, height: 6)
                        .position(x: pts[pts.count - 1].x, y: pts[pts.count - 1].y)
                } else {
                    TJDivider()
                }
            }
        }
    }

    private func plotPoints(size: CGSize) -> [CGPoint] {
        let values: [Double] = points.compactMap { point in
            guard let total = point.total, total.isFinite else { return nil }
            return total
        }
        guard values.count >= 2, size.width > 0, size.height > 0 else { return [] }
        let minValue = values.min() ?? 0
        let maxValue = values.max() ?? 1
        var span = maxValue - minValue
        if span == 0 {
            span = max(abs(maxValue) * 0.02, 1)
        }
        let topPadding: CGFloat = 4
        let usableHeight = max(size.height - topPadding * 2, 1)
        let lastIndex = CGFloat(values.count - 1)
        var out: [CGPoint] = []
        for (index, value) in values.enumerated() {
            let x: CGFloat = CGFloat(index) / lastIndex * size.width
            let ratio: CGFloat = CGFloat((value - minValue) / span)
            let y: CGFloat = size.height - topPadding - ratio * usableHeight
            out.append(CGPoint(x: x, y: y))
        }
        return out
    }
}
