import SwiftUI

/// 流式换行布局：一行放不下就**整项**挪到下一行，绝不截断、绝不缩字。
///
/// 为什么自己写：读数条原来是两条 `HStack` + `.lineLimit(1)` +
/// `.minimumScaleFactor(0.85)`，指标一开（MA5/10/20/60 + BOLL 三条 +
/// MACD 两条 + RSI 一条）就挤成 0.85 倍的小字，还会被截断——老板说的
/// 「很多信息有些被缩略了」就是这个。`ViewThatFits` 只能给固定几套候选，
/// 而这里的项数随指标开关变化，候选数不固定，所以按任务书写一个 `Layout`。
///
/// 装箱是**贪心**的：能塞进当前行就塞，塞不下才换行。不做「平均分配」，
/// 否则横屏时会出现「一行空一半、最后一项孤零零掉到下一行」。
///
/// 行高取该行最高的一项，同一行内各项按顶对齐：读数条里的日期、价格、
/// chip 都是单行文字，顶对齐与基线对齐肉眼无差，但顶对齐在混入 8pt 色块
/// 时不会把文字往下推。
struct FlowLayout: Layout {
    /// 同一行内两项之间的间距。
    var itemSpacing: CGFloat = 10
    /// 行与行之间的间距。
    var lineSpacing: CGFloat = 3

    /// 一行的装箱结果：装了下标区间、行宽、行高。
    struct Row {
        var range: Range<Int>
        var width: CGFloat
        var height: CGFloat
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        // 宽度未定时（父视图不给建议）按「全部塞一行」算，让理想宽度等于总宽；
        // 高度未定时先量再报，避免父视图拿 0 去排版。
        let maxWidth = proposal.width ?? .infinity
        let packed = rows(maxWidth: maxWidth, subviews: subviews)
        guard !packed.isEmpty else { return CGSize(width: 0, height: 0) }
        let widest = packed.map { $0.width }.max() ?? 0
        // 行与行之间的总间距。行数为 1 时为 0（`max(count-1, 0)`），
        // 否则读数条会比实际多出 3pt，下面的图跟着往下挪。
        // 单独提出来还顺带把「CGFloat × Int」这处混算摆在明面上：
        // `CGFloat(max(...))` 显式转，不靠字面量推断。
        let gaps = lineSpacing * CGFloat(max(packed.count - 1, 0))
        // `reduce(CGFloat(0))` 而不是 `reduce(0)`：初值写裸 0 时，
        // Result 只能靠闭包里的 `$1.height`（CGFloat）反推，CI 上
        // 一旦推断失败就是 "type of expression is ambiguous"。显式写
        // 类型，代价是三个字符，收益是这条推断链彻底断掉。
        let height = packed.reduce(CGFloat(0)) { $0 + $1.height } + gaps
        return CGSize(width: min(widest, maxWidth), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize,
                       subviews: Subviews, cache: inout Void) {
        // 用 bounds.width 重新装箱（而不是复用 sizeThatFits 的结果）：
        // 父视图最终给的宽度可能比建议值小，按最终宽度装箱才不会出界。
        let packed = rows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in packed {
            var x = bounds.minX
            for i in row.range {
                let size = subviews[i].sizeThatFits(.unspecified)
                // 单项比整行还宽时（超长数字）按行宽压，让它自己截断，
                // 而不是画到边界外面去。
                let w = min(size.width, bounds.width)
                subviews[i].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: w, height: size.height)
                )
                x += w + itemSpacing
            }
            y += row.height + lineSpacing
        }
    }

    /// 贪心装箱：逐项累加，放不下就开新行。
    ///
    /// `x` 始终是「当前行已占用的宽度」（不含行尾多余间距），
    /// 换行时重置为这一项自己的宽度——行首不加 itemSpacing。
    private func rows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var out: [Row] = []
        var start = 0
        var x: CGFloat = 0
        var h: CGFloat = 0
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            let w = min(size.width, maxWidth)
            let need = (i == start) ? w : x + itemSpacing + w
            if i > start && need > maxWidth {
                out.append(Row(range: start..<i, width: x, height: h))
                start = i
                x = w
                h = size.height
            } else {
                x = need
                h = max(h, size.height)
            }
        }
        if start < subviews.count {
            out.append(Row(range: start..<subviews.count, width: x, height: h))
        }
        return out
    }
}
