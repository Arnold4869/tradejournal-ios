import SwiftUI

/// 详情页里的 K 线卡片：周期切换 + 蜡烛图 + 来源与新鲜度说明。
///
/// 周期放在本地 `@State` 而不是导航参数：K 线是同一页里的一个视图，
/// 换周期不该改变页面身份，也不该在返回时重置。
struct KLineCard: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    var symbol: String
    var market: String
    var overlays: KOverlays

    @State private var period: KPeriod
    @State private var series: BarsSeries?
    @State private var state: LoadState = .loading
    /// 每次切换/刷新自增，用来让 `task(id:)` 重新取数，
    /// 同时也丢掉上一周期的响应（换周期时旧请求可能后到）。
    @State private var token = 0

    init(symbol: String, market: String, overlays: KOverlays = KOverlays(),
         period: KPeriod = .day) {
        self.symbol = symbol
        self.market = market
        self.overlays = overlays
        _period = State(initialValue: period)
    }

    var body: some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 10) {
                header
                periodSwitcher
                chart
                footer
            }
        }
        .task(id: token) {
            await load()
        }
    }

    // MARK: 头部

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("K线")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(theme.ink)
            if let last = series?.lastClose {
                Text(TJFormat.price(last))
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundColor(theme.ink2)
            }
            Spacer(minLength: 8)
            if series?.stale == true {
                Pill("旧数据", tint: theme.ink3)
            }
            Button(action: {
                Haptics.tap()
                state = .loading
                token += 1
                forceRefresh = true
            }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(theme.accent)
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(isBusy)
        }
    }

    /// 点刷新时置位，让下一次 load 带 `refresh=1` 跳过服务端缓存。
    @State private var forceRefresh = false

    private var isBusy: Bool {
        if case .loading = state { return true }
        return false
    }

    // MARK: 周期切换

    private var periodSwitcher: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(KPeriod.allCases) { item in
                    if item.group == 1 && item == .day {
                        // 分钟组与日线组之间的分隔：八个按钮一字排开
                        // 会让人分不清「60分」和「日」是两种东西。
                        Rectangle()
                            .fill(theme.divider)
                            .frame(width: 1, height: 16)
                            .padding(.horizontal, 3)
                    }
                    periodButton(item)
                }
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(theme.ground)
            )
        }
    }

    private func periodButton(_ item: KPeriod) -> some View {
        let selected = item == period
        return Button(action: {
            guard !selected else { return }
            Haptics.select()
            period = item
            state = .loading
            series = nil
            token += 1
        }) {
            Text(item.label)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? theme.ink : theme.ink3)
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(selected ? theme.card : Color.clear)
                )
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: 图

    @ViewBuilder
    private var chart: some View {
        switch state {
        case .loading:
            // 占位保持高度稳定：换周期时卡片不跳，视线不用重新找。
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.ground)
                .frame(height: 220)
                .overlay(
                    Text("取 K 线…")
                        .font(.system(size: 12))
                        .foregroundColor(theme.ink3)
                )
        case .failed(let message):
            VStack(alignment: .leading, spacing: 4) {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Button("重试") {
                    Haptics.tap()
                    state = .loading
                    token += 1
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(theme.accent)
            }
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .leading)
            .padding(.vertical, 8)
        case .loaded:
            if let series = series, !series.isEmpty {
                KLineChart(bars: series.bars, period: period,
                           overlays: overlays, compact: false, showVolume: true)
                    .frame(height: 240)
                legend
            } else {
                Text("该周期暂无数据")
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink3)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
    }

    /// 图例。只在图上真有对应东西时才出现，避免一堆空说明。
    @ViewBuilder
    private var legend: some View {
        if !overlays.isEmpty {
            HStack(spacing: 10) {
                if overlays.levels.contains(where: { $0.kind == .stop }) {
                    legendDot("止损", color: theme.down)
                }
                if overlays.levels.contains(where: { $0.kind == .entry }) {
                    legendDot("买点", color: theme.accent)
                }
                if overlays.levels.contains(where: { $0.kind == .target }) {
                    legendDot("目标", color: theme.up)
                }
                if overlays.levels.contains(where: { $0.kind == .range }) {
                    legendDot("观察区间", color: theme.ink3)
                }
                if overlays.points.contains(where: { $0.kind == .trade }) {
                    legendDot("成交", color: theme.ink)
                }
                if overlays.points.contains(where: { $0.kind == .log }) {
                    legendDot("日志", color: theme.accent)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func legendDot(_ text: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Circle()
                .fill(color)
                .frame(width: 4, height: 4)
            Text(text)
                .font(.system(size: 10))
                .foregroundColor(theme.ink3)
        }
    }

    // MARK: 脚注

    @ViewBuilder
    private var footer: some View {
        if case .loaded = state, let series = series, !series.isEmpty {
            let parts = footParts(series)
            if !parts.isEmpty {
                Text(parts.joined(separator: " · "))
                    .font(.system(size: 10))
                    .foregroundColor(theme.ink3)
            }
        }
    }

    private func footParts(_ series: BarsSeries) -> [String] {
        var parts: [String] = []
        parts.append("\(series.bars.count) 根")
        let source = sourceText(series.source)
        if !source.isEmpty { parts.append(source) }
        let at = series.fetchedText
        if !at.isEmpty { parts.append("更新于 \(at)") }
        if series.stale { parts.append("行情源暂不可用，显示本地缓存") }
        if !series.note.isEmpty && !series.stale { parts.append(series.note) }
        return parts
    }

    private func sourceText(_ raw: String) -> String {
        switch raw {
        case "tencent": return "腾讯"
        case "sina": return "新浪"
        case "cache": return "本地缓存"
        default: return raw
        }
    }

    // MARK: 取数

    private func load() async {
        let wanted = period
        let force = forceRefresh
        forceRefresh = false
        do {
            let loaded = try await session.api.bars(symbol: symbol, market: market,
                                                    period: wanted,
                                                    limit: wanted.detailLimit,
                                                    refresh: force)
            await MainActor.run {
                // 换周期后旧请求可能后到：周期对不上就丢掉。
                guard wanted == period else { return }
                series = loaded
                state = loaded.isEmpty ? LoadState.failed("该周期暂无数据") : LoadState.loaded
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            await MainActor.run {
                guard wanted == period else { return }
                series = nil
                state = .failed(message)
            }
        }
    }
}
