import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var router: TabRouter
    @Environment(\.theme) private var theme

    @State private var dashboard: Dashboard?
    @State private var reviews: [ReviewRow] = []
    @State private var state: LoadState = .loading

    var body: some View {
        NavigationView {
            PageScroll {
                switch state {
                case .loading:
                    LoadingCards(count: 3, height: 110)
                case .failed(let message):
                    ErrorBanner(message: message, retry: {
                        reload()
                    })
                case .loaded:
                    if let dashboard = dashboard {
                        loadedBody(dashboard)
                    }
                }
            }
            .navigationBarTitle("交易日志", displayMode: .large)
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

    @ViewBuilder
    private func loadedBody(_ dashboard: Dashboard) -> some View {
        TJSectionGroup {
            MonthKPI(count: dashboard.monthCount,
                     wins: dashboard.monthWins,
                     winRate: dashboard.monthWinRate,
                     avgR: dashboard.monthAvgR,
                     pnl: dashboard.monthPnL)
        }

        if dashboard.pendingCount > 0 {
            TJSectionGroup {
                pendingCard(dashboard)
            }
        }

        // 1.21.0：节标题从「持仓中」改成「计划在建仓」。底部 Tab 叫「持仓」
        // （= 实仓账户，老板拍板的名字，不能动），首页这一节指的是进行中的
        // 计划——两处同名不同义，点进去完全不是一回事。Tab 名不动，改节标题。
        TJSection(SectionHeader(1, "计划在建仓", subtitle: "\(dashboard.positionCount) 笔在建仓")) {
            if dashboard.activePlans.isEmpty {
                EmptyStateView(icon: "tray",
                               title: "还没有进行中的计划",
                               message: "立项后在这里跟进进场、加减仓和平仓。",
                               actionTitle: "去计划列表",
                               action: {
                                   Haptics.tap()
                                   router.selected = .plans
                               })
            } else {
                ForEach(dashboard.activePlans) { plan in
                    NavigationLink(destination: PlanDetailView(planID: plan.id)) {
                        PlanRow(plan: plan)
                    }
                    .buttonStyle(PlainButtonStyle())
                    .hapticTap()
                }
            }
        }

        TJSection(SectionHeader(2, "关注中", subtitle: "\(dashboard.openWatch) 只在等触发条件")) {
            if dashboard.watchTodos.isEmpty {
                EmptyStateView(icon: "eye",
                               title: "没有在关注的标的",
                               message: "把想等的机会记下来，到点再决定要不要立项。",
                               actionTitle: "去关注",
                               action: {
                                   Haptics.tap()
                                   router.selected = .watches
                               })
            } else {
                ForEach(sortedWatches(dashboard.watchTodos)) { watch in
                    NavigationLink(destination: WatchDetailView(watchID: watch.id)) {
                        WatchRow(watch: watch)
                    }
                    .buttonStyle(PlainButtonStyle())
                    .hapticTap()
                }
            }
        }

        TJSection(SectionHeader(3, "最近复盘", subtitle: "\(dashboard.monthCount) 笔本月已实现")) {
            if reviews.isEmpty {
                EmptyStateView(icon: "text.book.closed",
                               title: "还没有复盘记录",
                               message: "平仓后写下执行偏差和教训，下次立项才有参照。",
                               actionTitle: "去写复盘",
                               action: {
                                   Haptics.tap()
                                   router.selected = .plans
                               })
            } else {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(reviews.prefix(3).enumerated()), id: \.offset) { pair in
                            if pair.offset > 0 {
                                Hairline()
                            }
                            ReviewSummaryRow(row: pair.element)
                        }
                    }
                }
            }
        }
    }

    private func pendingCard(_ dashboard: Dashboard) -> some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(theme.up)
                        .frame(width: 7, height: 7)
                    Text("有 \(dashboard.pendingCount) 笔已平仓待复盘")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(theme.ink)
                    Spacer(minLength: 0)
                }
                Text("趁记忆还清楚，把当时的判断和实际执行写下来。")
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink2)
                Button(action: {
                    Haptics.tap()
                    router.selected = .plans
                }) {
                    Text("去复盘")
                }
                .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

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
            async let dashboardTask = session.api.dashboard()
            async let reviewsTask = session.api.reviews(limit: 3)
            let loadedDashboard = try await dashboardTask
            let loadedReviews = try await reviewsTask
            await MainActor.run {
                dashboard = loadedDashboard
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

// MARK: - Rows

struct PlanRow: View {
    @Environment(\.theme) private var theme

    var plan: Plan

    var body: some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // 1.15.0：老板要放大的是「标的名」（中国银行），不是代码（601988），
                    // 只把字号与字重反过来：名称 19 bold 成为主信息，代码 15 semibold
                    // 退回次要。两者恒色、不跟涨跌变色（1.14.0 定的），
                    // 层次靠字号/字重/颜色。
                    //
                    // 1.19.0：老板要求「名在前、码在后」（「列表页跟详情页那个标的
                    // 名跟它的代码位置反一下……现在它俩的样式不用动，就照现在样式」）。
                    // 所以这里**只调顺序**，字号/字重/颜色/layoutPriority 一个字没动。
                    // 代码加 `fixedSize(horizontal:)`：名称在前时，挤的时候先截名称
                    // （lineLimit(1) + .tail 不变），代码被挤出去会很难看。
                    Text(plan.name)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(2)
                    Text(plan.symbol)
                        .font(.system(size: 15, weight: .semibold, design: .monospaced))
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                    // 1.19.0：T+0 标注。老板「如果是 T 加 0 的话，标注上
                    // T 加 0」。只在 true 时出现，false 不占位。
                    // 1.21.0：改读 isDayTrade —— 服务端字段缺失时用本地兜底，
                    // 避免「缺字段 = 默默不显示」；换紧凑版 T0Tag，列表行
                    // 不再挤名称（P1-3）。
                    if plan.isDayTrade {
                        T0Tag()
                    }
                    Spacer(minLength: 4)
                    // Live price sits with the symbol, above the plan's own
                    // numbers, so 实时价 and 加权成本 are never mistaken for
                    // each other.
                    QuoteLine(plan.quote, label: "", size: 13)
                    StatusPill(status: plan.status)
                }

                HStack(alignment: .top, spacing: 8) {
                    MetricCell("加权成本",
                               plan.pnl.hasTrades ? TJFormat.price(plan.pnl.avgCost) : "—")
                    MetricCell("已实现",
                               plan.pnl.hasTrades ? TJFormat.signedMoney(plan.pnl.realized) : "—",
                               color: plan.pnl.hasTrades ? theme.pnlColor(plan.pnl.realized) : theme.ink3)
                    MetricCell("R",
                               plan.pnl.hasR ? TJFormat.r(plan.pnl.rMultiple) : "—",
                               color: plan.pnl.hasR ? theme.pnlColor(plan.pnl.rMultiple) : theme.ink3)
                }

                // 日 K 缩略图：列表里一眼看出最近是走强还是走弱，
                // 不用点进详情。取不到时这块留白，行高不变。
                // 1.21.0：32→20pt 压行高（P1-1），只压矮不删。
                KLineMini(symbol: plan.symbol, market: plan.market, height: 20)

                HStack(spacing: 6) {
                    // 1.19.0：老板「因为默认都是做多的，没必要把做多给它标上」。
                    // 方向这一项连同它后面那个分隔符「·」整个包进条件里——
                    // 只删文字、留着分隔符会得到「· 日线」这种两个点开头的行。
                    // 做空照常显示。
                    if plan.direction == "short" {
                        Text(plan.directionLabel)
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)
                        Text("·")
                            .foregroundColor(theme.ink3)
                    }
                    Text(plan.timeframe.isEmpty ? "—" : plan.timeframe)
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink3)
                    Text("·")
                        .foregroundColor(theme.ink3)
                    Text(plan.strategyName.isEmpty ? "无策略" : plan.strategyName)
                        .font(.system(size: 11))
                        .foregroundColor(theme.ink3)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if !plan.planSnapshot.isEmpty {
                        Text("已冻结")
                            .font(.system(size: 10))
                            .foregroundColor(theme.ink3)
                    }
                }
            }
            // 1.19.0：整张卡片（含缩略图那一块）都算命中区。
            //
            // 为什么 1.18.0 的 `.allowsHitTesting(false)` 不够：那只关掉了
            // 缩略图自己的命中，`NavigationLink` 的命中区仍然只由「有内容的
            // 子视图」拼出来——缩略图关掉命中后留下的是一个**空洞**，点在
            // 它上面不会命中行。`contentShape` 把这个空洞填上，点图即进详情。
            // 放在 `VStack` 上而不是 `FloatingCard` 外层：卡片自带 16pt
            // padding，命中区跟内容走就够了，不必把边距也算进去。
            .contentShape(Rectangle())
        }
    }
}

