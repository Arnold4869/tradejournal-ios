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

            ThingsInfoRow(label: "市场", value: TJLabel.market(market))
            // 任务书 §5.6：T+0 只在标的旁边标一个标记，不在界面上解释。
            // 所以这里不显示服务端的 `reason`（那是一整句说明文），只在服务端
            // 口径与档案里的值不一致时把标记纠正过来。`meta` 仍然拉：它是
            // T+0 属性的服务端唯一口径，失败就沿用档案里的值。
            if let meta = meta, meta.dayTrade != dayTrade {
                ThingsInfoRow(label: "T+0", value: meta.dayTrade ? "是" : "否")
            }
            ThingsInfoRow(label: "档案轮次", value: "\(dossierItem?.rounds ?? rounds?.total ?? 0) 轮")
            ThingsInfoRow(label: "累计盈亏",
                          value: TJFormat.signedMoney(dossierItem?.totalPnl),
                          valueColor: ThingsTheme.pnlColor(dossierItem?.totalPnl))
            ThingsInfoRow(label: "平均 R",
                          value: TJFormat.r(dossierItem?.avgR),
                          valueColor: ThingsTheme.pnlColor(dossierItem?.avgR))

            if let round = currentRound {
                ThingsInfoRow(label: "当前轮次",
                              value: "\(ThingsRoundFormat.two(round.seq)) · \(round.isOpen ? "持仓" : "已平仓")")
                ThingsInfoRow(label: "建仓", value: ThingsRoundFormat.shortDate(round.entryAt))
                ThingsInfoRow(label: "数量", value: "\(TJFormat.qty(round.qty)) 股")
                ThingsInfoRow(label: "名义", value: TJFormat.num(round.notional))
                ThingsInfoRow(label: "浮盈",
                              value: TJFormat.signedMoney(round.pnl),
                              valueColor: ThingsTheme.pnlColor(round.pnl))
                ThingsInfoRow(label: "止损", value: TJFormat.price(round.stop))
                ThingsInfoRow(label: "风险额", value: TJFormat.num(round.riskAmount))
            }

            // 3.4.0：详情页带 K 线（复用 KLineChart，白底蓝线配色）。
            ThingsKLineBlock(api: api,
                             symbol: symbol,
                             name: displayName,
                             market: market,
                             caption: dayTrade ? "T+0 标的，当日可平" : "")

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
