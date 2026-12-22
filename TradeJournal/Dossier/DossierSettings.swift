import SwiftUI

// MARK: - 档案规则设置（H9）
//
// 3.0.1 及之前整页都是写死的展示文案（本金 500,000 / 缓存 12-20 21:18 /
// 待同步 2），只有「退出登录」是真的。本版所有数值都来自服务端或本地缓存：
// 本金 GET/PUT /api/v1/account、服务端版本 GET /healthz、缓存时间 OfflineStatus。

struct DossierSettings: View {
    @EnvironmentObject private var session: SessionStore
    @ObservedObject private var offline = OfflineStatus.shared

    let api: APIClient

    @State private var capital: Double?
    @State private var capitalDraft = ""
    @State private var editingCapital = false
    @State private var savingCapital = false
    @State private var serverVersion = "—"
    @State private var errorItem: DossierAlert?

    var body: some View {
        ScrollView {
            header

            DossierSectionTitle(title: "档案结构")
            settingRows([
                ("栏目模板", "6 栏固定", true),
                ("空栏标记", DossierTheme.dash, false),
                ("栏目顺序", "立项 → 复盘", false),
                ("轮次判定", "平仓后结案", false),
                ("归档字段", "原文快照 · 仓位 · 风险额", false)
            ])

            DossierSectionTitle(title: "账户")
            HStack {
                Text("本金")
                    .font(DossierTheme.bodySmall())
                    .foregroundColor(DossierTheme.ink)
                Spacer(minLength: 8)
                if editingCapital {
                    TextField("0", text: $capitalDraft)
                        .font(DossierTheme.number(11))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 110)
                    Button("保存") { Task { await saveCapital() } }
                        .font(DossierTheme.number(11))
                        .foregroundColor(DossierTheme.accent)
                        .disabled(savingCapital)
                } else {
                    Text(capital.map { TJFormat.num($0) } ?? DossierTheme.dash)
                        .font(DossierTheme.number(11))
                        .foregroundColor(DossierTheme.ink2)
                    Button("修改") {
                        capitalDraft = capital.map { String(format: "%.0f", $0) } ?? ""
                        editingCapital = true
                    }
                    .font(DossierTheme.number(11))
                    .foregroundColor(DossierTheme.accent)
                }
            }
            .padding(.vertical, 11)
            .padding(.horizontal, 20)
            .overlay(alignment: .bottom) { DossierTheme.line.frame(height: 1) }

            DossierSectionTitle(title: "数据与缓存")
            settingRows([
                ("服务端地址", api.baseURL?.host ?? DossierTheme.dash, false),
                ("服务端版本", serverVersion, false),
                ("缓存状态", cacheText, false)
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
        .alert(item: $errorItem) { item in
            Alert(title: Text("档案规则"), message: Text(item.id))
        }
        .task { await load() }
    }

    private var cacheText: String {
        if let hit = offline.hit {
            return "缓存 \(CacheStamp.text(hit.fetchedAt))"
        }
        return "实时"
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("档案规则")
                .font(DossierTheme.title())
                .foregroundColor(DossierTheme.ink)
                .padding(.top, 12)
            Text("栏目骨架与归档口径")
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink2)
                .padding(.top, 7)
                .padding(.bottom, 11)
        }
        .padding(.horizontal, 20)
        .overlay(alignment: .bottom) { DossierTheme.ink.frame(height: 1.5) }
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
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.vertical, 11)
                .overlay(alignment: .bottom) { DossierTheme.line.frame(height: 1) }
            }
        }
        .padding(.horizontal, 20)
    }

    private func load() async {
        do {
            async let accountTask = api.account()
            async let versionTask = api.serverVersion()
            let account = try await accountTask
            let version = try await versionTask
            await MainActor.run {
                capital = account.initialCapital
                serverVersion = version
            }
        } catch {
            await MainActor.run {
                errorItem = .message((error as? APIError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }

    private func saveCapital() async {
        guard let value = TJFormat.parseNumber(capitalDraft), value >= 0 else {
            errorItem = .message("请输入不小于 0 的本金")
            return
        }
        savingCapital = true
        do {
            let updated = try await api.setAccountCapital(value)
            await MainActor.run {
                capital = updated.initialCapital
                editingCapital = false
                savingCapital = false
            }
        } catch {
            await MainActor.run {
                savingCapital = false
                errorItem = .message((error as? APIError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }
}
