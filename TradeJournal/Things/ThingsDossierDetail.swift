import SwiftUI

// MARK: - 三级：标的档案详情（dossiers / rounds / columns）

struct ThingsDossierDetail: View {
    let symbol: String
    @ObservedObject var store: ThingsStore

    private var api: APIClient { store.api }

    @State private var rounds: DossierRoundsResponse?
    @State private var columns: DossierColumnsResponse?
    @State private var loading = true
    @State private var errorText: String?
    @State private var showRecord = false
    @State private var showReview = false
    /// 3.4.0：`/symbols/{code}/meta`（T+0 属性）与 `/timeline`（这只票的时间线）
    /// 3.3.0 界面上完全没有，这里接进来。
    @State private var meta: SymbolMeta?
    @State private var timeline: SymbolTimeline?

    private var dossierItem: DossierListItem? {
        return store.dossiers.first(where: { $0.symbol == symbol })
    }

    private var displayName: String {
        if let columns = columns, !columns.name.isEmpty { return columns.name }
        if let item = dossierItem, !item.name.isEmpty { return item.name }
        return symbol
    }

    private var market: String {
        if let columns = columns, !columns.market.isEmpty { return columns.market }
        if let item = dossierItem, !item.market.isEmpty { return item.market }
        return "stock"
    }

    private var dayTrade: Bool {
        if let columns = columns { return columns.dayTrade }
        if let item = dossierItem { return item.dayTrade }
        return false
    }

    private var currentRound: DossierRound? {
        return rounds?.current ?? columns?.currentRound
    }

    private var currentPlanID: Int? {
        if let pid = currentRound?.planID, pid > 0 { return pid }
        if let pid = columns?.columns.thesis.planID, pid > 0 { return pid }
        return nil
    }

    private var roundSeq: Int {
        return currentRound?.seq ?? 1
    }

