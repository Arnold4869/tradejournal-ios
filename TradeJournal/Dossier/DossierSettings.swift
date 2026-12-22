import SwiftUI
import UserNotifications

// MARK: - 档案规则设置（H9）
//
// 3.1.0 及之前整页行结构与设计稿 H9 对不上（缺「轮次编号 / 默认风险比例 /
// 单笔风险额上限 / 仓位口径 / 离线保留 / 待同步 / 提醒时间」，多了设计稿
// 没有的行）。本版按 H9 逐行对齐，且每个值都是真的：
//
//   档案结构   —— App 行为的事实陈述（六栏固定、空栏 —、按起始日期编号…）
//   账户       —— 本金 GET/PUT /api/v1/account；默认风险比例与单笔风险额上限
//                 是本地持久化设置，默认风险比例会预填进「建关注 / 建计划」；
//   数据与缓存 —— 缓存时间来自 OfflineStatus，离线保留是 ResponseCache 的
//                 真实回收口径（20MB→15MB），待同步是记成交页留在本地的
//                 草稿数，提醒时间是真实的本地通知开关。

/// 档案规则里可调的本地口径。存 UserDefaults，跨启动保留。
enum DossierRules {
    static let riskPctKey = "tj.dossier.risk_pct"
    static let riskCapKey = "tj.dossier.risk_cap"
    static let reminderKey = "tj.dossier.reminder_enabled"

    /// 默认风险比例（百分比口径，1.0 = 1%，与服务端 position.Calc 一致）。
    static var riskPct: Double {
        let v = UserDefaults.standard.object(forKey: riskPctKey) as? Double
        return v ?? 1.0
    }

    static func setRiskPct(_ value: Double) {
        UserDefaults.standard.set(value, forKey: riskPctKey)
    }

    /// 单笔风险额上限（元）。
    static var riskCap: Double {
        let v = UserDefaults.standard.object(forKey: riskCapKey) as? Double
        return v ?? 5000
    }

    static func setRiskCap(_ value: Double) {
        UserDefaults.standard.set(value, forKey: riskCapKey)
    }

    /// 待同步 = 记成交页退出时留在本地的草稿数。这些草稿还没提交到服务端，
    /// 下次打开记成交会带着原值回来，确实是「待同步」的东西。
    static var pendingDrafts: Int {
        return UserDefaults.standard.dictionaryRepresentation().keys
            .filter { $0.hasPrefix("tj.dossier.draft.") }.count
    }

    static var reminderEnabled: Bool {
        return UserDefaults.standard.bool(forKey: reminderKey)
    }
}

/// 每日 09:25 / 15:30 的本地提醒。开启才申请通知权限；关掉就全部撤掉。
enum DossierReminder {
    static let times = "09:25 · 15:30"

    static func setEnabled(_ on: Bool) async throws {
        let center = UNUserNotificationCenter.current()
        if !on {
            UserDefaults.standard.set(false, forKey: DossierRules.reminderKey)
            center.removePendingNotificationRequests(withIdentifiers: ["tj.reminder.open", "tj.reminder.close"])
            return
        }
        let granted = try await center.requestAuthorization(options: [.alert, .sound])
        guard granted else {
            throw APIError.encoding("通知权限被拒绝，请在系统设置里允许「交易日志」发通知")
        }
        let open = UNMutableNotificationContent()
        open.title = "开盘前"
        open.body = "今天准备做什么？立项写进档案，别留在脑子里。"
        open.sound = .default
        var openDate = DateComponents()
        openDate.hour = 9
        openDate.minute = 25
        let openReq = UNNotificationRequest(
            identifier: "tj.reminder.open",
            content: open,
            trigger: UNCalendarNotificationTrigger(dateMatching: openDate, repeats: true))

        let close = UNMutableNotificationContent()
        close.title = "收盘后"
        close.body = "今天有成交吗？记进档案，轮次才不会断。"
        close.sound = .default
        var closeDate = DateComponents()
        closeDate.hour = 15
        closeDate.minute = 30
        let closeReq = UNNotificationRequest(
            identifier: "tj.reminder.close",
            content: close,
            trigger: UNCalendarNotificationTrigger(dateMatching: closeDate, repeats: true))

        try await center.add(openReq)
        try await center.add(closeReq)
        UserDefaults.standard.set(true, forKey: DossierRules.reminderKey)
    }
}

struct DossierSettings: View {
    @EnvironmentObject private var session: SessionStore
    @ObservedObject private var offline = OfflineStatus.shared

    let api: APIClient

