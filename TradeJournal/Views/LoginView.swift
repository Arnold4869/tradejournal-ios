import SwiftUI

/// First screen. Server address + password, token saved to the Keychain and
/// the address to UserDefaults (handled by SessionStore).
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
            VStack(alignment: .leading, spacing: TJLayout.cardSpacing) {
                header

                FloatingCard {
                    VStack(alignment: .leading, spacing: 14) {
                        CardTitle("登录")
                        FormField("服务器地址", placeholder: SessionStore.defaultServer,
                                  text: Binding(get: { session.serverText },
                                                set: { session.updateServer($0) }),
                                  keyboard: .URL)
                        Text("局域网地址，例如 http://192.168.1.28:4900")
                            .font(.system(size: 11))
                            .foregroundColor(theme.ink3)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("口令")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(theme.ink3)
                            SecureField("访问口令", text: $password)
                                .font(.system(size: 13))
                                .textContentType(.password)
                                .focused($focused, equals: .password)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 9)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(theme.ground)
                                )
                                .onSubmit {
                                    submit()
                                }
                        }

                        // Without this the server hands out a 7-day token and the
                        // user has to type the password again every week.
                        Toggle(isOn: Binding(get: { session.prefersLongLived },
                                             set: { session.prefersLongLived = $0 })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("保持登录")
                                    .font(.system(size: 13))
                                    .foregroundColor(theme.ink)
                                Text("用长期密钥登录，不会过期；关闭则 7 天后需重新输入口令")
                                    .font(.system(size: 11))
                                    .foregroundColor(theme.ink3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .toggleStyle(SwitchToggleStyle(tint: theme.accent))

                        if let errorMessage = errorMessage {
                            InlineNotice(errorMessage, isError: true)
                        }

                        Button(action: submit) {
                            HStack(spacing: 8) {
                                if isSubmitting {
                                    ProgressView()
                                        .progressViewStyle(CircularProgressViewStyle(tint: theme.card))
                                }
                                Text(isSubmitting ? "正在登录…" : "登录")
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(isSubmitting || password.isEmpty)
                        .opacity(isSubmitting || password.isEmpty ? 0.6 : 1.0)
                    }
                }

                footer
            }
            .padding(.horizontal, TJLayout.cardMargin)
            .padding(.top, 40)
            .padding(.bottom, 32)
        }
        .background(theme.ground.ignoresSafeArea())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("交易日志")
                .font(.system(size: 25, weight: .semibold))
                .foregroundColor(theme.ink)
            Text("立项时写下理由，平仓后对照原文复盘")
                .font(.system(size: 13, design: .serif))
                .foregroundColor(theme.ink2)
        }
        .padding(.bottom, TJLayout.sectionGap - TJLayout.cardSpacing)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("口令只用于换取 7 天有效的访问令牌，令牌保存在系统钥匙串。")
                .font(.system(size: 11))
                .foregroundColor(theme.ink3)
            Text("当前版本 \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0")")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(theme.ink3)
        }
        .padding(.top, TJLayout.sectionGap - TJLayout.cardSpacing)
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