    var body: some View {
        ZStack {
            ThingsTheme.background.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if loading && rounds == nil && columns == nil {
                        ProgressView()
                            .padding(.top, 40)
                    } else if rounds == nil && columns == nil {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(errorText ?? "读取档案失败")
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.up)
                            Button("重试") {
                                Haptics.tap()
                                Task { await load() }
                            }
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(ThingsTheme.accent)
                        }
                        .padding(.horizontal, ThingsMetric.hPad)
                        .padding(.top, 28)
                    } else {
                        content
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("档案")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .tint(ThingsTheme.accent)
        .safeAreaInset(edge: .bottom) {
            if !(rounds == nil && columns == nil) {
                ThingsActionBar(primary: "记成交", secondary: "复盘",
                                onPrimary: { showRecord = true },
                                onSecondary: { showReview = true })
            }
        }
        .task {
            await load()
        }
        .sheet(isPresented: $showRecord) {
            ThingsRecordSheet(
                api: store.api, symbol: symbol, name: displayName,
                dossierMarket: market, dayTrade: dayTrade,
                roundSeq: roundSeq, planID: currentPlanID,
                onSaved: {
                    Task {
                        await load()
                        await store.load()
                    }
                }
            )
        }
        .sheet(isPresented: $showReview) {
            ThingsReviewSheet(
                api: store.api, symbol: symbol, name: displayName,
                dayTrade: dayTrade, roundSeq: roundSeq, planID: currentPlanID,
                onSaved: {
                    Task {
                        await load()
                        await store.load()
                    }
                }
            )
        }
    }

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(displayName)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(ThingsTheme.title)
                    ThingsMarketBadge(dayTrade: dayTrade)
                }
                Text(symbol)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
            }
            .padding(.horizontal, ThingsMetric.hPad)
            .padding(.top, 12)
            .padding(.bottom, 8)

            // 3.5.0：信息区精简。老板：「状态有点多余，方向有点多余，
            // 关注度这个有点多余，区间多余……没有设置或空的话你就不要显示。」
            // 所以这里只留：轮次、累计盈亏、平均 R，以及当前轮次的核心数字
            // （数量 / 建仓价 / 浮盈 / 止损）。每一条都判空。
            //
            // T+0 不再单独一行：它已经在标题旁边那个小标记里（`ThingsMarketBadge`
            // 在标题行，`ThingsDayTradeMark` 在列表行）。服务端 `meta` 与档案值
            // 不一致时仍以 meta 为准纠正标记——这一层逻辑保留在 `dayTrade`
            // 计算属性里，只是不再渲染一行「T+0 是/否」。
            let roundCount = dossierItem?.rounds ?? rounds?.total ?? 0
            if roundCount > 0 {
                ThingsInfoRow(label: "轮次", value: "\(roundCount) 轮")
            }
            if let pnl = dossierItem?.totalPnl, pnl.isFinite {
                ThingsInfoRow(label: "累计盈亏",
                              value: TJFormat.signedMoney(pnl),
                              valueColor: ThingsTheme.pnlColor(pnl))
            }
            if let avgR = dossierItem?.avgR, avgR.isFinite {
                ThingsInfoRow(label: "平均 R",
                              value: TJFormat.r(avgR),
                              valueColor: ThingsTheme.pnlColor(avgR))
            }

            if let round = currentRound {
                // `qty` / `notional` / `pnl` / `stop` 在服务端都可能是 null
                // （未平仓且无行情时）。nil 一律不显示——老板要的就是这个。
                if let qty = round.qty, qty > 0 {
                    ThingsInfoRow(label: "数量", value: "\(TJFormat.qty(qty)) 股")
                }
                if let qty = round.qty, let notional = round.notional, qty > 0, notional > 0 {
                    ThingsInfoRow(label: "建仓价", value: TJFormat.price(notional / qty))
                }
                if let pnl = round.pnl, pnl.isFinite {
                    ThingsInfoRow(label: "浮盈",
                                  value: TJFormat.signedMoney(pnl),
                                  valueColor: ThingsTheme.pnlColor(pnl))
                }
                if let stop = round.stop, stop > 0 {
                    ThingsInfoRow(label: "止损", value: TJFormat.price(stop))
                }
            }

            // 3.4.0：详情页带 K 线（复用 KLineChart，白底蓝线配色）。
            // 3.5.0：去掉 caption（「T+0 标的，当日可平」那类说明文字）。
            ThingsKLineBlock(api: api,
                             symbol: symbol,
                             name: displayName,
                             market: market)

            if let errorText = errorText {
                Text(errorText)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.up)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.top, 10)
            }

            if let timeline = timeline, !timeline.events.isEmpty {
                ThingsSectionTitle(title: "时间线")
                ForEach(timeline.events.prefix(12)) { event in
                    HStack(alignment: .top, spacing: ThingsMetric.gap) {
                        Circle()
                            .fill(ThingsTheme.accent)
                            .frame(width: 6, height: 6)
                            .frame(width: ThingsMetric.icon, height: ThingsMetric.icon)
                            .padding(.top, 5)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(event.title)
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.text)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("\(event.kindLabel) · \(ThingsRoundFormat.shortDate(event.at))")
                                .font(ThingsTheme.tinyFont())
                                .foregroundColor(ThingsTheme.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.vertical, 4)
                }
            }

            ThingsSectionTitle(title: "档案栏目")
            if let columns = columns {
                ThingsColumnsPanel(
                    symbol: symbol, name: displayName, market: market,
                    dayTrade: dayTrade, roundSeq: roundSeq, planID: currentPlanID,
                    columns: columns.columns, api: store.api,
                    onChanged: {
                        Task {
                            await load()
                            await store.load()
                        }
                    }
                )
            } else {
                Text(ThingsTheme.dash)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.bottom, 12)
            }

            ThingsSectionTitle(title: "轮次")
            if let rounds = rounds {
                VStack(spacing: 0) {
                    if let current = rounds.current {
                        roundRow(current, isCurrent: true)
                    }
                    ForEach(rounds.history) { round in
                        roundRow(round, isCurrent: false)
                    }
                }
                .padding(.horizontal, ThingsMetric.hPad)
            } else {
                Text(ThingsTheme.dash)
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.secondary)
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.bottom, 12)
            }
        }
    }

    private func roundRow(_ round: DossierRound, isCurrent: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(ThingsRoundFormat.two(round.seq))
                .font(ThingsTheme.numberFont(12))
                .foregroundColor(isCurrent ? ThingsTheme.accent : ThingsTheme.secondary)
                .frame(width: 26, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(ThingsRoundFormat.shortDate(round.entryAt)) → \(round.isOpen ? "持仓" : ThingsRoundFormat.shortDate(round.closeAt))")
                    .font(ThingsTheme.smallFont())
                    .foregroundColor(ThingsTheme.text)
                Text("持有 \(round.holdingDays.map { "\($0) 日" } ?? ThingsTheme.dash) · 数量 \(TJFormat.qty(round.qty))")
                    .font(ThingsTheme.tinyFont())
                    .foregroundColor(ThingsTheme.secondary)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text(TJFormat.signedMoney(round.pnl))
                    .font(ThingsTheme.numberFont(12))
                    .foregroundColor(ThingsTheme.pnlColor(round.pnl))
                Text(round.isOpen ? "持仓" : TJFormat.r(round.r))
                    .font(ThingsTheme.numberFont(11))
                    .foregroundColor(ThingsTheme.secondary)
            }
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) {
            Rectangle().fill(ThingsTheme.divider).frame(height: 1)
        }
    }

    private func load() async {
        await MainActor.run {
            loading = true
            errorText = nil
        }
        var lastError: String?
        do {
            let r = try await api.dossierRounds(symbol: symbol, page: 1, pageSize: 10)
            await MainActor.run { rounds = r }
        } catch {
            lastError = thingsErrorText(error)
        }
        do {
            let c = try await api.dossierColumns(symbol: symbol)
            await MainActor.run { columns = c }
        } catch {
            if lastError == nil { lastError = thingsErrorText(error) }
        }
        // 标的信息与时间线是「有就显示」的附加块：失败不改变页面主状态。
        do {
            let m = try await api.symbolMeta(symbol: symbol, market: ThingsMarket.normal(market))
            await MainActor.run { meta = m }
        } catch {
            await MainActor.run { meta = nil }
        }
        do {
            let t = try await api.symbolTimeline(symbol: symbol, market: ThingsMarket.normal(market))
            await MainActor.run { timeline = t }
        } catch {
            await MainActor.run { timeline = nil }
        }

        let finalError = lastError
        await MainActor.run {
            loading = false
            if rounds == nil && columns == nil {
                errorText = finalError ?? "读取档案失败"
            } else {
                errorText = nil
            }
        }
    }
}
