import SwiftUI

/// 单标的时间线：点一只票看它的一生（关注 → 计划 → 成交 → 平仓 → 复盘）。
/// 数据来自 `GET /api/v1/symbols/{code}/timeline?market=`；服务端未上线时
/// 显示「暂不可用」而不是崩溃，符合新端点 404 的降级规则。
struct TimelineView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    var symbol: String
    var market: String
    var name: String = ""

    @State private var timeline: SymbolTimeline?
    @State private var state: LoadState = .loading
    @State private var unavailable = false

    private var title: String {
        if let timeline = timeline {
            return timeline.displayName
        }
        return name.isEmpty ? symbol : name
    }

    var body: some View {
        TJPage {
            switch state {
            case .loading:
                TJLoading(count: 3, height: 120)
            case .failed(let message):
                if unavailable {
                    TJEmptyState(icon: "clock.arrow.circlepath",
                                 title: "时间线暂不可用",
                                 message: "当前服务端版本还没有提供单标的时间线接口，升级服务端后这里会自动出现。",
                                 actionTitle: "重试",
                                 action: { reload() })
                } else {
                    TJErrorState(message: message, retry: {
                        reload()
                    })
                }
            case .loaded:
                if let timeline = timeline {
                    loadedBody(timeline)
                }
            }
        }
        .navigationBarTitle(title, displayMode: .inline)
        .background(theme.ground.ignoresSafeArea())
        .refreshable {
            await load()
        }
        .onAppear {
            if timeline == nil && !unavailable {
                reload()
            }
        }
    }

    @ViewBuilder
    private func loadedBody(_ timeline: SymbolTimeline) -> some View {
        if name.isEmpty && !timeline.name.isEmpty {
            EmptyView()
        }

        TJBlock {
            headerCard(timeline)
        }

        if let position = timeline.position {
            TJSec("当前持仓") {
                positionCard(position)
            }
        }

        TJSec("汇总") {
            summaryCard(timeline.summary)
        }

        let groups = groupedEvents(timeline.events)
        if groups.isEmpty {
            TJEmptyState(icon: "clock.arrow.circlepath",
                         title: "还没有事件",
                         message: "关注、立项、成交、平仓和复盘都会按时间记录在这里。")
        } else {
            TJSec("事件", subtitle: "\(timeline.events.count) 条") {
                VStack(alignment: .leading, spacing: TJSpace.md) {
                    ForEach(Array(groups.enumerated()), id: \.offset) { pair in
                        dayGroup(pair.element)
                    }
                }
            }
        }
    }

    private func headerCard(_ timeline: SymbolTimeline) -> some View {
        return TJCard {
            VStack(alignment: .leading, spacing: TJSpace.sm) {
                HStack(alignment: .firstTextBaseline, spacing: TJSpace.sm) {
                    Text(timeline.displayName)
                        .font(TJType.title())
                        .foregroundColor(theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(2)
                    Text(timeline.symbol)
                        .font(TJType.number(14, weight: .semibold))
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    if timeline.dayTrade {
                        TJPill("T+0", tint: theme.accent)
                    } else if !timeline.market.isEmpty {
                        TJPill(Market(rawValue: timeline.market)?.label ?? timeline.market,
                               tint: theme.ink2)
                    }
                }
                if timeline.dayTrade && !timeline.dayTradeReason.isEmpty {
                    Text(timeline.dayTradeReason)
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func positionCard(_ position: TimelinePosition) -> some View {
        return TJCard {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                HStack(alignment: .top, spacing: TJSpace.sm) {
                    TJStat("数量", TJFormat.qty(position.qty), color: theme.ink, size: 14)
                    TJStat("成本", TJFormat.price(position.avgCost), color: theme.ink, size: 14)
                    TJStat("现价", TJFormat.price(position.last), color: theme.ink, size: 14)
                }
                HStack(alignment: .top, spacing: TJSpace.sm) {
                    TJStat("浮动盈亏", TJFormat.signedMoney(position.pnl),
                           color: theme.pnlColor(position.pnl), size: 14)
                    TJStat("涨跌", TJFormat.signedPct(position.pnlPct),
                           color: theme.pnlColor(position.pnlPct), size: 14)
                    TJStat("占比", TJFormat.pct(position.weight), color: theme.ink2, size: 14)
                }
            }
        }
    }

    private func summaryCard(_ summary: TimelineSummary) -> some View {
        return TJCard {
            VStack(alignment: .leading, spacing: TJSpace.md) {
                HStack(alignment: .top, spacing: TJSpace.sm) {
                    TJStat("关注", "\(summary.watchCount)", color: theme.ink, size: 15)
                    TJStat("计划", "\(summary.planCount)", color: theme.ink, size: 15)
                    TJStat("平仓", "\(summary.closedCount)", color: theme.ink, size: 15)
                    TJStat("成交", "\(summary.tradeCount)", color: theme.ink, size: 15)
                }
                TJDivider()
                HStack(alignment: .top, spacing: TJSpace.sm) {
                    TJStat("已实现", TJFormat.signedMoney(summary.realized),
                           color: theme.pnlColor(summary.realized), size: 14)
                    TJStat("未实现", TJFormat.signedMoney(summary.unrealized),
                           color: theme.pnlColor(summary.unrealized), size: 14)
                    TJStat("盈 / 亏", "\(summary.winCount) / \(summary.lossCount)",
                           color: theme.ink2, size: 14)
                }
            }
        }
    }

    private struct DayGroup {
        var day: String
        var events: [TimelineEvent]
    }

    private func groupedEvents(_ events: [TimelineEvent]) -> [DayGroup] {
        let sorted = events.sorted { lhs, rhs in
            if lhs.at != rhs.at { return lhs.at > rhs.at }
            return lhs.eventID > rhs.eventID
        }
        var groups: [DayGroup] = []
        for event in sorted {
            let day = TJFormat.day(event.at)
            if let index = groups.firstIndex(where: { $0.day == day }) {
                groups[index].events.append(event)
            } else {
                groups.append(DayGroup(day: day, events: [event]))
            }
        }
        return groups
    }

    private func dayGroup(_ group: DayGroup) -> some View {
        return VStack(alignment: .leading, spacing: TJSpace.sm) {
            Text(group.day)
                .font(TJType.number(11, weight: .medium))
                .foregroundColor(theme.ink3)
                .padding(.horizontal, 2)
            TJCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(group.events.enumerated()), id: \.element.id) { pair in
                        eventRow(pair.element)
                        if pair.offset != group.events.count - 1 {
                            TJDivider().padding(.leading, TJSpace.lg)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func eventRow(_ event: TimelineEvent) -> some View {
        if let target = timelineTarget(event) {
            NavigationLink(destination: target) {
                eventContent(event)
            }
            .buttonStyle(PlainButtonStyle())
            .hapticTap()
        } else {
            eventContent(event)
        }
    }

    private func eventContent(_ event: TimelineEvent) -> some View {
        return HStack(alignment: .top, spacing: TJSpace.md) {
            ZStack {
                Circle()
                    .fill(kindColor(event.kind).opacity(0.14))
                    .frame(width: 28, height: 28)
                Image(systemName: kindIcon(event.kind))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(kindColor(event.kind))
            }
            VStack(alignment: .leading, spacing: TJSpace.xs) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(event.kindLabel)
                        .font(TJType.captionMedium())
                        .foregroundColor(kindColor(event.kind))
                    Text(event.title)
                        .font(TJType.bodyMedium())
                        .foregroundColor(theme.ink)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Text(timeText(event.at))
                        .font(TJType.number(10, weight: .regular))
                        .foregroundColor(theme.ink3)
                }
                if !event.detail.isEmpty {
                    Text(event.detail)
                        .font(TJType.serifSmall())
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, TJSpace.lg)
        .padding(.vertical, TJSpace.md)
        .contentShape(Rectangle())
    }

    private func kindColor(_ kind: String) -> Color {
        switch kind {
        case "watch": return theme.accent
        case "plan": return theme.ink2
        case "fill": return theme.ink
        case "close": return theme.up
        case "review": return theme.down
        default: return theme.ink3
        }
    }

    private func kindIcon(_ kind: String) -> String {
        switch kind {
        case "watch": return "eye"
        case "plan": return "list.bullet.rectangle"
        case "fill": return "arrow.left.arrow.right"
        case "close": return "flag.checkered"
        case "review": return "text.book.closed"
        default: return "circle"
        }
    }

    private func timeText(_ at: String) -> String {
        let trimmed = at.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count >= 16 {
            return String(trimmed.dropFirst(11).prefix(5))
        }
        return ""
    }

    private func timelineTarget(_ event: TimelineEvent) -> AnyView? {
        if event.eventID <= 0 { return nil }
        switch event.kind {
        case "plan", "close", "review":
            return AnyView(PlanDetailView(planID: event.eventID).environmentObject(session))
        case "watch":
            return AnyView(WatchDetailView(watchID: event.eventID).environmentObject(session))
        default:
            return nil
        }
    }

    private func reload() {
        unavailable = false
        state = .loading
        Task {
            await load()
        }
    }

    private func load() async {
        do {
            let loaded = try await session.api.symbolTimeline(symbol: symbol, market: market)
            await MainActor.run {
                timeline = loaded
                unavailable = false
                state = .loaded
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            var isMissing = false
            if let apiError = error as? APIError, apiError.isUnavailable {
                isMissing = true
            }
            await MainActor.run {
                unavailable = isMissing
                state = .failed(message)
            }
        }
    }
}
