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
///
/// 1.19.0：老板又提了一次同样的问题（「现在是只有点标的名还有代码那一行
/// 才能进到详情。我的意思是点那个 K 线也能进到详情」）。1.18.0 的修法只把
/// `.allowsHitTesting(false)` 挂在 `KLineChart` 上，`bars.count < 2` 的
/// `Color.clear` 分支没挂；更关键的是，**命中测试和手势仲裁是两件事**：
/// ScrollView 即使不接收命中，仍可能作为「可滚动容器」参与整行的点击判定。
/// 所以这里把 `false` 提到 `body` 最外层的 `Group` 上，两个分支一起关；
/// 行视图（`PlanRow` / `WatchRow`）再加 `.contentShape(Rectangle())`，
/// 让卡片任何位置（包括缩略图那一块）都命中 `NavigationLink`。
struct KLineMini: View {
    @EnvironmentObject private var session: SessionStore

    var symbol: String
    var market: String
    /// 高度可调（1.21.0）。默认 32pt 保持原规格不变；列表行（PlanRow /
    /// WatchRow）传 20pt 压行高——老板要的「一眼看出强弱」是形状不是细节，
    /// 缩略图不删只压矮。空态预留同高，行高不因有无图而跳。
    var height: CGFloat = 32

    @State private var bars: [KBar] = []

    var body: some View {
        Group {
            if bars.count >= 2 {
                KLineChart(bars: bars, period: .day, overlays: KOverlays(),
                           compact: true, showVolume: false)
                    .frame(height: height)
                    .opacity(0.9)
            } else {
                // 预留同样高度，行高不因为有没有图而跳。
                Color.clear.frame(height: height)
            }
        }
        // 1.19.0：命中关在**整个 body** 上（含 `Color.clear` 分支），
        // 而不是只挂在 `KLineChart` 上。见类型注释里 1.19.0 那段。
        .allowsHitTesting(false)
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
