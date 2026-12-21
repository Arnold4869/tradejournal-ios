import SwiftUI

/// 统计（主 Tab）。所有 R 都是系统 R（来自 `/stats` 的 AvgR），
/// 复盘列表来自 `/reviews`，不复用复盘手填的 R。
/// 2.1.0：每个维度是一张连续的表格（列头 + 固定列宽的行），不是一叠卡片。
struct StatsView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    @State private var stats: Stats?
    @State private var reviews: [ReviewRow] = []
    @State private var state: LoadState = .loading

    private let embedInStack: Bool

    init(embedInStack: Bool = true) {
        self.embedInStack = embedInStack
    }

    var body: some View {
        if embedInStack {
            NavigationView {
                statsPage
            }
            .navigationViewStyle(StackNavigationViewStyle())
        } else {
            statsPage
        }
    }

    private var statsPage: some View {
        TJPage {
            switch state {
            case .loading:
                TJLoading(count: 3, height: 120)
            case .failed(let message):
                TJErrorState(message: message, retry: {
                    reload()
                })
            case .loaded:
                if let stats = stats {
                    loadedBody(stats)
                }
            }
        }
        .navigationBarTitle("统计", displayMode: .large)
        .refreshable {
            await load()
        }
        .onAppear {
            if stats == nil {
                reload()
            }
        }
    }

    private func overallPnl(_ stats: Stats) -> Double? {
        guard stats.totalReview > 0 else { return nil }
        return stats.strategies.reduce(0.0) { $0 + $1.sumPnL }
    }

    @ViewBuilder
    private func loadedBody(_ stats: Stats) -> some View {
        TJBand("总览", subtitle: "平均 R 只统计有系统 R 的复盘")
        TJSpan(padding: TJSpace.page, bottomRule: true) {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                HStack(spacing: 0) {
                    TJStat("已复盘", "\(stats.totalReview)", color: theme.ink, size: 20)
                        .padding(.horizontal, 8)
                    Rectangle().fill(theme.divider).frame(width: 1, height: 32)
                    TJStat("胜率",
                           stats.totalReview == 0 ? "—" : TJFormat.pct(stats.overallWin),
                           color: theme.ink, size: 20)
                        .padding(.horizontal, 8)
                    Rectangle().fill(theme.divider).frame(width: 1, height: 32)
                    TJStat("平均R", TJFormat.r(stats.overallAvgR),
                           color: theme.pnlColor(stats.overallAvgR), size: 20)
                        .padding(.horizontal, 8)
                }
                TJRule()
                HStack(spacing: 0) {
                    TJStat("计划", "\(stats.totalPlans)", color: theme.ink2, size: 13)
                        .padding(.horizontal, 4)
                    TJStat("成交", "\(stats.totalTrades)", color: theme.ink2, size: 13)
                        .padding(.horizontal, 4)
                    TJStat("未结束", "\(stats.totalOpen)", color: theme.ink2, size: 13)
                        .padding(.horizontal, 4)
                    TJStat("累计盈亏",
                           overallPnl(stats) == nil ? "—" : TJFormat.signedMoney(overallPnl(stats)),
                           color: theme.pnlColor(overallPnl(stats)), size: 13)
                        .padding(.horizontal, 4)
                }
                Text("没有成交或没有止损的交易不计为 0R。累计盈亏由服务端各策略汇总相加。")
                    .font(TJType.micro())
                    .foregroundColor(theme.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        TJBand("按策略", subtitle: "胜率、平均 R、累计盈亏", trailing: "\(stats.strategies.count) 套")
        if stats.strategies.isEmpty {
            TJEmptyState(icon: "square.grid.2x2",
                         title: "还没有策略数据",
                         message: "计划关联策略模板后，这里会按策略汇总胜率和 R。")
        } else {
            TJTableHeader("策略 / 复盘",
                          columns: [("平均R", 52), ("盈亏", 86)])
            TJList {
                ForEach(Array(stats.strategies.enumerated()), id: \.offset) { pair in
                    strategyRow(pair.element)
                    if pair.offset != stats.strategies.count - 1 {
                        TJRowDivider()
                    }
                }
            }
        }

        TJBand("按月份", subtitle: "月度复盘汇总", trailing: "\(stats.months.count) 个月")
        if stats.months.isEmpty {
            TJEmptyState(icon: "calendar",
                         title: "还没有月度数据",
                         message: "完成复盘后，这里按月汇总。")
        } else {
            TJTableHeader("月份 / 复盘",
                          columns: [("R", 52), ("盈亏", 86)])
            TJList {
                ForEach(Array(stats.months.enumerated()), id: \.offset) { pair in
                    monthRow(pair.element)
                    if pair.offset != stats.months.count - 1 {
                        TJRowDivider()
                    }
                }
            }
        }

        TJBand("按标的", subtitle: "同一只票做多次之后看这里", trailing: "\(stats.symbols.count) 只")
        if stats.symbols.isEmpty {
            TJEmptyState(icon: "chart.line.uptrend.xyaxis",
                         title: "还没有标的统计",
                         message: "同一只票做多次之后，这里能看出你在它身上到底赚不赚钱。")
        } else {
            TJTableHeader("标的 / 名称", columns: [("盈亏", 86)])
            TJList {
                ForEach(Array(stats.symbols.enumerated()), id: \.offset) { pair in
                    symbolRow(pair.element)
                    if pair.offset != stats.symbols.count - 1 {
                        TJRowDivider()
                    }
                }
            }
        }

        TJBand("偏差标签频次", subtitle: "复盘时勾选的偏差排行", trailing: "\(stats.topTags.count) 个")
        if stats.topTags.isEmpty {
            TJEmptyState(icon: "tag",
                         title: "还没有偏差标签",
                         message: "复盘时勾选偏差，这里会统计你最常犯的错。")
        } else {
            TJSpan(padding: TJSpace.page, bottomRule: true) {
                VStack(alignment: .leading, spacing: TJSpace.sm) {
                    ForEach(Array(stats.topTags.enumerated()), id: \.offset) { pair in
                        if pair.offset > 0 { TJRule() }
                        tagRow(pair.element, maxCount: stats.topTags.first?.count ?? 1)
                    }
                }
            }
        }

        TJBand("是否按计划", subtitle: "对照执行纪律与结果")
        if stats.follow.isEmpty {
            TJEmptyState(icon: "checkmark.seal",
                         title: "还没有对照数据",
                         message: "复盘时选择「是否按计划」，这里会对比两种情况的胜率。")
        } else {
            TJTableHeader("分组 / 复盘", columns: [("平均R", 56)])
            TJList {
                ForEach(Array(stats.follow.enumerated()), id: \.offset) { pair in
                    followRow(pair.element)
                    if pair.offset != stats.follow.count - 1 {
                        TJRowDivider()
                    }
                }
            }
        }

        TJBand("复盘列表", subtitle: "按复盘时间倒序", trailing: "\(reviews.count) 条")
        if reviews.isEmpty {
            TJEmptyState(icon: "text.book.closed",
                         title: "还没有复盘记录",
                         message: "平仓后写下执行偏差和教训，下次立项才有参照。")
        } else {
            TJTableHeader("标的 / 结果", columns: [("盈亏", 86)])
            TJList {
                ForEach(Array(reviews.enumerated()), id: \.element.id) { pair in
                    NavigationLink(destination: PlanDetailView(planID: pair.element.planID)
                        .environmentObject(session)) {
                        reviewRow(pair.element)
                    }
                    .buttonStyle(PlainButtonStyle())
                    .hapticTap()
                    if pair.offset != reviews.count - 1 {
                        TJRowDivider()
                    }
                }
            }
        }
    }

    private func strategyRow(_ stat: StrategyStat) -> some View {
        return HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(stat.strategyName.isEmpty ? "未分类" : stat.strategyName)
                        .font(TJType.bodyMedium())
                        .foregroundColor(theme.ink)
                        .lineLimit(1)
                    if !stat.kind.isEmpty {
                        TJPill(stat.kindLabel, tint: theme.ink2)
                    }
                }
                Text(subline(stat))
                    .font(TJType.number(10, weight: .regular))
                    .foregroundColor(theme.ink3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, TJGrid.gutter)

            TJStackedCell(primary: TJFormat.r(stat.avgR),
                          primaryColor: theme.pnlColor(stat.avgR),
                          width: 52, primarySize: 12)
            TJStackedCell(primary: TJFormat.signedMoney(stat.sumPnL),
                          primaryColor: theme.pnlColor(stat.sumPnL),
                          width: 86, primarySize: 12)
        }
        .padding(.horizontal, TJSpace.page)
        .padding(.vertical, TJSpace.rowV)
    }

    private func subline(_ stat: StrategyStat) -> String {
        var parts: [String] = []
        parts.append("\(stat.reviewed) 复盘")
        parts.append("\(stat.wins) 胜")
        parts.append(stat.reviewed == 0 ? "胜率 —" : "胜率 \(TJFormat.pct(stat.winRate))")
        if stat.reviewed > 0 { parts.append("盈 \(stat.wins) / 亏 \(stat.losses)") }
        if stat.hasProfitFactor { parts.append("盈亏比 \(String(format: "%.2f", stat.profitFactor))") }
        return parts.joined(separator: " · ")
    }

    private func monthRow(_ stat: MonthStat) -> some View {
        return HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(stat.month)
                    .font(TJType.number(13, weight: .semibold))
                    .foregroundColor(theme.ink)
                Text(stat.reviewed == 0
                     ? "\(stat.reviewed) 复盘 · 胜率 —"
                     : "\(stat.reviewed) 复盘 · 胜率 \(TJFormat.pct(stat.winRate))")
                    .font(TJType.number(10, weight: .regular))
                    .foregroundColor(theme.ink3)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, TJGrid.gutter)

            TJStackedCell(primary: TJFormat.r(stat.avgR),
                          primaryColor: theme.pnlColor(stat.avgR),
                          width: 52, primarySize: 12)
            TJStackedCell(primary: TJFormat.signedMoney(stat.sumPnL),
                          primaryColor: theme.pnlColor(stat.sumPnL),
                          width: 86, primarySize: 12)
        }
        .padding(.horizontal, TJSpace.page)
        .padding(.vertical, TJSpace.rowV)
    }

    private func symbolRow(_ stat: SymbolStat) -> some View {
        return HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(stat.symbol)
                        .font(TJType.number(12, weight: .semibold))
                        .foregroundColor(theme.ink)
                    Text(stat.name)
                        .font(TJType.subhead())
                        .foregroundColor(theme.ink2)
                        .lineLimit(1)
                }
                Text(stat.reviewed == 0
                     ? "\(stat.reviewed) 次 · 胜率 —"
                     : "\(stat.reviewed) 次 · \(stat.wins) 胜 · \(TJFormat.pct(stat.winRate))")
                    .font(TJType.number(10, weight: .regular))
                    .foregroundColor(theme.ink3)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, TJGrid.gutter)

            TJStackedCell(primary: TJFormat.signedMoney(stat.sumPnL),
                          primaryColor: theme.pnlColor(stat.sumPnL),
                          width: 86, primarySize: 12)
        }
        .padding(.horizontal, TJSpace.page)
        .padding(.vertical, TJSpace.rowV)
    }

    private func tagRow(_ tag: TagCount, maxCount: Int) -> some View {
        return HStack(alignment: .center, spacing: TJSpace.sm) {
            Text(tag.tag)
                .font(TJType.subhead())
                .foregroundColor(theme.ink)
                .frame(width: 82, alignment: .leading)
                .lineLimit(1)
            GeometryReader { proxy in
                let ratio = maxCount > 0 ? CGFloat(tag.count) / CGFloat(maxCount) : CGFloat(0)
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(theme.up.opacity(0.08))
                    Rectangle()
                        .fill(theme.up.opacity(0.40))
                        .frame(width: max(proxy.size.width * ratio, 3))
                }
            }
            .frame(height: 7)
            TJNum("\(tag.count)", size: 12, weight: .medium, color: theme.ink2)
                .frame(width: 28, alignment: .trailing)
        }
        .padding(.vertical, 5)
    }

    private func followRow(_ stat: FollowStat) -> some View {
        return HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(stat.label)
                    .font(TJType.bodyMedium())
                    .foregroundColor(theme.ink)
                Text(stat.reviewed == 0
                     ? "\(stat.reviewed) 复盘 · 胜率 —"
                     : "\(stat.reviewed) 复盘 · 胜率 \(TJFormat.pct(stat.winRate))")
                    .font(TJType.number(10, weight: .regular))
                    .foregroundColor(theme.ink3)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, TJGrid.gutter)

            TJStackedCell(primary: TJFormat.r(stat.avgR),
                          primaryColor: theme.pnlColor(stat.avgR),
                          width: 56, primarySize: 12)
        }
        .padding(.horizontal, TJSpace.page)
        .padding(.vertical, TJSpace.rowV)
    }

    private func reviewRow(_ row: ReviewRow) -> some View {
        return HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(row.name)
                        .font(TJType.bodyMedium())
                        .foregroundColor(theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(2)
                    Text(row.resultLabel)
                        .font(TJType.label())
                        .foregroundColor(theme.resultColor(row.result))
                }
                Text("\(TJFormat.day(row.reviewedAt)) · \(row.followedLabel)"
                     + (row.strategyName.isEmpty ? "" : " · \(row.strategyName)"))
                    .font(TJType.number(10, weight: .regular))
                    .foregroundColor(theme.ink3)
                    .lineLimit(1)
                if !row.lesson.isEmpty {
                    Text(row.lesson)
                        .font(TJType.readingSmall())
                        .foregroundColor(theme.ink2)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, TJGrid.gutter)

            TJStackedCell(primary: row.pnl == nil ? "—" : TJFormat.signedMoney(row.pnl),
                          primaryColor: theme.pnlColor(row.pnl),
                          width: 86, primarySize: 12)
        }
        .padding(.horizontal, TJSpace.page)
        .padding(.vertical, TJSpace.rowV)
        .contentShape(Rectangle())
    }

    private func reload() {
        state = .loading
        Task {
            await load()
        }
    }

    private func load() async {
        do {
            let loadedStats = try await session.api.stats()
            var loadedReviews: [ReviewRow] = []
            if let rows = try? await session.api.reviews(limit: 100) {
                loadedReviews = rows
            }
            await MainActor.run {
                stats = loadedStats
                reviews = loadedReviews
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
