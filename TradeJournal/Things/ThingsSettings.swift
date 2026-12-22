import SwiftUI
import UserNotifications

// MARK: - 本地口径（保留 3.2.0 的 key，升级后原设置不丢）

enum ThingsRules {
    static let riskPctKey = "tj.dossier.risk_pct"
    static let riskCapKey = "tj.dossier.risk_cap"
    static let reminderKey = "tj.dossier.reminder_enabled"

    static var riskPct: Double {
        let v = UserDefaults.standard.object(forKey: riskPctKey) as? Double
        return v ?? 1.0
    }

    static func setRiskPct(_ value: Double) {
        UserDefaults.standard.set(value, forKey: riskPctKey)
    }

    static var riskCap: Double {
        let v = UserDefaults.standard.object(forKey: riskCapKey) as? Double
        return v ?? 5000
    }

    static func setRiskCap(_ value: Double) {
        UserDefaults.standard.set(value, forKey: riskCapKey)
    }

    static var pendingDrafts: Int {
        return UserDefaults.standard.dictionaryRepresentation().keys
            .filter { $0.hasPrefix("tj.dossier.draft.") }.count
    }

    static var reminderEnabled: Bool {
        return UserDefaults.standard.bool(forKey: reminderKey)
    }
}

enum ThingsReminder {
    static let times = "09:25 · 15:30"

    static func setEnabled(_ on: Bool) async throws {
        let center = UNUserNotificationCenter.current()
        if !on {
            UserDefaults.standard.set(false, forKey: ThingsRules.reminderKey)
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
        UserDefaults.standard.set(true, forKey: ThingsRules.reminderKey)
    }
}

struct ThingsSettingsView: View {
    @EnvironmentObject private var session: SessionStore
    @ObservedObject private var offline = OfflineStatus.shared

    let api: APIClient

    @State private var capital: Double?
    @State private var capitalDraft = ""
    @State private var editingCapital = false
    @State private var savingCapital = false
    @State private var riskPct: Double = ThingsRules.riskPct
    @State private var riskPctDraft = ""
    @State private var editingRiskPct = false
    @State private var riskCap: Double = ThingsRules.riskCap
    @State private var riskCapDraft = ""
    @State private var editingRiskCap = false
    @State private var reminderOn = ThingsRules.reminderEnabled
    @State private var pendingDrafts = ThingsRules.pendingDrafts
    @State private var errorText: String?

