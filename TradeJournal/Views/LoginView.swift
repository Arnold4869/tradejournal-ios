import SwiftUI

/// 登录页：服务器地址 + 口令 + 保持登录。逻辑仍由 SessionStore 负责。
struct LoginView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.theme) private var theme

    @State private var password: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?
    @FocusState private var focused: Field?

    private enum Field {
        case server
        case password
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TJSpace.lg) {
                header

                TJCard {
                    VStack(alignment: .leading, spacing: TJSpace.md) {
                        Text("登录")
                            .font(TJType.headline())
                            .foregroundColor(theme.ink)
                        TJField("服务器地址", placeholder: SessionStore.defaultServer,
                                text: Binding(get: { session.serverText },
                                              set: { session.updateServer($0) }),
                                keyboard: .URL,
                                hint: "局域网地址，例如 http://192.168.1.28:4900")

                        VStack(alignment: .leading, spacing: TJSpace.xs + 2) {
                            Text("口令")
                                .font(TJType.captionMedium())
                                .foregroundColor(theme.ink2)
                            SecureField("访问口令", text: $password)
                                .font(TJType.subhead())
                                .textContentType(.password)
                                .focused($focused, equals: .password)
                                .padding(.horizontal, TJSpace.md)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: TJRadius.sm + 2, style: .continuous)
                                        .fill(theme.ground)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: TJRadius.sm + 2, style: .continuous)
                                        .stroke(theme.divider, lineWidth: 0.5)
                                )
                                .onSubmit {
                                    submit()
                                }
                        }

                        Toggle(isOn: Binding(get: { session.prefersLongLived },
                                             set: { session.prefersLongLived = $0 })) {
                            VStack(alignment: .leading, spacing: TJSpace.xxs) {
                                Text("保持登录")
                                    .font(TJType.subhead())
                                    .foregroundColor(theme.ink)
                                Text("用长期密钥登录，不会过期；关闭则 7 天后需重新输入口令")
                                    .font(TJType.caption())
                                    .foregroundColor(theme.ink3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .toggleStyle(SwitchToggleStyle(tint: theme.accent))

                        if let errorMessage = errorMessage {
                            TJNotice(errorMessage, isError: true)
                        }

                        Button(action: submit) {
                            HStack(spacing: TJSpace.sm) {
                                if isSubmitting {
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: theme.card))
                                }
                                Text(isSubmitting ? "正在登录…" : "登录")
                            }
                        }
                        .buttonStyle(TJPrimaryButtonStyle())
                        .disabled(isSubmitting || password.isEmpty)
                        .opacity(isSubmitting || password.isEmpty ? 0.6 : 1.0)
                    }
                }

                footer
            }
            .padding(.horizontal, TJSpace.page)
            .padding(.top, 48)
            .padding(.bottom, 32)
        }
        .background(theme.ground.ignoresSafeArea())
    }

    private var header: some View {
        return VStack(alignment: .leading, spacing: TJSpace.sm) {
            Text("交易日志")
                .font(TJType.display())
                .foregroundColor(theme.ink)
            Text("立项时写下理由，平仓后对照原文复盘")
                .font(TJType.serif())
                .foregroundColor(theme.ink2)
        }
    }

    private var footer: some View {
        return VStack(alignment: .leading, spacing: TJSpace.xs + 2) {
            Text("口令只用于换取 7 天有效的访问令牌，令牌保存在系统钥匙串。")
                .font(TJType.caption())
                .foregroundColor(theme.ink3)
            Text("当前版本 \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0")")
                .font(TJType.number(11, weight: .regular))
                .foregroundColor(theme.ink3)
        }
    }

    private func submit() {
        guard !password.isEmpty else { return }
        guard session.serverURL != nil else {
            errorMessage = "服务器地址格式不正确，需要 http://主机:端口"
            Haptics.warning()
            return
        }
        focused = nil
        isSubmitting = true
        errorMessage = nil
        Haptics.commit()
        let entered = password
        let longLived = session.prefersLongLived
        Task {
            do {
                try await session.login(password: entered, longLived: longLived)
                await MainActor.run {
                    password = ""
                    isSubmitting = false
                    Haptics.success()
                }
            } catch {
                await MainActor.run {
                    errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    isSubmitting = false
                    Haptics.error()
                }
            }
        }
    }
}