    @State private var capital: Double?
    @State private var capitalDraft = ""
    @State private var editingCapital = false
    @State private var savingCapital = false
    @State private var riskPct: Double = DossierRules.riskPct
    @State private var riskPctDraft = ""
    @State private var editingRiskPct = false
    @State private var riskCap: Double = DossierRules.riskCap
    @State private var riskCapDraft = ""
    @State private var editingRiskCap = false
    @State private var reminderOn = DossierRules.reminderEnabled
    @State private var pendingDrafts = DossierRules.pendingDrafts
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
                ("轮次编号", "按起始日期", false),
                ("归档字段", "原文快照 · 仓位 · 风险额", false)
            ])

            DossierSectionTitle(title: "账户")
            editableRow(label: "本金", text: bindingForCapital, editing: $editingCapital,
                        saving: savingCapital,
                        display: capital.map { TJFormat.num($0) } ?? DossierTheme.dash,
                        accent: false,
                        onStart: { capitalDraft = capital.map { String(format: "%.0f", $0) } ?? "" },
                        onSave: { Task { await saveCapital() } })
            editableRow(label: "默认风险比例", text: bindingForRiskPct, editing: $editingRiskPct,
                        saving: false,
                        display: String(format: "%.1f%%", riskPct),
                        accent: true,
                        onStart: { riskPctDraft = String(format: "%.1f", riskPct) },
                        onSave: { saveRiskPct() })
            editableRow(label: "单笔风险额上限", text: bindingForRiskCap, editing: $editingRiskCap,
                        saving: false,
                        display: TJFormat.num(riskCap),
                        accent: false,
                        onStart: { riskCapDraft = String(format: "%.0f", riskCap) },
                        onSave: { saveRiskCap() })
            settingRows([
                ("仓位口径", "服务端字段", false)
            ])

            DossierSectionTitle(title: "数据与缓存")
            settingRows([
                ("缓存时间", cacheText, false),
                ("离线保留", "20 MB 容量", false),
                ("待同步", pendingDrafts > 0 ? "\(pendingDrafts) 条草稿" : "0", false)
            ])
            Button {
                Task { await toggleReminder() }
            } label: {
                HStack {
                    Text("提醒时间")
                        .font(DossierTheme.bodySmall())
                        .foregroundColor(DossierTheme.ink)
                    Spacer(minLength: 8)
                    Text(reminderOn ? DossierReminder.times : "未开启 · 点此开启")
                        .font(DossierTheme.number(11))
                        .foregroundColor(reminderOn ? DossierTheme.accent : DossierTheme.ink2)
                }
            }
            .buttonStyle(.plain)
            .padding(.vertical, 11)
            .padding(.horizontal, 20)
            .overlay(alignment: .bottom) { DossierTheme.line.frame(height: 1) }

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
        .task {
            pendingDrafts = DossierRules.pendingDrafts
            await loadCapital()
        }
        .onAppear { reminderOn = DossierRules.reminderEnabled }
    }

    // MARK: 行组件

    private var cacheText: String {
        if let hit = offline.hit {
            return "缓存 \(CacheStamp.text(hit.fetchedAt))"
        }
        return "实时"
    }

    private var bindingForCapital: Binding<String> { $capitalDraft }
    private var bindingForRiskPct: Binding<String> { $riskPctDraft }
    private var bindingForRiskCap: Binding<String> { $riskCapDraft }

    /// H9 的 setrow 形态：左边标签，右边值；点「修改」就地变输入框 + 保存。
    private func editableRow(label: String,
                             text: Binding<String>,
                             editing: Binding<Bool>,
                             saving: Bool,
                             display: String,
                             accent: Bool,
                             onStart: @escaping () -> Void,
                             onSave: @escaping () -> Void) -> some View {
        HStack {
            Text(label)
                .font(DossierTheme.bodySmall())
                .foregroundColor(DossierTheme.ink)
            Spacer(minLength: 8)
            if editing.wrappedValue {
                TextField("0", text: text)
                    .font(DossierTheme.number(11))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 110)
                Button("保存") { onSave() }
                    .font(DossierTheme.number(11))
                    .foregroundColor(DossierTheme.accent)
                    .disabled(saving)
            } else {
                Text(display)
                    .font(DossierTheme.number(11))
                    .foregroundColor(accent ? DossierTheme.accent : DossierTheme.ink2)
                Button("修改") {
                    onStart()
                    editing.wrappedValue = true
                }
                .font(DossierTheme.number(11))
                .foregroundColor(DossierTheme.accent)
            }
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 20)
        .overlay(alignment: .bottom) { DossierTheme.line.frame(height: 1) }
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

    // MARK: 数据

    private func loadCapital() async {
        do {
            let account = try await api.account()
            await MainActor.run { capital = account.initialCapital }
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

    private func saveRiskPct() {
        guard let value = TJFormat.parseNumber(riskPctDraft), value > 0, value <= 100 else {
            errorItem = .message("风险比例请在 0–100 之间（百分比口径，1.0 = 1%）")
            return
        }
        DossierRules.setRiskPct(value)
        riskPct = value
        editingRiskPct = false
    }

    private func saveRiskCap() {
        guard let value = TJFormat.parseNumber(riskCapDraft), value > 0 else {
            errorItem = .message("请输入大于 0 的风险额上限")
            return
        }
        DossierRules.setRiskCap(value)
        riskCap = value
        editingRiskCap = false
    }

    private func toggleReminder() async {
        do {
            try await DossierReminder.setEnabled(!reminderOn)
            await MainActor.run { reminderOn = DossierRules.reminderEnabled }
        } catch {
            await MainActor.run {
                reminderOn = DossierRules.reminderEnabled
                errorItem = .message((error as? APIError)?.errorDescription ?? error.localizedDescription)
            }
        }
    }
}
