import SwiftUI

// MARK: - 档案规则设置（H9）

struct DossierSettings: View {
    @EnvironmentObject private var session: SessionStore

    var body: some View {
        ScrollView {
            header

            DossierSectionTitle(title: "档案结构")
            settingRows([
                ("栏目模板", "6 栏固定", true),
                ("空栏标记", DossierTheme.dash, false),
                ("栏目顺序", "立项 → 复盘", false),
                ("轮次判定", "平仓后结案", false),
                ("轮次编号", "按起始日期", false),
                ("归档字段", "原文快照 · 仓位 · 风险额", false)
            ])

            DossierSectionTitle(title: "账户")
            settingRows([
                ("本金", "500,000", false),
                ("默认风险比例", "1.0%", true),
                ("单笔风险额上限", "5,000", false),
                ("仓位口径", "服务端字段", false)
            ])

            DossierSectionTitle(title: "数据与缓存")
            settingRows([
                ("缓存时间", "12-20 21:18", false),
                ("离线保留", "30 日", false),
                ("待同步", "2", false),
                ("提醒时间", "09:25 · 15:30", false)
            ])

            Button("退出登录") {
                Task { await session.logout() }
            }
            .font(DossierTheme.body())
            .foregroundColor(DossierTheme.up)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .background(DossierTheme.paper)
        .navigationTitle("档案规则")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("档案规则")
                .font(.system(size: 27, weight: .semibold, design: .serif))
                .foregroundColor(DossierTheme.ink)
                .padding(.top, 12)
            Text("栏目骨架与归档口径")
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink2)
                .padding(.top, 7)
                .padding(.bottom, 11)
        }
        .padding(.horizontal, 20)
        .overlay(alignment: .bottom) {
            DossierTheme.ink.frame(height: 1.5)
        }
    }

    private func settingRows(_ rows: [(String, String, Bool)]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack {
                    Text(row.0)
                        .font(DossierTheme.bodySmall())
                        .foregroundColor(DossierTheme.ink)
                    Spacer(minLength: 8)
                    Text(row.1)
                        .font(DossierTheme.number(11))
                        .foregroundColor(row.2 ? DossierTheme.accent : DossierTheme.ink2)
                }
                .padding(.vertical, 11)
                .overlay(alignment: .bottom) {
                    DossierTheme.line.frame(height: 1)
                }
            }
        }
        .padding(.horizontal, 20)
    }
}
