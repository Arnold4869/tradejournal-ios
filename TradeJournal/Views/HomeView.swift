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
            TJBand("账户", subtitle: "实仓 · 全部数字来自服务端")
            TJAccountStatement(account: account,
                               actionTitle: account.initialCapital <= 0 ? "去填写本金" : "查看持仓",
                               onAction: {
                                   Haptics.tap()
                                   router.selected = .account
                               })
        }

        if let equity = equity {
            let valid = validEquityPoints(equity.points)
            if valid.count >= 2 {
                equitySection(equity, points: valid)
            }
        }

        pendingSection(dashboard)
        monthSection(dashboard)
        activePlansSection(dashboard)
        watchPoolSection(dashboard)
    }

    // MARK: - 净值曲线

    private func validEquityPoints(_ points: [EquityPoint]) -> [EquityPoint] {
        return points.filter { point in
            guard let total = point.total else { return false }
            return total.isFinite
        }
    }

    @ViewBuilder
    private func equitySection(_ equity: EquityResponse, points: [EquityPoint]) -> some View {
        let latest = points[points.count - 1]
        TJBand("净值曲线",
               subtitle: "近 \(equity.days) 天 · 按服务端资产快照",
               trailing: latest.date)
        TJSpan(padding: TJSpace.page, bottomRule: true) {
            VStack(alignment: .leading, spacing: TJSpace.sm) {
                HStack(alignment: .lastTextBaseline, spacing: TJSpace.sm) {
                    TJNum(TJFormat.money(latest.total), size: 22, weight: .bold, color: theme.ink)
                    Spacer(minLength: 4)
                    if let pnl = latest.pnl, pnl.isFinite {
                        VStack(alignment: .trailing, spacing: 1) {
                            TJNum(TJFormat.signedMoney(pnl), size: 12, weight: .medium,
                                  color: theme.pnlColor(pnl))
                            if let pct = latest.pnlPct, pct.isFinite {
                                Text(TJFormat.signedPct(pct))
                                    .font(TJType.number(10, weight: .medium))
                                    .foregroundColor(theme.pnlColor(pct))
                            }
                        }
                    }
                }
                EquityCurveView(points: points)
                    .frame(height: 120)
                if latest.missing > 0 {
                    Text("当日有 \(latest.missing) 只持仓无行情，未计入市值")
                        .font(TJType.micro())
                        .foregroundColor(theme.ink3)
                }
                if !equity.note.isEmpty {
                    Text(equity.note)
                        .font(TJType.micro())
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
            TJBand("待复盘", subtitle: "\(count) 笔已平仓尚未复盘", trailing: "需要写复盘")
            if list.isEmpty {
                TJSpan(bottomRule: true) {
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
                TJTableHeader("标的 / 平仓日",
                              columns: [("已实现", TJGrid.money), ("R", TJGrid.r)])
                TJList {
                    ForEach(Array(list.enumerated()), id: \.element.id) { pair in
                        NavigationLink(destination: PlanDetailView(planID: pair.element.planID)) {
                            TJPendingRow(row: pair.element)
                        }
                        .buttonStyle(PlainButtonStyle())
                        .hapticTap()
                        if pair.offset != list.count - 1 {
                            TJRowDivider()
                        }
                    }
                }
            }
        }
    }

    // MARK: - 本月

    @ViewBuilder
    private func monthSection(_ dashboard: Dashboard) -> some View {
        let losses = max(dashboard.monthCount - dashboard.monthWins, 0)
        TJBand("本月复盘", subtitle: "\(dashboard.monthWins) 胜 / \(losses) 负，按系统 R 统计")
        HStack(spacing: 0) {
            monthCell("已复盘", "\(dashboard.monthCount)", theme.ink)
            Rectangle().fill(theme.divider).frame(width: 1, height: 30)
            monthCell("胜率",
                      dashboard.monthCount == 0 ? "—" : TJFormat.pct(dashboard.monthWinRate),
                      theme.ink)
            Rectangle().fill(theme.divider).frame(width: 1, height: 30)
            monthCell("平均 R", TJFormat.r(dashboard.monthAvgR),
                      theme.pnlColor(dashboard.monthAvgR))
        }
        .background(theme.card)
        HStack(alignment: .firstTextBaseline) {
            Text("本月已实现")
                .font(TJType.label())
                .tracking(0.4)
                .foregroundColor(theme.ink3)
            Spacer(minLength: 4)
            TJNum(dashboard.monthCount == 0 ? "—" : TJFormat.signedMoney(dashboard.monthPnL),
                  size: 13, weight: .medium,
                  color: theme.pnlColor(dashboard.monthCount == 0 ? nil : dashboard.monthPnL))
        }
        .padding(.horizontal, TJSpace.page)
        .padding(.vertical, 8)
        .background(theme.card)
        .overlay(alignment: .top) { TJRule() }
        .overlay(alignment: .bottom) { TJRule() }
    }

    private func monthCell(_ label: String, _ value: String, _ color: Color) -> some View {
        return VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(TJType.label())
                .tracking(0.4)
                .foregroundColor(theme.ink3)
                .lineLimit(1)
            TJNum(value, size: 18, weight: .bold, color: color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, TJSpace.md)
        .padding(.vertical, 8)
    }

    // MARK: - 在建仓 / 观察池

    @ViewBuilder
    private func activePlansSection(_ dashboard: Dashboard) -> some View {
        TJBand("在建仓", subtitle: "\(dashboard.positionCount) 笔在建仓", trailing: "计划")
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
            TJTableHeader("标的 / 策略",
                          columns: [("现价", TJGrid.quote),
                                    ("已实现", TJGrid.money),
                                    ("R", TJGrid.r)])
            TJList {
                ForEach(Array(dashboard.activePlans.enumerated()), id: \.element.id) { pair in
                    NavigationLink(destination: PlanDetailView(planID: pair.element.id)) {
                        TJPlanRow(plan: pair.element)
                    }
                    .buttonStyle(PlainButtonStyle())
                    .hapticTap()
                    if pair.offset != dashboard.activePlans.count - 1 {
                        TJRowDivider()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func watchPoolSection(_ dashboard: Dashboard) -> some View {
        let rows = sortedWatches(dashboard.watchTodos)
        TJBand("观察池", subtitle: "\(dashboard.openWatch) 只在等触发条件", trailing: "关注")
        if rows.isEmpty {
            TJEmptyState(icon: "eye",
                         title: "没有在关注的标的",
                         message: "把想等的机会记下来，到点再决定要不要立项。",
                         actionTitle: "去关注",
                         action: {
                             Haptics.tap()
                             router.selected = .watches
                         })
        } else {
            TJTableHeader("标的 / 触发条件",
                          columns: [("现价", TJGrid.quote),
                                    ("信号", TJGrid.signal),
                                    ("关注", TJGrid.aux)])
            TJList {
                ForEach(Array(rows.enumerated()), id: \.element.id) { pair in
                    NavigationLink(destination: WatchDetailView(watchID: pair.element.id)) {
                        TJWatchRow(watch: pair.element)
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
//
// 2.1.0 的行不是卡片：它直接坐在连续的 TJList 表面里，左侧是「这是什么」，
// 右侧是固定的三列数字（现价 / 金额或信号 / R 或关注度）。列宽来自 TJGrid，
// 所以不同行、不同屏幕的同一指标都在同一条竖线上。

struct TJPlanRow: View {
    @Environment(\.theme) private var theme
    var plan: Plan

    private var quotePrimary: String {
        guard let quote = plan.quote, quote.hasPrice else { return "—" }
        return TJFormat.price(quote.last)
    }

    private var quoteSecondary: String? {
        guard let quote = plan.quote, quote.hasPrice,
              let pct = quote.changePct, pct.isFinite, pct != 0 else { return nil }
        return TJFormat.signedPct(pct)
    }

    private var quoteColor: Color {
        guard let quote = plan.quote, quote.hasPrice else { return theme.ink3 }
        if quote.isUp { return theme.up }
        if quote.isDown { return theme.down }
        return theme.ink
    }

    private var subline: String {
        var parts: [String] = []
        if plan.pnl.hasTrades { parts.append("成本 \(TJFormat.price(plan.pnl.avgCost))") }
        if plan.direction == "short" { parts.append(plan.directionLabel) }
        if !plan.timeframe.isEmpty { parts.append(plan.timeframe) }
        parts.append(plan.strategyName.isEmpty ? "无策略" : plan.strategyName)
        return parts.joined(separator: " · ")
    }

    var body: some View {
        return VStack(alignment: .leading, spacing: TJSpace.xs) {
            HStack(alignment: .center, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(plan.name)
                            .font(TJType.headline())
                            .foregroundColor(theme.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .layoutPriority(2)
                        if plan.isDayTrade {
                            TJT0Tag()
                        }
                        if !plan.planSnapshot.isEmpty {
                            Text("已冻结")
                                .font(TJType.micro())
                                .foregroundColor(theme.ink3)
                                .lineLimit(1)
                        }
                    }
                    HStack(spacing: 4) {
                        TJStatusBadge(status: plan.status)
                        Text(subline)
                            .font(TJType.caption())
                            .foregroundColor(theme.ink3)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, TJGrid.gutter)

                TJStackedCell(primary: quotePrimary, primaryColor: quoteColor,
                              secondary: quoteSecondary, secondaryColor: quoteColor,
                              width: TJGrid.quote)
                TJStackedCell(primary: plan.pnl.hasTrades ? TJFormat.signedMoney(plan.pnl.realized) : "—",
                              primaryColor: plan.pnl.hasTrades ? theme.pnlColor(plan.pnl.realized) : theme.ink3,
                              width: TJGrid.money)
                TJStackedCell(primary: plan.pnl.hasR ? TJFormat.r(plan.pnl.rMultiple) : "—",
                              primaryColor: plan.pnl.hasR ? theme.pnlColor(plan.pnl.rMultiple) : theme.ink3,
                              width: TJGrid.r)
            }
        }
        .padding(.horizontal, TJSpace.page)
        .padding(.vertical, TJSpace.rowV)
        .contentShape(Rectangle())
    }
}

struct TJWatchRow: View {
    @Environment(\.theme) private var theme
    var watch: Watch

    private var quotePrimary: String {
        guard let quote = watch.quote, quote.hasPrice else { return "—" }
        return TJFormat.price(quote.last)
    }

    private var quoteSecondary: String? {
        guard let quote = watch.quote, quote.hasPrice,
              let pct = quote.changePct, pct.isFinite, pct != 0 else { return nil }
        return TJFormat.signedPct(pct)
    }

    private var quoteColor: Color {
        guard let quote = watch.quote, quote.hasPrice else { return theme.ink3 }
        if quote.isUp { return theme.up }
        if quote.isDown { return theme.down }
        return theme.ink
    }

    var body: some View {
        return VStack(alignment: .leading, spacing: TJSpace.xs) {
            HStack(alignment: .center, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(watch.name.isEmpty ? watch.symbol : watch.name)
                            .font(TJType.headline())
                            .foregroundColor(theme.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .layoutPriority(2)
                        if watch.isDayTrade {
                            TJT0Tag()
                        }
                    }
                    Text(watch.triggerCondition.isEmpty ? (watch.thesis.isEmpty ? "—" : watch.thesis) : watch.triggerCondition)
                        .font(TJType.caption())
                        .foregroundColor(theme.ink2)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, TJGrid.gutter)

                TJStackedCell(primary: quotePrimary, primaryColor: quoteColor,
                              secondary: quoteSecondary, secondaryColor: quoteColor,
                              width: TJGrid.quote)

                Group {
                    if let signal = watch.signal, signal.isDisplayable {
                        if signal.isInRange {
                            TJPill(signal.text, tint: theme.up, filled: true)
                        } else {
                            Text(signal.text)
                                .font(TJType.number(10, weight: .regular))
                                .foregroundColor(theme.ink3)
                                .lineLimit(1)
                        }
                    } else {
                        Text("—")
                            .font(TJType.number(11, weight: .regular))
                            .foregroundColor(theme.ink3)
                    }
                }
                .frame(width: TJGrid.signal, alignment: .trailing)

                Group {
                    if let level = PriorityLevel(rawValue: watch.priority) {
                        StarRating(level: level, size: 10)
                    } else {
                        Text("—")
                            .font(TJType.number(11, weight: .regular))
                            .foregroundColor(theme.ink3)
                    }
                }
                .frame(width: TJGrid.aux, alignment: .trailing)
            }

            HStack(spacing: TJSpace.sm) {
                Text("区间 \(watch.rangeText)")
                    .font(TJType.number(10, weight: .regular))
                    .foregroundColor(theme.ink3)
                    .lineLimit(1)
                Text("观察 \(watch.watchingDays) 天")
                    .font(TJType.number(10, weight: .regular))
                    .foregroundColor(theme.ink3)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, TJSpace.page)
        .padding(.vertical, TJSpace.rowV)
        .contentShape(Rectangle())
    }
}

struct TJPendingRow: View {
    @Environment(\.theme) private var theme
    var row: PendingReview

    var body: some View {
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(row.name.isEmpty ? row.symbol : row.name)
                            .font(TJType.bodyMedium())
                            .foregroundColor(theme.ink)
                            .lineLimit(1)
                    }
                    Text("\(TJFormat.day(row.closedAt)) · 持有 \(row.holdingDays) 天 · \(row.tradesCount) 笔")
                        .font(TJType.number(10, weight: .regular))
                        .foregroundColor(theme.ink3)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, TJGrid.gutter)

                TJStackedCell(primary: row.realized == nil ? "—" : TJFormat.signedMoney(row.realized),
                              primaryColor: theme.pnlColor(row.realized),
                              width: TJGrid.money)
                TJStackedCell(primary: row.systemR == nil ? "—" : TJFormat.r(row.systemR),
                              primaryColor: theme.pnlColor(row.systemR),
                              width: TJGrid.r)
            }
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                Text("去复盘")
                    .font(TJType.captionMedium())
                    .foregroundColor(theme.accent)
            }
        }
        .padding(.horizontal, TJSpace.page)
        .padding(.vertical, TJSpace.rowV)
        .contentShape(Rectangle())
    }
}

// MARK: - Equity curve

/// 轻量净值折线：只用 SwiftUI `Path`，直角画布 + 细网格 + 单条折线。
/// 传入的点已经过 `total != nil` 过滤，这里不发明缺失值。
struct EquityCurveView: View {
    @Environment(\.theme) private var theme
    var points: [EquityPoint]

    var body: some View {
        GeometryReader { geo in
            let pts = plotPoints(size: geo.size)
            ZStack {
                Path { path in
                    let ys: [CGFloat] = [geo.size.height * 0.25, geo.size.height * 0.75]
                    for y in ys {
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: geo.size.width, y: y))
                    }
                }
                .stroke(theme.divider, style: StrokeStyle(lineWidth: 1, dash: [2, 3]))

                if pts.count >= 2 {
                    Path { path in
                        path.move(to: CGPoint(x: pts[0].x, y: geo.size.height))
                        for point in pts {
                            path.addLine(to: point)
                        }
                        path.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: geo.size.height))
                        path.closeSubpath()
                    }
                    .fill(theme.accent.opacity(0.08))

                    Path { path in
                        path.move(to: pts[0])
                        for index in 1..<pts.count {
                            path.addLine(to: pts[index])
                        }
                    }
                    .stroke(theme.accent, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))

                    Rectangle()
                        .fill(theme.accent)
                        .frame(width: 5, height: 5)
                        .position(x: pts[pts.count - 1].x, y: pts[pts.count - 1].y)
                } else {
                    TJRule()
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
        let topPadding: CGFloat = 6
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