struct WatchRow: View {
    @Environment(\.theme) private var theme

    var watch: Watch

    var body: some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // 同计划行：名称 19 bold 是主信息，代码 15 semibold 次要，恒色。
                    // 1.19.0：顺序改成「名在前、码在后」（样式不变），代码加
                    // `fixedSize` 保证它总被完整显示。见 PlanRow 的注释。
                    Text(watch.name)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(theme.ink)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(2)
                    Text(watch.symbol)
                        .font(.system(size: 15, weight: .semibold, design: .monospaced))
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(1)
                    // 1.19.0：T+0 标注，同 PlanRow；只在 true 时出现。
                    // 1.21.0：改读 isDayTrade（同 PlanRow）；紧凑版 T0Tag（P1-3）。
                    if watch.isDayTrade {
                        T0Tag()
                    }
                    Spacer(minLength: 4)
                    QuoteLine(watch.quote, label: "", size: 13)
                    // 1.19.0：老板「高这个有点容易混淆。应该是关注度高，你可以用
                    // 那个关注度可以用那个星星表示，五角星表示，关注度高用三星，
                    // 低的话用一星」——「高/中/低」文字 pill 换成星星。
                    //
                    // `priority` 是服务端的 1/2/3（0 = 未设）。解析不出来时
                    // **不渲染**：fallback 成 1 星等于编造一个「低关注」。
                    if let level = PriorityLevel(rawValue: watch.priority) {
                        StarRating(level: level)
                    }
                }
                if !watch.triggerCondition.isEmpty {
                    Text(watch.triggerCondition)
                        .font(.system(size: 13))
                        .foregroundColor(theme.ink)
                        .lineLimit(2)
                }
                // 缩略图放在触发条件下面、区间上面：先看「我要等什么」，
                // 再看「现在离它多远」，最后才是记账式的天数。
                // 1.21.0：32→20pt 压行高（P1-1），只压矮不删。
                KLineMini(symbol: watch.symbol, market: watch.market, height: 20)
                // 1.21.0（P1-4）：原来 SignalTag 单独一行 + 区间/观察天数一行，
                // 都是 11pt 灰字，占两行；合并成一行
                // 「区间 4.08–4.20 · 观察 12 天 · 距触发 -2.1%」。
                // 文案口径不变（signal.text 是服务端算的，App 不自己算），
                // 只改排版。到位（in_range）仍用实心胶囊，但放**行首**——
                // 扫列表时最先看到；below/above 灰字接在最后。
                HStack(spacing: 6) {
                    if let signal = watch.signal,
                       signal.isDisplayable, signal.state != "no_range", signal.isInRange {
                        Pill(signal.text, tint: theme.up, filled: true)
                    }
                    Text("区间 \(watch.rangeText)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(theme.ink3)
                        .lineLimit(1)
                    Text("·")
                        .foregroundColor(theme.ink3)
                    Text("观察 \(watch.watchingDays) 天")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(theme.ink3)
                        .lineLimit(1)
                    if let signal = watch.signal,
                       signal.isDisplayable, signal.state != "no_range", !signal.isInRange {
                        Text("·")
                            .foregroundColor(theme.ink3)
                        Text(signal.text)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(theme.ink3)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            // 1.19.0：同 PlanRow——整张卡片都是命中区，点缩略图也能进详情。
            .contentShape(Rectangle())
        }
    }

}

