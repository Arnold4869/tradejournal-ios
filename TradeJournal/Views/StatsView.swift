import SwiftUI

/// Statistics. Every R shown here is the SYSTEM R from `/stats` (`AvgR`), never
/// a review's hand-typed note.
struct StatsView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    @State private var stats: Stats?
    @State private var state: LoadState = .loading

    /// 1.20.0：统计不再是底部 Tab 的根视图，改成从「设置」页 push 进来的页面。
    /// 作为 push 目标时外面已经有一层 `NavigationView`（SettingsView:41），
    /// 这里再包一层会把返回按钮吞掉，所以 push 时传 `false` 只出内容。
    /// 默认 `true`，根视图语义不变（万一以后又挂回 Tab）。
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

    /// 页面本体（不含导航容器），根视图与 push 目标共用。
    private var statsPage: some View {
        PageScroll {
            switch state {
            case .loading:
                LoadingCards(count: 3, height: 120)
            case .failed(let message):
                ErrorBanner(message: message, retry: {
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

    @ViewBuilder
    private func loadedBody(_ stats: Stats) -> some View {
        TJSectionGroup {
            FloatingCard {
                VStack(alignment: .leading, spacing: 14) {
                    CardTitle("总览")
                    HStack(alignment: .top, spacing: 8) {
                        MetricCell("已复盘", "\(stats.totalReview)", color: theme.ink, size: 22)
                        MetricCell("胜率", TJFormat.pct(stats.overallWin), color: theme.ink, size: 22)
                        MetricCell("平均R", TJFormat.r(stats.overallAvgR),
                                   color: theme.pnlColor(stats.overallAvgR), size: 22)
                    }
                    Hairline()
                    HStack(alignment: .top, spacing: 8) {
                        MetricCell("计划", "\(stats.totalPlans)", size: 15)
                        MetricCell("成交", "\(stats.totalTrades)", size: 15)
                        MetricCell("未结束", "\(stats.totalOpen)", size: 15)
                    }
                    Text("平均 R 只统计有系统 R 的复盘；没有成交或没有止损的交易不计为 0R。")
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }

        TJSection(SectionHeader(1, "按策略")) {
            if stats.strategies.isEmpty {
                EmptyStateView(icon: "square.grid.2x2",
                               title: "还没有策略数据",
                               message: "计划关联策略模板后，这里会按策略汇总胜率和 R。")
            } else {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(stats.strategies.enumerated()), id: \.offset) { pair in
                            if pair.offset > 0 {
                                Hairline()
                            }
                            strategyRow(pair.element)
                        }
                    }
                }
            }
        }

        TJSection(SectionHeader(2, "按月份")) {
            if stats.months.isEmpty {
                EmptyStateView(icon: "calendar",
                               title: "还没有月度数据",
                               message: "完成复盘后，这里按月汇总。")
            } else {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(stats.months.enumerated()), id: \.offset) { pair in
                            if pair.offset > 0 {
                                Hairline()
                            }
                            monthRow(pair.element)
                        }
                    }
                }
            }
        }

        TJSection(SectionHeader(3, "按标的")) {
            if stats.symbols.isEmpty {
                EmptyStateView(icon: "chart.line.uptrend.xyaxis",
                               title: "还没有标的统计",
                               message: "同一只票做多次之后，这里能看出你在它身上到底赚不赚钱。")
            } else {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(stats.symbols.enumerated()), id: \.offset) { pair in
                            if pair.offset > 0 {
                                Hairline()
                            }
                            symbolRow(pair.element)
                        }
                    }
                }
            }
        }

        TJSection(SectionHeader(4, "偏差标签频次")) {
            if stats.topTags.isEmpty {
                EmptyStateView(icon: "tag",
                               title: "还没有偏差标签",
                               message: "复盘时勾选偏差，这里会统计你最常犯的错。")
            } else {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(stats.topTags.enumerated()), id: \.offset) { pair in
                            tagRow(pair.element)
                        }
                    }
                }
            }
        }

        TJSection(SectionHeader(5, "是否按计划")) {
            if stats.follow.isEmpty {
                EmptyStateView(icon: "checkmark.seal",
                               title: "还没有对照数据",
                               message: "复盘时选择「是否按计划」，这里会对比两种情况的胜率。")
            } else {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(stats.follow.enumerated()), id: \.offset) { pair in
                            if pair.offset > 0 {
                                Hairline()
                            }
                            followRow(pair.element)
                        }
                    }
                }
            }
        }
    }

    private func strategyRow(_ stat: StrategyStat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(stat.strategyName.isEmpty ? "未分类" : stat.strategyName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(theme.ink)
                if !stat.kind.isEmpty {
                    Pill(stat.kindLabel, tint: theme.ink2)
                }
                Spacer(minLength: 4)
                NumText(TJFormat.r(stat.avgR), size: 13, weight: .medium,
                        color: theme.pnlColor(stat.avgR))
            }
            HStack(spacing: 10) {
                Text("\(stat.reviewed) 复盘")
                Text("\(stat.wins) 胜")
                Text("胜率 \(TJFormat.pct(stat.winRate))")
                Spacer(minLength: 0)
                if stat.hasProfitFactor {
                    Text("盈亏比 \(String(format: "%.2f", stat.profitFactor))")
                }
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundColor(theme.ink3)
        }
    }

    private func monthRow(_ stat: MonthStat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(stat.month)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundColor(theme.ink)
            Text("\(stat.reviewed) 复盘 · 胜率 \(TJFormat.pct(stat.winRate))")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(theme.ink3)
            Spacer(minLength: 4)
            NumText(TJFormat.r(stat.avgR), size: 12, color: theme.pnlColor(stat.avgR))
            NumText(TJFormat.signedMoney(stat.sumPnL), size: 12,
                    color: theme.pnlColor(stat.sumPnL))
        }
    }

    private func symbolRow(_ stat: SymbolStat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(stat.symbol)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundColor(theme.ink)
            Text(stat.name)
                .font(.system(size: 12))
                .foregroundColor(theme.ink2)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text("\(stat.reviewed) 次 · \(TJFormat.pct(stat.winRate))")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(theme.ink3)
            NumText(TJFormat.signedMoney(stat.sumPnL), size: 12,
                    color: theme.pnlColor(stat.sumPnL))
        }
    }

    private func tagRow(_ tag: TagCount) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(tag.tag)
                .font(.system(size: 12))
                .foregroundColor(theme.ink)
            GeometryReader { proxy in
                let maxCount = stats?.topTags.first?.count ?? 1
                let ratio = maxCount > 0 ? CGFloat(tag.count) / CGFloat(maxCount) : 0
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(theme.up.opacity(0.08))
                    Capsule()
                        .fill(theme.up.opacity(0.35))
                        .frame(width: max(proxy.size.width * ratio, 4))
                }
            }
            .frame(height: 8)
            NumText("\(tag.count)", size: 12, weight: .medium, color: theme.ink2)
                .frame(width: 28, alignment: .trailing)
        }
    }

    private func followRow(_ stat: FollowStat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(stat.label)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(theme.ink)
            Text("\(stat.reviewed) 复盘 · 胜率 \(TJFormat.pct(stat.winRate))")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(theme.ink3)
            Spacer(minLength: 4)
            NumText(TJFormat.r(stat.avgR), size: 12, color: theme.pnlColor(stat.avgR))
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
            let loaded = try await session.api.stats()
            await MainActor.run {
                stats = loaded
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
