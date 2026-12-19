import SwiftUI

// MARK: - KPI strip

/// One card holding 2–4 equal columns of label + monospaced number.
struct KPIStrip: View {
    @Environment(\.theme) private var theme

    struct Item: Identifiable {
        var id: String
        var label: String
        var value: String
        var color: Color?
        var sub: String?

        init(_ label: String, _ value: String, color: Color? = nil, sub: String? = nil) {
            self.id = label
            self.label = label
            self.value = value
            self.color = color
            self.sub = sub
        }
    }

    var items: [Item]

    var body: some View {
        FloatingCard {
            HStack(alignment: .top, spacing: 8) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.label)
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)
                            .lineLimit(1)
                        NumText(item.value, size: 17, weight: .semibold,
                                color: item.color ?? theme.ink)
                        if let sub = item.sub, !sub.isEmpty {
                            Text(sub)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(theme.ink3)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// Compact 3-up KPI used at the top of the home screen (已实现/胜率/平均R).
struct MonthKPI: View {
    @Environment(\.theme) private var theme

    var count: Int
    var wins: Int
    var winRate: Double
    var avgR: Double?
    var pnl: Double

    var body: some View {
        FloatingCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("本月")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(theme.ink)
                    Spacer()
                    NumText(TJFormat.signedMoney(pnl), size: 13, weight: .medium,
                            color: theme.pnlColor(pnl))
                }
                HStack(alignment: .top, spacing: 8) {
                    MetricCell("已实现", "\(count)", color: theme.ink, size: 22)
                    MetricCell("胜率", TJFormat.pct(winRate), color: theme.ink, size: 22)
                    MetricCell("平均R", TJFormat.r(avgR), color: theme.pnlColor(avgR), size: 22)
                }
                Text("\(wins) 胜 / \(max(count - wins, 0)) 负，按系统 R 统计")
                    .font(.system(size: 11))
                    .foregroundColor(theme.ink3)
            }
        }
    }
}

// MARK: - Loading

/// Skeleton placeholder: keeps the page structure visible instead of a blank
/// screen while the first request runs.
struct SkeletonBlock: View {
    @Environment(\.theme) private var theme

    var height: CGFloat

    @State private var pulse = false

    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(theme.ink3.opacity(pulse ? 0.10 : 0.18))
            .frame(height: height)
            .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulse)
            .onAppear {
                pulse = true
            }
    }
}

struct LoadingCards: View {
    var count: Int
    var height: CGFloat

    init(count: Int = 3, height: CGFloat = 96) {
        self.count = count
        self.height = height
    }

    var body: some View {
        VStack(spacing: TJLayout.cardSpacing) {
            ForEach(0..<count, id: \.self) { _ in
                FloatingCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SkeletonBlock(height: 16)
                        SkeletonBlock(height: 12)
                        SkeletonBlock(height: 12)
                    }
                }
            }
        }
    }
}
