import SwiftUI

/// 关注度：实心五角星 × N + 空心 × (3-N)。
///
/// 老板 1.19.0 原话：「然后高这个有点容易混淆。应该是关注度高，你可以用
/// 那个关注度可以用那个星星表示，五角星表示，关注度高用三星，低的话用一星」。
///
/// 设计上的三个决定：
/// 1. **三颗星恒定占位**（实心 + 空心补足），不按星数改变宽度。列表一行行
///    扫下来，右侧的行情报价不会因为 3 星/1 星而左右跳。
/// 2. **恒用 `theme.accent`**，不跟涨跌变色：这里说的是「我有多关注它」，
///    不是价格方向；用涨红跌绿会把两件事混成一件。
/// 3. `level` 收 `PriorityLevel` 而不是 `Int`：只有 1/2/3 三档合法，
///    让非法值在类型层面就进不来（服务端返回 0 时调用方不渲染，
///    见 `WatchRow`——fallback 成 1 星等于编造「低关注」）。
///
/// 用 SF Symbol `star.fill` / `star` 而不是 ★/☆ 字符：系统符号在所有
/// 字号下都对齐、字重跟 `.font(.system(size:))` 一致，字符版本在不同
/// 字体回退里宽度会抖。
struct StarRating: View {
    @Environment(\.theme) private var theme

    var level: PriorityLevel
    /// 字号，即符号尺寸。列表行 11、详情头 12。
    var size: CGFloat

    init(level: PriorityLevel, size: CGFloat = 11) {
        self.level = level
        self.size = size
    }

    var body: some View {
        // 三颗星固定三个位置，第 i 颗按 `i < level.stars` 决定实心/空心。
        // `0..<3` 是常量范围，不存在「n 变化导致 identity 不稳」的问题。
        //
        // 显式标注 `stars: Int`：`level.stars` 本身是 Int，这里只是把
        // 「不要把它和 CGFloat 混进 min/max」写明白（第 12 项要的保守写法）。
        let stars: Int = level.stars
        return HStack(spacing: 1) {
            ForEach(0..<3, id: \.self) { index in
                Image(systemName: index < stars ? "star.fill" : "star")
                    .font(.system(size: size))
                    .foregroundColor(theme.accent)
            }
        }
        .accessibilityLabel("关注度\(level.label)")
    }
}
