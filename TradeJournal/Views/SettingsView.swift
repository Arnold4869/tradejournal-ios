import SwiftUI

/// Settings: server address, theme picker (2×3 grid + two colour pickers),
/// about, manual update check, sign out.
struct SettingsView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var themeStore: ThemeStore
    @EnvironmentObject private var updates: UpdateChecker
    @Environment(\.theme) private var theme

    @State private var serverDraft: String = ""

    @State private var notice: Notice?
    @State private var showUpdateSheet: UpdateInfo?
    @State private var keys: [APIKeyInfo] = []
    @State private var keysLoading = true
    @State private var keyError: String?
    @State private var revoking = false

    /// SwiftUI honours only one .alert per view level, so signing out and
    /// revoking a key share a single alert driven by this enum. Two separate
    /// .alert modifiers meant one of them silently never fired.
    private enum Confirm: Identifiable {
        case logout
        case revoke(APIKeyInfo)

        var id: String {
            switch self {
            case .logout: return "logout"
            case .revoke(let key): return "revoke-\(key.id)"
            }
        }
    }
    @State private var confirm: Confirm?

    private let gridColumns = [GridItem(.flexible(), spacing: 12),
                               GridItem(.flexible(), spacing: 12),
                               GridItem(.flexible(), spacing: 12)]

    /// 2.0.0：设置不再是 Tab，从概览页齿轮 push 进来（`embedInStack: false`）；
    /// 默认 true 保持独立展示能力。
    private let embedInStack: Bool

    init(embedInStack: Bool = true) {
        self.embedInStack = embedInStack
    }

    var body: some View {
        Group {
            if embedInStack {
                NavigationView {
                    settingsBody
                }
                .navigationViewStyle(StackNavigationViewStyle())
            } else {
                settingsBody
            }
        }
    }

    private var settingsBody: some View {
            PageScroll {
                // 1.22.0：7 个分区收窄成 5 个（原来往下要滑很久）。
                // 合并 ≠ 删功能：每一项原来能做的操作都还在、还能点，
                // 只是把同主题的东西放进同一个分区。
                // 1「账户」← 服务器 + 登录凭证（都是连服务器用的：
                //   地址 → 密钥 → 登录状态，保持原有逻辑顺序）。
                TJSection(SectionHeader(1, "账户", subtitle: "服务器地址 · 登录凭证")) {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 12) {
                            FormField("地址", placeholder: SessionStore.defaultServer, text: $serverDraft)
                            HStack(spacing: 8) {
                                Button(action: saveServer) {
                                    Text("保存地址")
                                }
                                .buttonStyle(SecondaryButtonStyle())
                                Button(action: {
                                    serverDraft = SessionStore.defaultServer
                                }) {
                                    Text("恢复默认")
                                }
                                .buttonStyle(SecondaryButtonStyle())
                            }
                            Text("改地址后需要重新登录；令牌与地址绑定，不会自动迁移。")
                                .font(.system(size: 11))
                                .foregroundColor(theme.ink3)
                                .fixedSize(horizontal: false, vertical: true)
                            if let notice = notice {
                                InlineNotice(notice.message, isError: notice.isError)
                            }
                        }
                    }

                    FloatingCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 6) {
                                Text("保持登录")
                                    .font(.system(size: 13))
                                    .foregroundColor(theme.ink)
                                Spacer(minLength: 0)
                                Text(session.prefersLongLived ? "长期密钥" : "7 天")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(session.prefersLongLived ? theme.accent : theme.ink3)
                            }
                            Text(session.prefersLongLived
                                 ? "当前用长期密钥登录，不会过期。退出登录后仍保持这个选择。"
                                 : "当前是 7 天会话，到期需要重新输入口令。退出后用「保持登录」可改为长期密钥。")
                                .font(.system(size: 11))
                                .foregroundColor(theme.ink3)
                                .fixedSize(horizontal: false, vertical: true)

                            Hairline()

                            CardTitle("这台服务器上的密钥")
                            if keysLoading {
                                Text("正在读取…")
                                    .font(.system(size: 11))
                                    .foregroundColor(theme.ink3)
                            } else if let message = keyError {
                                InlineNotice(message, isError: true)
                            } else if keys.isEmpty {
                                Text("还没有长期密钥。")
                                    .font(.system(size: 11))
                                    .foregroundColor(theme.ink3)
                            } else {
                                ForEach(keys) { key in
                                    keyRow(key)
                                    if key.id != keys.last?.id {
                                        Hairline()
                                    }
                                }
                            }

                            Button(action: loadKeys) {
                                Text("刷新列表")
                            }
                            .buttonStyle(SecondaryButtonStyle())
                        }
                    }
                }

                // 2 统计：从原来的第 3 提到第 2——老板点开它的频率比策略高。
                // push 目标传 `embedInStack: false`：设置页自己已经有一层
                // NavigationView，再包一层会把返回按钮吞掉。
                TJSection(SectionHeader(2, "统计", subtitle: "盈亏曲线 / 月度对比")) {
                    FloatingCard(padding: 0) {
                        NavigationLink(destination: StatsView(embedInStack: false).environmentObject(session)) {
                            HStack(alignment: .center, spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("交易统计")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(theme.ink)
                                    Text("胜率、期望 R、盈亏分布与月度曲线")
                                        .font(.system(size: 11))
                                        .foregroundColor(theme.ink3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(theme.ink3.opacity(0.6))
                            }
                            .padding(TJLayout.cardPadding)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 3 策略：内容不变，编号从 2 改 3。
                TJSection(SectionHeader(3, "策略")) {
                    FloatingCard(padding: 0) {
                        NavigationLink(destination: StrategyListView().environmentObject(session)) {
                            HStack(alignment: .center, spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("策略管理")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(theme.ink)
                                    Text("查看、修改每一套策略的买点与自检清单")
                                        .font(.system(size: 11))
                                        .foregroundColor(theme.ink3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(theme.ink3.opacity(0.6))
                            }
                            .padding(TJLayout.cardPadding)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 4 外观 ← 原来的「主题」，内容不变。
                TJSection(SectionHeader(4, "外观")) {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 14) {
                            LazyVGrid(columns: gridColumns, spacing: 12) {
                                ForEach(ThemeCatalog.all) { candidate in
                                    themeCell(candidate)
                                }
                            }
                            Hairline()
                            ColorPicker("自定义底色", selection: Binding(
                                get: { themeStore.customGround },
                                set: { themeStore.customGround = $0 }), supportsOpacity: false)
                            ColorPicker("自定义强调色", selection: Binding(
                                get: { themeStore.customAccent },
                                set: { themeStore.customAccent = $0 }), supportsOpacity: false)
                            if themeStore.hasCustomColors {
                                Button(action: {
                                    themeStore.resetCustomColors()
                                }) {
                                    Text("恢复预设配色")
                                }
                                .buttonStyle(SecondaryButtonStyle())
                            }
                        }
                    }
                }

                // 5 关于 ← 「版本」+「关于」合并进同一张卡（不开二级页）。
                // 检查更新、更新状态、版本说明原文全保留。
                TJSection(SectionHeader(5, "关于")) {
                    FloatingCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("当前版本")
                                    .font(.system(size: 13))
                                    .foregroundColor(theme.ink2)
                                Spacer()
                                NumText(updates.currentVersionText, size: 14, weight: .medium)
                            }
                            updateStatusRow
                            Button(action: {
                                Task {
                                    await updates.checkNow()
                                    if case .available(let info) = updates.status {
                                        showUpdateSheet = info
                                    }
                                }
                            }) {
                                HStack(spacing: 8) {
                                    if case .checking = updates.status {
                                        ProgressView()
                                            .progressViewStyle(CircularProgressViewStyle(tint: theme.accent))
                                    }
                                    Text("检查更新")
                                }
                            }
                            .buttonStyle(SecondaryButtonStyle())

                            Hairline()

                            Text("交易日志")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(theme.ink)
                            Text("立项时冻结计划原文，平仓后对照「当时的我」。所有盈亏与 R 由服务端按实际成交计算。")
                                .font(.system(size: 12, design: .serif))
                                .foregroundColor(theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                            Text("数据只存在你自己的服务器上。")
                                .font(.system(size: 11))
                                .foregroundColor(theme.ink3)
                        }
                    }
                }

                TJSectionGroup {
                    Button(action: {
                        confirm = .logout
                    }) {
                        Text("退出登录")
                    }
                    .buttonStyle(DestructiveButtonStyle())
                }
            }
            .navigationBarTitle("设置", displayMode: .large)
            .onAppear {
                if serverDraft.isEmpty {
                    serverDraft = session.serverText
                }
                loadKeys()
            }
            .alert(item: $confirm) { action in
                switch action {
                case .logout:
                    return Alert(
                        title: Text("退出登录？"),
                        message: Text(session.prefersLongLived
                                      ? "这把长期密钥会从本机删除并在服务器上吊销，下次需要重新输入口令。"
                                      : "令牌会从本机删除，下次需要重新输入口令。"),
                        primaryButton: .destructive(Text("退出")) {
                            Task { await session.logout() }
                        },
                        secondaryButton: .cancel(Text("取消")))
                case .revoke(let key):
                    return Alert(
                        title: Text("吊销这把密钥？"),
                        message: Text("用「\(key.label.isEmpty ? "未命名" : key.label)」登录的设备会立刻退出，需要重新输入口令。"),
                        primaryButton: .destructive(Text("吊销")) {
                            performRevoke(key)
                        },
                        secondaryButton: .cancel(Text("取消")))
                }
            }
            .sheet(item: $showUpdateSheet) { info in
                UpdatePromptView(info: info,
                                 currentVersionText: updates.currentVersionText) {
                    showUpdateSheet = nil
                    updates.markUpdateSeen(tag: info.tag)
                }
                .environment(\.theme, theme)
            }
    }

    @ViewBuilder
    private var updateStatusRow: some View {
        switch updates.status {
        case .idle:
            HStack(spacing: 8) {
                Text("未检查")
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink3)
                Spacer()
                if updates.hasUnseenUpdate {
                    Circle()
                        .fill(theme.up)
                        .frame(width: 7, height: 7)
                }
            }
        case .checking:
            Text("正在检查…")
                .font(.system(size: 12))
                .foregroundColor(theme.ink3)
        case .upToDate(let version):
            HStack(spacing: 8) {
                Text("已是最新（\(version.display)）")
                    .font(.system(size: 12))
                    .foregroundColor(theme.down)
                Spacer()
            }
        case .available(let info):
            HStack(spacing: 8) {
                Circle()
                    .fill(theme.up)
                    .frame(width: 7, height: 7)
                Text("发现新版本 \(info.displayVersion)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(theme.up)
                Spacer()
                Button("查看") {
                    showUpdateSheet = info
                }
                .font(.system(size: 12))
                .foregroundColor(theme.accent)
            }
        case .failed(let message):
            Text(message)
                .font(.system(size: 12))
                .foregroundColor(theme.up)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func themeCell(_ candidate: Theme) -> some View {
        let selected = themeStore.themeID == candidate.id
        return Button(action: {
            themeStore.themeID = candidate.id
        }) {
            VStack(spacing: 6) {
                HStack(spacing: 0) {
                    Rectangle().fill(candidate.ground).frame(height: 26)
                    Rectangle().fill(candidate.card).frame(height: 26)
                    Rectangle().fill(candidate.accent).frame(height: 26)
                }
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                HStack(spacing: 3) {
                    Text(candidate.name)
                        .font(.system(size: 10))
                        .foregroundColor(theme.ink2)
                        .lineLimit(1)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(theme.accent)
                    }
                }
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? theme.accent.opacity(0.10) : Color.clear)
            )
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func saveServer() {
        let trimmed = serverDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let _ = SessionStore.normalize(trimmed) else {
            notice = .error("地址格式不正确，需要 http://主机:端口")
            return
        }
        session.updateServer(trimmed)
        notice = .info("地址已保存。如果换了服务器，请退出后重新登录。")
    }

    // MARK: API keys

    private func keyRow(_ key: APIKeyInfo) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(key.label.isEmpty ? "未命名" : key.label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(theme.ink)
                Text([key.prefix + "…",
                      key.lastUsedAt == nil ? "从未使用" : "最后使用 \(key.lastUsedAt ?? "")"]
                        .joined(separator: " · "))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(theme.ink3)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(action: {
                revoke(key)
            }) {
                Text("吊销")
                    .font(.system(size: 11))
                    .foregroundColor(theme.down)
            }
            .disabled(revoking)
        }
    }

    private func loadKeys() {
        keysLoading = true
        keyError = nil
        Task {
            do {
                let loaded = try await session.api.apiKeys()
                await MainActor.run {
                    keys = loaded
                    keysLoading = false
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    keyError = message
                    keysLoading = false
                }
            }
        }
    }

    /// Revoking is how a lost or sold phone gets cut off, so the prompt says
    /// plainly what happens rather than asking a generic "are you sure".
    private func revoke(_ key: APIKeyInfo) {
        confirm = .revoke(key)
    }

    private func performRevoke(_ key: APIKeyInfo) {
        revoking = true
        Task {
            do {
                try await session.api.revokeAPIKey(id: key.id)
                let loaded = try await session.api.apiKeys()
                await MainActor.run {
                    keys = loaded
                    revoking = false
                    notice = .info("密钥已吊销")
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    revoking = false
                    notice = .error(message)
                }
            }
        }
    }
}

// MARK: - Update prompt

/// The update dialog. It spells out the 7-day free-signing reality: the app
/// cannot update itself, so the user must re-sideload the new IPA.
struct UpdatePromptView: View {
    @Environment(\.theme) private var theme

    var info: UpdateInfo
    /// Passed in explicitly rather than read from the environment: a sheet
    /// presented from inside a NavigationView does not always inherit
    /// environment objects, and a missing one is a hard crash at runtime.
    var currentVersionText: String
    var onClose: () -> Void

    var body: some View {
        PageScroll {
            TJSectionGroup {
                FloatingCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("发现新版本 \(info.displayVersion)")
                            .font(.system(size: 25, weight: .semibold))
                            .foregroundColor(theme.ink)
                        Text("当前版本 \(currentVersionText)")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(theme.ink3)
                        if !info.notes.isEmpty {
                            Hairline()
                            Text(info.notes)
                                .font(.system(size: 13, design: .serif))
                                .foregroundColor(theme.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                                .lineLimit(12)
                        }
                    }
                }

                FloatingCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("关于升级方式")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(theme.ink)
                        Text("这个 App 用免费证书签名，有效期只有 7 天，无法在 App 内自动更新。请下载新的安装包，用原来的方式重新侧载，覆盖安装不会丢失数据（数据都在服务器上）。")
                            .font(.system(size: 12))
                            .foregroundColor(theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                FloatingCard {
                    VStack(alignment: .leading, spacing: 10) {
                        if let url = info.downloadURL {
                            Link(destination: url) {
                                Text("去下载")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(theme.card)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(
                                        RoundedRectangle(cornerRadius: TJLayout.cardRadius, style: .continuous)
                                            .fill(theme.accent)
                                    )
                            }
                        } else {
                            Text("这个版本没有提供下载链接，请到 release 页面查看。")
                                .font(.system(size: 12))
                                .foregroundColor(theme.ink3)
                        }
                        if let release = info.releaseURL, release != info.downloadURL {
                            Link(destination: release) {
                                Text("查看 release 说明")
                                    .font(.system(size: 13))
                                    .foregroundColor(theme.accent)
                            }
                        }
                        Button(action: {
                            // Only the callback dismisses. Mixing it with
                            // presentationMode on a nested sheet left the sheet
                            // stuck open, which is how the app became unusable.
                            onClose()
                        }) {
                            Text("以后再说")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                }
            }
        }
        .background(theme.ground.ignoresSafeArea())
    }
}
