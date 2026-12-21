import SwiftUI

// MARK: - 空态（H10）

struct DossierEmpty: View {
    var onWatch: () -> Void
    var onPlan: () -> Void
    var onTrade: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()

            Text("档案为空")
                .font(.system(size: 26, weight: .semibold, design: .serif))
                .foregroundColor(DossierTheme.ink)
                .padding(.bottom, 10)

            Text("标的 0 · 轮次 0 · 成交 0 · 复盘 0")
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink2)

            Text("栏目 01 立项 / 02 建仓 / 03 加减仓 / 04 观察 / 05 平仓 / 06 复盘")
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.faint)
                .padding(.top, 8)

            Text("档案脊不渲染 · 当前轮次与历史轮次区显示「—」")
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.faint)
                .padding(.top, 8)

            HStack(spacing: 20) {
                Button("建关注", action: onWatch)
                Button("建计划", action: onPlan)
                Button("记成交", action: onTrade)
            }
            .font(DossierTheme.body())
            .foregroundColor(DossierTheme.accent)
            .padding(.top, 26)

            Spacer()
        }
        .padding(.horizontal, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DossierTheme.paper)
    }
}
