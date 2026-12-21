import SwiftUI

/// 设置：账户（服务器地址 + 登录凭证 + 长期密钥）、策略、外观、关于、退出。
/// 2.1.0 起从概览页齿轮进入；统计是主 Tab。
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

    private let embedInStack: Bool

    init(embedInStack: Bool = true) {
        self.embedInStack = embedInStack
    }

    private let gridColumns = [GridItem(.flexible(), spacing: TJSpace.sm),
                               GridItem(.flexible(), spacing: TJSpace.sm),
                               GridItem(.flexible(), spacing: TJSpace.sm)]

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
        TJPage {
            TJBand("账户", subtitle: "服务器地址 · 登录凭证")
            TJSpan(padding: TJSpace.page, bottomRule: true) {
                VStack(alignment: .leading, spacing: TJSpace.md) {
                    TJField("地址", placeholder: SessionStore.defaultServer, text: $serverDraft)
                    HStack(spacing: TJSpace.sm) {
                        Button(action: saveServer) {
                            Text("保存地址")
                        }
                        .buttonStyle(TJSecondaryButtonStyle())
                        Button(action: {
                            serverDraft = SessionStore.defaultServer
                        }) {
                            Text("恢复默认")
                        }
                        .buttonStyle(TJSecondaryButtonStyle())
                    }
                    Text("改地址后需要重新登录；令牌与地址绑定，不会自动迁移。")
                        .font(TJType.micro())
                        .foregroundColor(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                    if let notice = notice {
                        TJNotice(notice.message, isError: notice.isError)
                    }
                }
            }

            TJSpan(padding: TJSpace.page, bottomRule: true) {
                VStack(alignment: .leading, spacing: TJSpace.md) {
                    HStack(spacing: 6) {
                        Text("保持登录")
                            .font(TJType.subhead())
                            .foregroundColor(theme.ink)
                        Spacer(minLength: 0)
                        Text(session.prefersLongLived ? "长期密钥" : "7 天")
                            .font(TJType.number(11, weight: .regular))
                            .foregroundColor(session.prefersLongLived ? theme.accent : theme.ink3)
                    }
                    Text(session.prefersLongLived
                         ? "当前用长期密钥登录，不会过期。退出登录后仍保持这个选择。"
                         : "当前是 7 天会话，到期需要重新输入口令。退出后用「保持登录」可改为长期密钥。")
                        .font(TJType.caption())
                        .foregroundColor(theme.ink3)
                        .fixedSize(horizontal: false, vertical: true)

                    TJRule()

                    Text("这台服务器上的密钥")
                        .font(TJType.label())
                        .tracking(0.4)
                        .foregroundColor(theme.ink3)
                    if keysLoading {
                        Text("正在读取…")
                            .font(TJType.caption())
                            .foregroundColor(theme.ink3)
                    } else if let message = keyError {
                        TJNotice(message, isError: true)
                    } else if keys.isEmpty {
                        Text("还没有长期密钥。")
                            .font(TJType.caption())
                            .foregroundColor(theme.ink3)
                    } else {
                        VStack(alignment: .leading, spacing: TJSpace.sm) {
                            ForEach(Array(keys.enumerated()), id: \.element.id) { pair in
                                if pair.offset > 0 { TJRule() }
                                keyRow(pair.element)
                            }
                        }
                    }

                    Button(action: loadKeys) {
                        Text("刷新列表")
                    }
                    .buttonStyle(TJSecondaryButtonStyle())
                }
            }

            TJBand("策略", subtitle: "买点条件 · 止损规则 · 心理自检")
            TJList {
                NavigationLink(destination: StrategyListView().environmentObject(session)) {
                    HStack(alignment: .center, spacing: TJSpace.sm) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("策略管理")
                                .font(TJType.bodyMedium())
                                .foregroundColor(theme.ink)
                            Text("查看、修改每一套策略的买点与自检清单")
                                .font(TJType.caption())
                                .foregroundColor(theme.ink3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(theme.ink3)
                    }
                    .padding(.horizontal, TJSpace.page)
                    .padding(.vertical, TJSpace.rowV)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            TJBand("外观", subtitle: "三套主题 · 可自定义底色与强调色")
            TJSpan(padding: TJSpace.page, bottomRule: true) {
                VStack(alignment: .leading, spacing: TJSpace.md) {
                    LazyVGrid(columns: gridColumns, spacing: TJSpace.sm) {
                        ForEach(ThemeCatalog.all) { candidate in
                            themeCell(candidate)
                        }
                    }
                    TJRule()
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
                        .buttonStyle(TJSecondaryButtonStyle())
                    }
                }
            }

            TJBand("关于", subtitle: "版本 · 更新检查")
            TJSpan(padding: TJSpace.page, bottomRule: true) {
                VStack(alignment: .leading, spacing: TJSpace.md) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("当前版本")
                            .font(TJType.subhead())
                            .foregroundColor(theme.ink2)
                        Spacer()
                        TJNum(updates.currentVersionText, size: 13, weight: .medium)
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
                        HStack(spacing: TJSpace.sm) {
                            if case .checking = updates.status {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: theme.accent))
                            }
                            Text("检查更新")
                        }
                    }
                    .buttonStyle(TJSecondaryButtonStyle())

                    TJRule()

                    Text("交易日志")
                        .font(TJType.subheadMedium())
                        .foregroundColor(theme.ink)
                    Text("立项时冻结计划原文，平仓后对照「当时的我」。所有盈亏与 R 由服务端按实际成交计算。")
                        .font(TJType.readingSmall())
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("数据只存在你自己的服务器上。")
                        .font(TJType.micro())
                        .foregroundColor(theme.ink3)
                }
            }

            Button(action: {
                confirm = .logout
            }) {
                Text("退出登录")
            }
            .buttonStyle(TJDangerButtonStyle())
            .padding(.horizontal, TJSpace.page)
            .padding(.top, TJSpace.md)
            .padding(.bottom, TJSpace.lg)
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
            HStack(spacing: TJSpace.sm) {
                Text("未检查")
                    .font(TJType.subhead())
                    .foregroundColor(theme.ink3)
                Spacer()
                if updates.hasUnseenUpdate {
                    Rectangle()
                        .fill(theme.up)
                        .frame(width: 6, height: 6)
                }
            }
        case .checking:
            Text("正在检查…")
                .font(TJType.subhead())
                .foregroundColor(theme.ink3)
        case .upToDate(let version):
            Text("已是最新（\(version.display)）")
                .font(TJType.subhead())
                .foregroundColor(theme.down)
        case .available(let info):
            HStack(spacing: TJSpace.sm) {
                Rectangle()
                    .fill(theme.up)
                    .frame(width: 6, height: 6)
                Text("发现新版本 \(info.displayVersion)")
                    .font(TJType.subheadMedium())
                    .foregroundColor(theme.up)
                Spacer()
                Button("查看") {
                    showUpdateSheet = info
                }
                .font(TJType.subheadMedium())
                .foregroundColor(theme.accent)
            }
        case .failed(let message):
            Text(message)
                .font(TJType.subhead())
                .foregroundColor(theme.up)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func themeCell(_ candidate: Theme) -> some View {
        let selected = themeStore.themeID == candidate.id
        return Button(action: {
            Haptics.select()
            themeStore.themeID = candidate.id
        }) {
            VStack(spacing: TJSpace.xs) {
                HStack(spacing: 0) {
                    Rectangle().fill(candidate.ground).frame(height: 28)
                    Rectangle().fill(candidate.card).frame(height: 28)
                    Rectangle().fill(candidate.accent).frame(height: 28)
                }
                .overlay(
                    Rectangle().stroke(selected ? theme.accent : theme.divider,
                                       lineWidth: selected ? 2 : 1)
                )
                HStack(spacing: 3) {
                    Text(candidate.name)
                        .font(TJType.micro())
                        .foregroundColor(selected ? theme.ink : theme.ink3)
                        .lineLimit(1)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(theme.accent)
                    }
                }
            }
            .padding(4)
            .background(Rectangle().fill(selected ? theme.accent.opacity(0.08) : Color.clear))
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

    private func keyRow(_ key: APIKeyInfo) -> some View {
        return HStack(alignment: .top, spacing: TJSpace.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(key.label.isEmpty ? "未命名" : key.label)
                    .font(TJType.subheadMedium())
                    .foregroundColor(theme.ink)
                Text([key.prefix + "…",
                      key.lastUsedAt == nil ? "从未使用" : "最后使用 \(key.lastUsedAt ?? "")"]
                        .joined(separator: " · "))
                    .font(TJType.number(10, weight: .regular))
                    .foregroundColor(theme.ink3)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(action: {
                revoke(key)
            }) {
                Text("吊销")
                    .font(TJType.captionMedium())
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

struct UpdatePromptView: View {
    @Environment(\.theme) private var theme

    var info: UpdateInfo
    var currentVersionText: String
    var onClose: () -> Void

    var body: some View {
        TJPage {
            TJBand("发现新版本 \(info.displayVersion)", subtitle: "当前版本 \(currentVersionText)")
            if !info.notes.isEmpty {
                TJSpan(padding: TJSpace.page, bottomRule: true) {
                    Text(info.notes)
                        .font(TJType.reading())
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(12)
                }
            }

            TJBand("关于升级方式")
            TJSpan(padding: TJSpace.page, bottomRule: true) {
                Text("这个 App 用免费证书签名，有效期只有 7 天，无法在 App 内自动更新。请下载新的安装包，用原来的方式重新侧载，覆盖安装不会丢失数据（数据都在服务器上）。")
                    .font(TJType.subhead())
                    .foregroundColor(theme.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            TJSpan(padding: TJSpace.page, bottomRule: true) {
                VStack(alignment: .leading, spacing: TJSpace.sm + 2) {
                    if let url = info.downloadURL {
                        Link(destination: url) {
                            Text("去下载")
                                .font(TJType.bodyMedium())
                                .foregroundColor(theme.card)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(
                                    RoundedRectangle(cornerRadius: TJRadius.control, style: .circular)
                                        .fill(theme.ink)
                                )
                        }
                    } else {
                        Text("这个版本没有提供下载链接，请到 release 页面查看。")
                            .font(TJType.subhead())
                            .foregroundColor(theme.ink3)
                    }
                    if let release = info.releaseURL, release != info.downloadURL {
                        Link(destination: release) {
                            Text("查看 release 说明")
                                .font(TJType.subheadMedium())
                                .foregroundColor(theme.accent)
                        }
                    }
                    Button(action: {
                        onClose()
                    }) {
                        Text("以后再说")
                    }
                    .buttonStyle(TJSecondaryButtonStyle())
                }
            }
        }
        .background(theme.ground.ignoresSafeArea())
    }
}