    var body: some View {
        ZStack {
            ThingsTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 0) {
                    ThingsSectionTitle(title: "账户")
                    editableRow(label: "本金",
                                text: $capitalDraft,
                                editing: $editingCapital,
                                saving: savingCapital,
                                display: capital.map { TJFormat.num($0) } ?? ThingsTheme.dash,
                                valueColor: ThingsTheme.text,
                                onStart: { capitalDraft = capital.map { String(format: "%.0f", $0) } ?? "" },
                                onSave: { Task { await saveCapital() } })

                    editableRow(label: "默认风险比例",
                                text: $riskPctDraft,
                                editing: $editingRiskPct,
                                saving: false,
                                display: String(format: "%.1f%%", riskPct),
                                valueColor: ThingsTheme.accent,
                                onStart: { riskPctDraft = String(format: "%.1f", riskPct) },
                                onSave: { saveRiskPct() })

                    editableRow(label: "单笔风险额上限",
                                text: $riskCapDraft,
                                editing: $editingRiskCap,
                                saving: false,
                                display: TJFormat.num(riskCap),
                                valueColor: ThingsTheme.text,
                                onStart: { riskCapDraft = String(format: "%.0f", riskCap) },
                                onSave: { saveRiskCap() })

                    ThingsSectionTitle(title: "数据与缓存")
                    infoRow(label: "缓存时间", value: cacheText)
                    infoRow(label: "离线保留",
                            value: "\(ResponseCache.maxTotalBytes / (1024 * 1024)) MB 容量")
                    infoRow(label: "待同步", value: pendingDrafts > 0 ? "\(pendingDrafts) 条草稿" : "0")

                    Button {
                        Task { await toggleReminder() }
                    } label: {
                        HStack {
                            Text("提醒时间")
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.text)
                            Spacer(minLength: 8)
                            Text(reminderOn ? ThingsReminder.times : "未开启 · 点此开启")
                                .font(ThingsTheme.numberFont(12))
                                .foregroundColor(reminderOn ? ThingsTheme.accent : ThingsTheme.secondary)
                        }
                        .frame(minHeight: ThingsMetric.rowHeight)
                        .padding(.horizontal, ThingsMetric.hPad)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if let errorText = errorText {
                        Text(errorText)
                            .font(ThingsTheme.smallFont())
                            .foregroundColor(ThingsTheme.up)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, ThingsMetric.hPad)
                            .padding(.top, 12)
                    }

                    Button("退出登录") {
                        Task { await session.logout() }
                    }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(ThingsTheme.up)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 32)
                    .padding(.bottom, 24)
                }
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .tint(ThingsTheme.accent)
        .task {
            pendingDrafts = ThingsRules.pendingDrafts
            await loadCapital()
        }
        .onAppear {
            reminderOn = ThingsRules.reminderEnabled
        }
    }

    private var cacheText: String {
        if let hit = offline.hit {
            return "缓存 \(CacheStamp.text(hit.fetchedAt))"
        }
        return "实时"
    }

    private func editableRow(label: String,
                             text: Binding<String>,
                             editing: Binding<Bool>,
                             saving: Bool,
                             display: String,
                             valueColor: Color,
                             onStart: @escaping () -> Void,
                             onSave: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(ThingsTheme.smallFont())
                .foregroundColor(ThingsTheme.text)
            Spacer(minLength: 8)
            if editing.wrappedValue {
                TextField("0", text: text)
                    .font(ThingsTheme.numberFont(13))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 100)
                Button("保存") { onSave() }
                    .font(ThingsTheme.numberFont(13))
                    .foregroundColor(ThingsTheme.accent)
                    .disabled(saving)
            } else {
                Text(display)
                    .font(ThingsTheme.numberFont(13))
                    .foregroundColor(valueColor)
                Button("修改") {
                    onStart()
                    editing.wrappedValue = true
                }
                .font(ThingsTheme.numberFont(13))
                .foregroundColor(ThingsTheme.accent)
            }
        }
        .frame(minHeight: ThingsMetric.rowHeight)
        .padding(.horizontal, ThingsMetric.hPad)
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(ThingsTheme.smallFont())
                .foregroundColor(ThingsTheme.text)
            Spacer(minLength: 8)
            Text(value)
                .font(ThingsTheme.numberFont(13))
                .foregroundColor(ThingsTheme.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(minHeight: ThingsMetric.rowHeight)
        .padding(.horizontal, ThingsMetric.hPad)
    }

    private func loadCapital() async {
        do {
            let account = try await api.account()
            await MainActor.run { capital = account.initialCapital }
        } catch {
            await MainActor.run { errorText = thingsErrorText(error) }
        }
    }

    private func saveCapital() async {
        guard let value = TJFormat.parseNumber(capitalDraft), value >= 0 else {
            errorText = "请输入不小于 0 的本金"
            return
        }
        savingCapital = true
        do {
            let updated = try await api.setAccountCapital(value)
            await MainActor.run {
                capital = updated.initialCapital
                editingCapital = false
                savingCapital = false
                errorText = nil
            }
        } catch {
            await MainActor.run {
                savingCapital = false
                errorText = thingsErrorText(error)
            }
        }
    }

    private func saveRiskPct() {
        guard let value = TJFormat.parseNumber(riskPctDraft), value > 0, value <= 100 else {
            errorText = "风险比例请在 0–100 之间（百分比口径，1.0 = 1%）"
            return
        }
        ThingsRules.setRiskPct(value)
        riskPct = value
        editingRiskPct = false
        errorText = nil
    }

    private func saveRiskCap() {
        guard let value = TJFormat.parseNumber(riskCapDraft), value > 0 else {
            errorText = "请输入大于 0 的风险额上限"
            return
        }
        ThingsRules.setRiskCap(value)
        riskCap = value
        editingRiskCap = false
        errorText = nil
    }

    private func toggleReminder() async {
        do {
            try await ThingsReminder.setEnabled(!reminderOn)
            await MainActor.run { reminderOn = ThingsRules.reminderEnabled }
        } catch {
            await MainActor.run {
                reminderOn = ThingsRules.reminderEnabled
                errorText = thingsErrorText(error)
            }
        }
    }
}