struct ReviewSummaryRow: View {
    @Environment(\.theme) private var theme

    var row: ReviewRow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // 复盘行比计划/关注行低一档（名称 16 / 代码 13），它本身就是二级信息。
                // 层次仍是「名称主、代码次」，与列表其它行同一套规则。
                // 1.19.0：顺序改成「名在前、码在后」，样式不变（代码加 fixedSize）。
                Text(row.name)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(theme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(2)
                Text(row.symbol)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundColor(theme.ink2)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                Spacer(minLength: 4)
                Text(row.resultLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(theme.resultColor(row.result))
            }
            HStack(spacing: 8) {
                Text(TJFormat.day(row.reviewedAt))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(theme.ink3)
                Text(row.followedLabel)
                    .font(.system(size: 11))
                    .foregroundColor(theme.ink3)
                Spacer(minLength: 0)
                if let pnl = row.pnl {
                    Text(TJFormat.signedMoney(pnl))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(theme.pnlColor(pnl))
                }
            }
            if !row.lesson.isEmpty {
                Text(row.lesson)
                    .font(.system(size: 12, design: .serif))
                    .foregroundColor(theme.ink2)
                    .lineLimit(2)
            }
        }
    }
}

/// 「现价相对观察区间」的标签。
///
/// 三个状态三种样子：
///   - `in_range`：胶囊 + 强调色（`theme.up`），一眼看到「这只可以动手了」；
///   - `below` / `above`：中性灰小字，只是参考信息；
///   - `no_range`：1.20.0 起不渲染——「未设区间」这类占位在详情页和
///     列表页都不再显示（老板：「点开进入详情里，不要在上边有那行
///     "未设区间"」），区间没填不需要提醒。
///
/// 值全部来自服务端的 `signal.text`。这里不做任何距离计算——两端各算一遍
/// 一定漂移，v1.12.0 的光标换算已经踩过同类的坑。
/// `no_range` 直接不渲染（见 Signal.isDisplayable）。
struct SignalTag: View {
    @Environment(\.theme) private var theme

    var signal: Signal?
    var size: CGFloat

    init(_ signal: Signal?, size: CGFloat = 11) {
        self.signal = signal
        self.size = size
    }

    var body: some View {
        // 1.20.0：`no_range`（含「未设区间」）列表页也不显示——区间没填
        // 不需要提醒，`in_range` / `below` / `above` 照常显示。
        if let signal = signal, signal.isDisplayable, signal.state != "no_range" {
            if signal.isInRange {
                // 到位了就用实心胶囊：扫列表时最容易命中视线。
                Pill(signal.text, tint: theme.up, filled: true)
            } else {
                Text(signal.text)
                    .font(.system(size: size, design: .monospaced))
                    .foregroundColor(theme.ink3)
            }
        }
    }
}
