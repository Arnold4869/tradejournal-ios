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
    @State private var savingCapital = false
    @State private var riskPct: Double = ThingsRules.riskPct
    @State private var riskCap: Double = ThingsRules.riskCap
    @State private var reminderOn = ThingsRules.reminderEnabled
    @State private var pendingDrafts = ThingsRules.pendingDrafts
    /// 3.5.0：震动开关与强度。读的是 `Haptics` 的 UserDefaults，
    /// 和设置页其它本地口径一样只在本地，不落服务端。
    @State private var hapticsOn = Haptics.isEnabled
    @State private var hapticsStrength = Haptics.strength
    @State private var errorText: String?

    var body: some View {
        ZStack {
            ThingsTheme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 0) {
                    ThingsSectionTitle(title: "账户")
                    // 3.4.0：三处数字全部走 ThingsNumberRow —— 只读数字 + 「修改」，
                    // 点开后是 40pt 按位可点的面板，不再原地变 13pt TextField。
                    ThingsNumberRow(
                        label: "本金",
                        display: capital.map { TJFormat.num($0) } ?? ThingsTheme.dash,
                        detail: "账户口径",
                        editor: ThingsNumberRow.Editor(
                            title: "本金",
                            style: .money,
                            initialText: capital.map { TJFormat.inputText($0) } ?? "",
                            caption: "点任意一位只改那一位。",
                            onSave: { value in Task { await saveCapital(value) } }))

                    ThingsNumberRow(
                        label: "默认风险比例",
                        display: String(format: "%.1f%%", riskPct),
                        valueColor: ThingsTheme.accent,
                        detail: "1.0 = 1%",
                        editor: ThingsNumberRow.Editor(
                            title: "默认风险比例",
                            style: .percent,
                            initialText: TJFormat.inputText(riskPct),
                            caption: "新建计划默认带上的单笔风险比例。",
                            onSave: { value in saveRiskPct(value) }))

                    ThingsNumberRow(
                        label: "单笔风险额上限",
                        display: TJFormat.num(riskCap),
                        detail: "超出会标出",
                        editor: ThingsNumberRow.Editor(
                            title: "单笔风险额上限",
                            style: .money,
                            initialText: TJFormat.inputText(riskCap),
                            caption: "单笔可承受的最大亏损。",
                            onSave: { value in saveRiskCap(value) }))

                    // 3.6.0：老板「设置里边，该收缩的收缩。光一个震动，它那个
                    // 占用太大空间了。光开启之后有不同的强弱中这些强度就行了，
                    // 你现在是太定几行了，有点太占空间了。」
                    //
                    // 3.5.0 是「分组标题 + 开关行 + 独立的『强度』文字行 + Picker」
                    // 三段约 130pt。现在收成两行：开关行，下面紧贴四档 segmented。
                    // 删掉的是中间那行独立的「强度」文字标签——它能删掉而用户
                    // 不失去任何能力（四档的「关闭/弱/中/强」本身已经说明是强度）。
                    // 档位语义不变：仍是 Haptics.Strength 四档，off 与开关关闭等价；
                    // 开关关闭时档位行不渲染；切换档位立刻 commit 让用户感觉到。
                    ThingsSectionTitle(title: "反馈", compact: true)
                    VStack(spacing: 6) {
                        Toggle(isOn: Binding(
                            get: { hapticsOn },
                            set: { on in
                                hapticsOn = on
                                Haptics.setEnabled(on)
                                Haptics.commit()
                            })) {
                            Text("震动反馈")
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.text)
                        }
                        .tint(ThingsTheme.accent)
                        .frame(minHeight: 44)

                        if hapticsOn {
                            Picker("强度", selection: Binding(
                                get: { hapticsStrength },
                                set: { value in
                                    hapticsStrength = value
                                    Haptics.setStrength(value)
                                    // 立刻让用户感觉到这一档有多强。
                                    Haptics.commit()
                                })) {
                                ForEach(Haptics.Strength.allCases) { level in
                                    Text(level.label).tag(level)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .accessibilityLabel("震动强度")
                        }
                    }
                    .padding(.horizontal, ThingsMetric.hPad)
                    .padding(.bottom, 4)

                    // 3.6.0：「该收缩的收缩」。缓存时间 / 离线保留 / 待同步
                    // 原来是三个 48pt 行（144pt），全是只读信息，没有任何一项
                    // 能点。压成一行「标签 + 三段数字」，省掉 96pt。
                    // 三段之间用「 · 」分隔，和详情页脚注同一套写法；
                    // 语义没有合并——仍然是三个独立事实，只是并排。
                    //
                    // 3.6.0 修复：这里原来是 body 根 VStack 的 depth-1 子项，
                    // 连同下面「提醒时间 / 错误 / 退出登录」一共 11 个，
                    // 超过 SwiftUI `ViewBuilder.buildBlock` 的 10 参数上限
                    // （CI 会报 `extra argument in call`）。把「数据与缓存」
                    // 这三段收进一个 `VStack(spacing: 0)`，depth-1 子项 11 → 9。
                    // 间距 / 留白 / 文案一个字没动：内部 spacing 0、
                    // 三段各自的内边距原样保留，所以渲染结果与改前一致。
                    VStack(spacing: 0) {
                        ThingsSectionTitle(title: "数据与缓存", compact: true)
                        HStack(spacing: 8) {
                            Text("缓存")
                                .font(ThingsTheme.smallFont())
                                .foregroundColor(ThingsTheme.text)
                            Spacer(minLength: 8)
                            Text(infoLineText)
                                .font(ThingsTheme.numberFont(13))
                                .foregroundColor(ThingsTheme.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .truncationMode(.middle)
                        }
                        .frame(minHeight: 40)
                        .padding(.horizontal, ThingsMetric.hPad)
                        .accessibilityElement(children: .combine)

                        Button {
                            Haptics.select()
                            Task { await toggleReminder() }
                        } label: {
                            HStack {
                                Text("提醒时间")
                                    .font(ThingsTheme.smallFont())
                                    .foregroundColor(ThingsTheme.text)
                                Spacer(minLength: 8)
                                Text(reminderOn ? ThingsReminder.times : "未开启")
                                    .font(ThingsTheme.numberFont(13))
                                    .foregroundColor(reminderOn ? ThingsTheme.accent : ThingsTheme.secondary)
                            }
                            .frame(minHeight: 44)
                            .padding(.horizontal, ThingsMetric.hPad)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if let errorText = errorText {
                        Text(errorText)
                            .font(ThingsTheme.smallFont())
                            .foregroundColor(ThingsTheme.up)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, ThingsMetric.hPad)
                            .padding(.top, 12)
                    }

                    // 3.6.0：退出登录前的 32pt 空隙收到 20pt——它不是分组分隔，
                    // 只是让误触不会刚好落在上一行上，20pt 足够。
                    Button("退出登录") {
                        Haptics.commit()
                        Task { await session.logout() }
                    }
                    .font(ThingsTheme.actionFont())
                    .foregroundColor(ThingsTheme.up)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 20)
                    .padding(.bottom, 20)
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

    /// 缓存时间 · 离线保留 · 待同步，三段并成一行。
    /// 拆开写是因为这三个值各自来自不同来源（`OfflineStatus` / 常量 / UserDefaults），
    /// 拼在 View 里会变成一个没法单独读的长表达式。
    private var infoLineText: String {
        let offlineText = "\(ResponseCache.maxTotalBytes / (1024 * 1024)) MB"
        let syncText = pendingDrafts > 0 ? "\(pendingDrafts) 条草稿" : "0 条草稿"
        return "\(cacheText) · 离线 \(offlineText) · 待同步 \(syncText)"
    }

    private func loadCapital() async {
        do {
            let account = try await api.account()
            await MainActor.run { capital = account.initialCapital }
        } catch {
            await MainActor.run { errorText = thingsErrorText(error) }
        }
    }

    private func saveCapital(_ value: Double) async {
        guard value >= 0 else {
            errorText = "请输入不小于 0 的本金"
            return
        }
        savingCapital = true
        do {
            let updated = try await api.setAccountCapital(value)
            await MainActor.run {
                capital = updated.initialCapital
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

    private func saveRiskPct(_ value: Double) {
        guard value > 0, value <= 100 else {
            errorText = "风险比例需在 0–100 之间（1.0 = 1%）"
            return
        }
        ThingsRules.setRiskPct(value)
        riskPct = value
        errorText = nil
    }

    private func saveRiskCap(_ value: Double) {
        guard value > 0 else {
            errorText = "请输入大于 0 的风险额上限"
            return
        }
        ThingsRules.setRiskCap(value)
        riskCap = value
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
