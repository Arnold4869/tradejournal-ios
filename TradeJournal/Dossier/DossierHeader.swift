import SwiftUI

// MARK: - 档案头（H1）

struct DossierHeader: View {
    let item: DossierListItem
    let index: Int
    let total: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("DOSSIER \(DossierPager.two(index)) / \(DossierPager.two(total))")
                .font(DossierTheme.kicker())
                .foregroundColor(DossierTheme.faint)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.symbol)
                    .font(DossierTheme.display())
                    .foregroundColor(DossierTheme.ink)
                HStack(spacing: 5) {
                    Text(item.name)
                        .font(.system(size: 17, weight: .medium, design: .serif))
                        .foregroundColor(DossierTheme.ink)
                    DossierMarketBadge(dayTrade: item.dayTrade)
                }
            }
            .padding(.top, 5)

            Text("\(total) 份档案 · 累计 \(item.rounds) 轮 · 累计 \(Self.signedCompact(item.totalPnl)) · 平均 \(TJFormat.r(item.avgR))")
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink2)
                .padding(.top, 7)
                .padding(.bottom, 11)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .overlay(alignment: .bottom) {
            DossierTheme.ink.frame(height: 1.5)
        }
    }

    /// 头部概要用紧凑记法（+12,480），不是带两位小数的流水记法。
    /// nil 时返回「—」，不返回 0。
    static func signedCompact(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return DossierTheme.dash }
        let body = TJFormat.num(abs(value))
        if value > 0 { return "+" + body }
        if value < 0 { return "-" + body }
        return body
    }
}
