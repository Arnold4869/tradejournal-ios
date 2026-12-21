import SwiftUI

/// 设置：账户（服务器地址 + 登录凭证 + 长期密钥）、策略、外观、关于、退出。
/// 2.0.0 起从概览页齿轮进入；统计回到主 Tab，不再藏在这里。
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
            TJSec("账户", subtitle: "服务器地址 · 登录凭证") {
                TJCard {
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
                            .font(TJType.caption())
                            .foregroundColor(theme.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                        if let notice = notice {
                            TJNotice(notice.message, isError: notice.isError)
                        }
                    }
                }

                TJCard {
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

                        TJDivider()

                        TJCardTitle("这台服务器上的密钥")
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
                                    if pair.offset > 0 { TJDivider() }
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
            }

            TJSec("策略") {
                TJCard(padding: 0) {
                    NavigationLink(destination: StrategyListView().environmentObject(session)) {
                        HStack(alignment: .center, spacing: TJSpace.sm) {
                            VStack(alignment: .leading, spacing: TJSpace.xxs + 1) {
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
                        .padding(TJSpace.lg)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            TJSec("外观") {
                TJCard {
                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        LazyVGrid(columns: gridColumns, spacing: TJSpace.sm) {
                            ForEach(ThemeCatalog.all) { candidate in
                                themeCell(candidate)
                            }
                        }
                        TJDivider()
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
            }

            TJSec("关于") {
                TJCard {
                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("当前版本")
                                .font(TJType.subhead())
                                .foregroundColor(theme.ink2)
                            Spacer()
                            TJNum(updates.currentVersionText, size: 14, weight: .medium)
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

                        TJDivider()

                        Text("交易日志")
                            .font(TJType.subheadMedium())
                            .foregroundColor(theme.ink)
                        Text("立项时冻结计划原文，平仓后对照「当时的我」。所有盈亏与 R 由服务端按实际成交计算。")
                            .font(TJType.serif())
                            .foregroundColor(theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("数据只存在你自己的服务器上。")
                            .font(TJType.caption())
                            .foregroundColor(theme.ink3)
                    }
                }
            }

            Button(action: {
                confirm = .logout
            }) {
                Text("退出登录")
            }
            .buttonStyle(TJDangerButtonStyle())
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
                    Circle()
                        .fill(theme.up)
                        .frame(width: 7, height: 7)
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
                Circle()
                    .fill(theme.up)
                    .frame(width: 7, height: 7)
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
            VStack(spacing: TJSpace.xs + 1) {
                HStack(spacing: 0) {
                    Rectangle().fill(candidate.ground).frame(height: 26)
                    Rectangle().fill(candidate.card).frame(height: 26)
                    Rectangle().fill(candidate.accent).frame(height: 26)
                }
                .clipShape(RoundedRectangle(cornerRadius: TJRadius.sm, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: TJRadius.sm, style: .continuous)
                        .stroke(theme.divider, lineWidth: 0.5)
                )
                HStack(spacing: 3) {
                    Text(candidate.name)
                        .font(TJType.caption())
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
                RoundedRectangle(cornerRadius: TJRadius.sm + 2, style: .continuous)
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

    private func keyRow(_ key: APIKeyInfo) -> some View {
        return HStack(alignment: .top, spacing: TJSpace.sm) {
            VStack(alignment: .leading, spacing: TJSpace.xxs) {
                Text(key.label.isEmpty ? "未命名" : key.label)
                    .font(TJType.subheadMedium())
                    .foregroundColor(theme.ink)
                Text([key.prefix + "…",
                      key.lastUsedAt == nil ? "从未使用" : "最后使用 \(key.lastUsedAt ?? "")"]
                        .joined(separator: " · "))
                    .font(TJType.number(11, weight: .regular))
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
            TJCard {
                VStack(alignment: .leading, spacing: TJSpace.sm) {
                    Text("发现新版本 \(info.displayVersion)")
                        .font(TJType.title())
                        .foregroundColor(theme.ink)
                    Text("当前版本 \(currentVersionText)")
                        .font(TJType.number(12, weight: .regular))
                        .foregroundColor(theme.ink3)
                    if !info.notes.isEmpty {
                        TJDivider()
                        Text(info.notes)
                            .font(TJType.serif())
                            .foregroundColor(theme.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                            .lineLimit(12)
                    }
                }
            }

            TJCard {
                VStack(alignment: .leading, spacing: TJSpace.sm) {
                    Text("关于升级方式")
                        .font(TJType.subheadMedium())
                        .foregroundColor(theme.ink)
                    Text("这个 App 用免费证书签名，有效期只有 7 天，无法在 App 内自动更新。请下载新的安装包，用原来的方式重新侧载，覆盖安装不会丢失数据（数据都在服务器上）。")
                        .font(TJType.subhead())
                        .foregroundColor(theme.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            TJCard {
                VStack(alignment: .leading, spacing: TJSpace.sm + 2) {
                    if let url = info.downloadURL {
                        Link(destination: url) {
                            Text("去下载")
                                .font(TJType.bodyMedium())
                                .foregroundColor(theme.card)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(
                                    RoundedRectangle(cornerRadius: TJRadius.md, style: .continuous)
                                        .fill(theme.accent)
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
