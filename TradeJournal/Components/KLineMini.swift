import SwiftUI

/// 列表行里的一条走势缩略图：30 根日 K，不画坐标轴、不画量能。
///
/// 缩略图要的是形状不是序列，所以固定 30 根、固定 32pt 高，
/// 和网页端 `.kmini` 一个规格。取不到就整块不显示——
/// 一行空白比一个假的走势好。
///
/// **缩略图必须 `.allowsHitTesting(false)`**，否则内层 ScrollView 会吃掉
/// 整行的 NavigationLink 轻点（1.18.0 的根因）：`KLineChart` 的 body 外层是
/// `ScrollView(.horizontal)`，它把落在缩略图上的轻点整个收走，包住整行的
/// `NavigationLink` 收不到事件——表现就是「只有点标的名和代码那一行才能进详情」。
/// 缩略图本来就不该有交互（不挂光标、不缩放、不滚动），关掉命中是最小的修法；
/// **不要去改 `KLineChart` 内部的 compact 滚动逻辑**，那是公共组件。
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
                    // 见类型注释：内层 ScrollView 会吃掉整行的 NavigationLink 轻点。
                    // 放在 `.frame` 之前：命中区跟着图本身走，不受外框影响。
                    .allowsHitTesting(false)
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
