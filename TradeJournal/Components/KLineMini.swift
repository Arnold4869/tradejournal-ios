import SwiftUI

/// 列表行里的一条走势缩略图：60 根日 K，不画坐标轴、不画量能。
///
/// 缩略图要的是形状不是序列，所以固定 60 根、固定 32pt 高，
/// 和网页端 `.kmini` 一个规格。取不到就整块不显示——
/// 一行空白比一个假的走势好。
struct KLineMini: View {
    @EnvironmentObject private var session: SessionStore

    var symbol: String
    var market: String

    @State private var bars: [KBar] = []

    var body: some View {
        Group {
            if bars.count >= 2 {
                KLineChart(bars: bars, period: .day, overlays: KOverlays(),
                           compact: true, showVolume: false)
                    .frame(height: 32)
                    .opacity(0.9)
            } else {
                // 预留同样高度，行高不因为有没有图而跳。
                Color.clear.frame(height: 32)
            }
        }
        .task(id: symbol + "|" + market) {
            await load()
        }
    }

    private func load() async {
        // 列表里一次几十行，任何一行失败都只让这一行空着。
        guard !symbol.isEmpty else { return }
        do {
            let series = try await session.api.bars(symbol: symbol, market: market,
                                                    period: .day,
                                                    limit: KPeriod.miniLimit)
            await MainActor.run {
                bars = series.bars
            }
        } catch {
            await MainActor.run {
                bars = []
            }
        }
    }
}
