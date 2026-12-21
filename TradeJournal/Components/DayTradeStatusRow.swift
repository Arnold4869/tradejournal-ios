import SwiftUI

/// 编辑页里那条**只读**的 T+0 状态行（1.21.0）。
///
/// 背景：1.20.0 删掉了编辑页的 T+0 开关（正确，T+0 是标的固有属性不是
/// 用户偏好），但删干净之后编辑页完全没有 T+0 字样——用户在录入那一刻
/// 拿不到任何确认，于是老板说「APP 上没有显示 T 加 0」。反馈回路断了，
/// 这一行就是把回路接上：不可勾选、不参与保存，纯提示。
///
/// 判定优先级（写死，别动顺序）：
///   1. 编辑已存在记录：用记录自身的 `dayTrade`（服务端下发，权威）；
///   2. 新建、服务端已知该标的：`GET /api/v1/symbols/{code}/meta`，
///      说明文字直接用服务端 `reason`（如「场内基金（ETF/LOF）支持 T+0」）；
///   3. 以上都没有：本地兜底 `DayTrade.fallback`，说明用本地默认文案。
///
/// meta 调不到（404/503/超时）**静默降级**，不弹错——它只是提示行，
/// 不能挡住保存。symbol 为空时整行不渲染。
struct DayTradeStatusRow: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    var symbol: String
    var market: String
    /// 编辑已有记录时的服务端值（权威）。nil = 新建，走 meta / 本地兜底。
    var recordedDayTrade: Bool?

    /// meta 端点的结果；nil = 还没回来 / 调失败（静默降级）。
    @State private var metaDayTrade: Bool?
    @State private var metaReason: String = ""

    var body: some View {
        Group {
            if !trimmedSymbol.isEmpty {
                if isDayTradeValue {
                    HStack(spacing: 6) {
                        TJPill("T+0", tint: theme.accent)
                        Text(reasonText)
                            .font(TJType.caption())
                            .foregroundColor(theme.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    // T+1 不用 pill（避免满屏胶囊），灰字提示即可。
                    Text("T+1 · 次日才能卖出")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                }
            }
        }
        // symbol/market 一变就重查；编辑模式下 meta 只补 reason，
        // 布尔值仍以 recordedDayTrade 为准。
        .task(id: trimmedSymbol + "|" + market) {
            await fetchMeta()
        }
    }

    private var trimmedSymbol: String {
        return symbol.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isDayTradeValue: Bool {
        // 1. 编辑记录：服务端下发值说了算。
        if let recorded = recordedDayTrade { return recorded }
        // 2. 新建 + meta 端点回了。
        if let meta = metaDayTrade { return meta }
        // 3. 本地兜底。
        guard !trimmedSymbol.isEmpty else { return false }
        return DayTrade.fallback(symbol: trimmedSymbol, market: market)
    }

    /// 说明文字：meta 的 reason 优先，拿不到才用本地兜底文案（别自己另编）。
    private var reasonText: String {
        if !metaReason.isEmpty { return metaReason }
        return "该标的支持 T+0，可当天买当天卖"
    }

    private func fetchMeta() async {
        guard !trimmedSymbol.isEmpty else {
            metaDayTrade = nil
            metaReason = ""
            return
        }
        do {
            let meta = try await session.api.symbolMeta(symbol: trimmedSymbol, market: market)
            metaDayTrade = meta.dayTrade
            metaReason = meta.reason
        } catch {
            // 静默降级：只是提示行，失败不弹错、不挡保存。
            metaDayTrade = nil
            metaReason = ""
        }
    }
}
