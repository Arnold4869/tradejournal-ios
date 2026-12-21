import SwiftUI

/// 统计（2.0.0 起是主 Tab）。所有 R 都是系统 R（来自 `/stats` 的 AvgR），
/// 复盘列表来自 `/reviews`，不复用复盘手填的 R。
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
        TJBlock {
            TJCard {
                VStack(alignment: .leading, spacing: TJSpace.md) {
                    TJCardTitle("总览")
                    HStack(alignment: .top, spacing: TJSpace.sm) {
                        TJStat("已复盘", "\(stats.totalReview)", color: theme.ink, size: 22)
                        TJStat("胜率",
                               stats.totalReview == 0 ? "—" : TJFormat.pct(stats.overallWin),
                               color: theme.ink, size: 22)
                        TJStat("平均R", TJFormat.r(stats.overallAvgR),
                               color: theme.pnlColor(stats.overallAvgR), size: 22)
                    }
                    TJDivider()
                    HStack(alignment: .top, spacing: TJSpace.sm) {
                        TJStat("计划", "\(stats.totalPlans)", color: theme.ink2, size: 14)
                        TJStat("成交", "\(stats.totalTrades)", color: theme.ink2, size: 14)
                        TJStat("未结束", "\(stats.totalOpen)", color: theme.ink2, size: 14)
                        TJStat("累计盈亏",
                               overallPnl(stats) == nil ? "—" : TJFormat.signedMoney(overallPnl(stats)),
                               color: theme.pnlColor(overallPnl(stats)), size: 14)
                    }
                    Text("平均 R 只统计有系统 R 的复盘；没有成交或没有止损的交易不计为 0R。累计盈亏由服务端各策略汇总相加。")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }

        TJSec("按策略") {
            if stats.strategies.isEmpty {
                TJEmptyState(icon: "square.grid.2x2",
                             title: "还没有策略数据",
                             message: "计划关联策略模板后，这里会按策略汇总胜率和 R。")
            } else {
                TJCard {
                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        ForEach(Array(stats.strategies.enumerated()), id: \.offset) { pair in
                            if pair.offset > 0 { TJDivider() }
                            strategyRow(pair.element)
                        }
                    }
                }
            }
        }

        TJSec("按月份") {
            if stats.months.isEmpty {
                TJEmptyState(icon: "calendar",
                             title: "还没有月度数据",
                             message: "完成复盘后，这里按月汇总。")
            } else {
                TJCard {
                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        ForEach(Array(stats.months.enumerated()), id: \.offset) { pair in
                            if pair.offset > 0 { TJDivider() }
                            monthRow(pair.element)
                        }
                    }
                }
            }
        }

        TJSec("按标的") {
            if stats.symbols.isEmpty {
                TJEmptyState(icon: "chart.line.uptrend.xyaxis",
                             title: "还没有标的统计",
                             message: "同一只票做多次之后，这里能看出你在它身上到底赚不赚钱。")
            } else {
                TJCard {
                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        ForEach(Array(stats.symbols.enumerated()), id: \.offset) { pair in
                            if pair.offset > 0 { TJDivider() }
                            symbolRow(pair.element)
                        }
                    }
                }
            }
        }

        TJSec("偏差标签频次") {
            if stats.topTags.isEmpty {
                TJEmptyState(icon: "tag",
                             title: "还没有偏差标签",
                             message: "复盘时勾选偏差，这里会统计你最常犯的错。")
            } else {
                TJCard {
                    VStack(alignment: .leading, spacing: TJSpace.sm + 2) {
                        ForEach(Array(stats.topTags.enumerated()), id: \.offset) { pair in
                            tagRow(pair.element, maxCount: stats.topTags.first?.count ?? 1)
                        }
                    }
                }
            }
        }

        TJSec("是否按计划") {
            if stats.follow.isEmpty {
                TJEmptyState(icon: "checkmark.seal",
                             title: "还没有对照数据",
                             message: "复盘时选择「是否按计划」，这里会对比两种情况的胜率。")
            } else {
                TJCard {
                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        ForEach(Array(stats.follow.enumerated()), id: \.offset) { pair in
                            if pair.offset > 0 { TJDivider() }
                            followRow(pair.element)
                        }
                    }
                }
            }
        }

        TJSec("复盘列表", subtitle: "\(reviews.count) 条") {
            if reviews.isEmpty {
                TJEmptyState(icon: "text.book.closed",
                             title: "还没有复盘记录",
                             message: "平仓后写下执行偏差和教训，下次立项才有参照。")
            } else {
                TJCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(reviews.enumerated()), id: \.element.id) { pair in
                            NavigationLink(destination: PlanDetailView(planID: pair.element.planID)
                                .environmentObject(session)) {
                                reviewRow(pair.element)
                            }
                            .buttonStyle(PlainButtonStyle())
                            .hapticTap()
                            if pair.offset != reviews.count - 1 {
                                TJDivider().padding(.leading, TJSpace.lg)
                            }
                        }
                    }
                }
            }
        }
    }

    private func strategyRow(_ stat: StrategyStat) -> some View {
        return VStack(alignment: .leading, spacing: TJSpace.xs + 1) {
            HStack(alignment: .firstTextBaseline, spacing: TJSpace.sm) {
                Text(stat.strategyName.isEmpty ? "未分类" : stat.strategyName)
                    .font(TJType.subheadMedium())
                    .foregroundColor(theme.ink)
                if !stat.kind.isEmpty {
                    TJPill(stat.kindLabel, tint: theme.ink2)
                }
                Spacer(minLength: 4)
                TJNum(TJFormat.r(stat.avgR), size: 13, weight: .medium,
                      color: theme.pnlColor(stat.avgR))
            }
            HStack(spacing: TJSpace.sm) {
                Text("\(stat.reviewed) 复盘")
                Text("\(stat.wins) 胜")
                Text(stat.reviewed == 0 ? "胜率 —" : "胜率 \(TJFormat.pct(stat.winRate))")
                Spacer(minLength: 0)
                if stat.hasProfitFactor {
                    Text("盈亏比 \(String(format: "%.2f", stat.profitFactor))")
                }
            }
            .font(TJType.number(11, weight: .regular))
            .foregroundColor(theme.ink3)
        }
    }

    private func monthRow(_ stat: MonthStat) -> some View {
        return HStack(alignment: .firstTextBaseline, spacing: TJSpace.sm) {
            Text(stat.month)
                .font(TJType.number(13, weight: .medium))
                .foregroundColor(theme.ink)
            Text(stat.reviewed == 0
                 ? "\(stat.reviewed) 复盘 · 胜率 —"
                 : "\(stat.reviewed) 复盘 · 胜率 \(TJFormat.pct(stat.winRate))")
                .font(TJType.number(11, weight: .regular))
                .foregroundColor(theme.ink3)
            Spacer(minLength: 4)
            TJNum(TJFormat.r(stat.avgR), size: 12, weight: .medium,
                  color: theme.pnlColor(stat.avgR))
            TJNum(TJFormat.signedMoney(stat.sumPnL), size: 12, weight: .medium,
                  color: theme.pnlColor(stat.sumPnL))
        }
    }

    private func symbolRow(_ stat: SymbolStat) -> some View {
        return HStack(alignment: .firstTextBaseline, spacing: TJSpace.sm) {
            Text(stat.symbol)
                .font(TJType.number(13, weight: .medium))
                .foregroundColor(theme.ink)
            Text(stat.name)
                .font(TJType.subhead())
                .foregroundColor(theme.ink2)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(stat.reviewed == 0
                 ? "\(stat.reviewed) 次 · 胜率 —"
                 : "\(stat.reviewed) 次 · \(TJFormat.pct(stat.winRate))")
                .font(TJType.number(11, weight: .regular))
                .foregroundColor(theme.ink3)
            TJNum(TJFormat.signedMoney(stat.sumPnL), size: 12, weight: .medium,
                  color: theme.pnlColor(stat.sumPnL))
        }
    }

    private func tagRow(_ tag: TagCount, maxCount: Int) -> some View {
        return HStack(alignment: .center, spacing: TJSpace.sm) {
            Text(tag.tag)
                .font(TJType.subhead())
                .foregroundColor(theme.ink)
            GeometryReader { proxy in
                let ratio = maxCount > 0 ? CGFloat(tag.count) / CGFloat(maxCount) : CGFloat(0)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(theme.up.opacity(0.08))
                    Capsule()
                        .fill(theme.up.opacity(0.35))
                        .frame(width: max(proxy.size.width * ratio, 4))
                }
            }
            .frame(height: 8)
            TJNum("\(tag.count)", size: 12, weight: .medium, color: theme.ink2)
                .frame(width: 28, alignment: .trailing)
        }
    }

    private func followRow(_ stat: FollowStat) -> some View {
        return HStack(alignment: .firstTextBaseline, spacing: TJSpace.sm) {
            Text(stat.label)
                .font(TJType.subheadMedium())
                .foregroundColor(theme.ink)
            Text(stat.reviewed == 0
                 ? "\(stat.reviewed) 复盘 · 胜率 —"
                 : "\(stat.reviewed) 复盘 · 胜率 \(TJFormat.pct(stat.winRate))")
                .font(TJType.number(11, weight: .regular))
                .foregroundColor(theme.ink3)
            Spacer(minLength: 4)
            TJNum(TJFormat.r(stat.avgR), size: 12, weight: .medium,
                  color: theme.pnlColor(stat.avgR))
        }
    }

    private func reviewRow(_ row: ReviewRow) -> some View {
        return VStack(alignment: .leading, spacing: TJSpace.xs + 1) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(row.name)
                    .font(TJType.bodyMedium())
                    .foregroundColor(theme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(2)
                Text(row.symbol)
                    .font(TJType.number(12, weight: .medium))
                    .foregroundColor(theme.ink3)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Text(row.resultLabel)
                    .font(TJType.captionMedium())
                    .foregroundColor(theme.resultColor(row.result))
            }
            HStack(spacing: TJSpace.sm) {
                Text(TJFormat.day(row.reviewedAt))
                    .font(TJType.number(11, weight: .regular))
                    .foregroundColor(theme.ink3)
                Text(row.followedLabel)
                    .font(TJType.caption())
                    .foregroundColor(theme.ink3)
                Spacer(minLength: 0)
                if let pnl = row.pnl {
                    TJNum(TJFormat.signedMoney(pnl), size: 12, weight: .medium,
                          color: theme.pnlColor(pnl))
                }
            }
            if !row.lesson.isEmpty {
                Text(row.lesson)
                    .font(TJType.serifSmall())
                    .foregroundColor(theme.ink2)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, TJSpace.lg)
        .padding(.vertical, TJSpace.md)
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
