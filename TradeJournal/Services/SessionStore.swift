import Foundation
import Security

// MARK: - Keychain

/// Minimal Keychain wrapper. The session token is the only secret stored; the
/// server address and theme live in UserDefaults.
enum Keychain {
    private static let service = "com.arnold.TradeJournal.session"

    static func save(_ value: String, account: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        return status == errSecSuccess
    }

    static func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - SessionStore

enum AuthState: Equatable {
    case checking
    case signedOut
    case signedIn
}

/// Owns the token, the server address and the authenticated state. The APIClient
/// instance is shared with every view through the environment, so a 401 on any
/// request can drop the session exactly once.
final class SessionStore: ObservableObject {
    private enum Keys {
        static let server = "tj.server"
        static let longLived = "tj.longLived"
    }

    static let defaultServer = "http://192.168.1.28:4900"
    private static let tokenAccount = "token"

    let api: APIClient
    private let defaults: UserDefaults

    @Published private(set) var state: AuthState = .checking
    @Published var serverText: String
    @Published private(set) var lastLoginError: String?

    /// Whether the last login asked for a permanent key. The login screen binds
    /// to this, so it must be @Published or the switch would not move.
    /// Defaults to true: a fresh install should not expire in a week.
    @Published var prefersLongLived: Bool {
        didSet { defaults.set(prefersLongLived, forKey: Keys.longLived) }
    }

    init(api: APIClient = APIClient(), defaults: UserDefaults = .standard) {
        self.api = api
        self.defaults = defaults
        self.serverText = defaults.string(forKey: Keys.server) ?? SessionStore.defaultServer
        self.prefersLongLived = defaults.object(forKey: Keys.longLived) as? Bool ?? true
        let token = Keychain.read(account: SessionStore.tokenAccount)
        self.api.token = token
        self.api.baseURL = SessionStore.normalize(serverText)
        self.api.onUnauthorized = { [weak self] in
            self?.handleUnauthorized()
        }
    }

    var hasStoredToken: Bool {
        let token = Keychain.read(account: SessionStore.tokenAccount) ?? ""
        return !token.isEmpty
    }

    var serverURL: URL? {
        return SessionStore.normalize(serverText)
    }

    // MARK: Launch

    /// Called once at launch: validates a stored token against `/me`.
    /// Only a genuine 401 signs the user out — a dead server or a bad response
    /// must not throw away a still-valid 7-day token.
    func bootstrap() async {
        guard hasStoredToken else {
            await setState(.signedOut)
            return
        }
        api.token = Keychain.read(account: SessionStore.tokenAccount)
        api.baseURL = SessionStore.normalize(serverText)
        do {
            _ = try await api.me()
            await setState(.signedIn)
        } catch {
            if let apiError = error as? APIError, apiError.isUnauthorized {
                clearToken()
                await setState(.signedOut)
            } else {
                await setState(.signedIn)
            }
        }
    }

    // MARK: Login / logout

    /// Signs in. `longLived` asks the server for a permanent API key, so the
    /// user does not have to re-enter the password every 7 days. The choice is
    /// remembered so the next login pre-ticks the same box.
    func login(password: String, longLived: Bool) async throws {
        guard let url = SessionStore.normalize(serverText) else {
            throw APIError.badURL
        }
        defaults.set(longLived, forKey: Keys.longLived)
        let response = try await api.login(server: url,
                                          password: password,
                                          longLived: longLived,
                                          label: "我的 iPhone")
        guard !response.token.isEmpty else {
            throw APIError.server(status: 200, message: "服务器没有返回登录凭证")
        }
        _ = Keychain.save(response.token, account: SessionStore.tokenAccount)
        api.token = response.token
        api.baseURL = url
        defaults.set(serverText, forKey: Keys.server)
        await setState(.signedIn)
    }

    func logout() async {
        // Local state is cleared first and unconditionally. A server that is
        // slow, unreachable or already forgot the token must never leave the
        // user stuck signed in on a device they are trying to sign out of.
        let pending = api.token
        clearToken()
        // 登出就把离线缓存一起清掉：这是可再生的副本，留着只会让下一个
        // 登录的人看到上一个人的计划。
        ResponseCache.shared.clear()
        OfflineStatus.shared.clear()
        await setState(.signedOut)
        guard let token = pending else { return }

        // Server-side cleanup runs after the UI has already switched away, so a
        // timeout costs nothing. Passing the token explicitly avoids putting a
        // stale credential back on the shared client mid-flight.
        do {
            try await api.logout(token: token)
        } catch {
            // Nothing to recover: the credential is gone locally either way.
        }
    }

    func updateServer(_ text: String) {
        serverText = text
        defaults.set(text, forKey: Keys.server)
        api.baseURL = SessionStore.normalize(text)
    }

    func handleUnauthorized() {
        clearToken()
        // 401 也会走到这里（APIClient 里已经清过一次，这里再清一次是幂等的）：
        // 宁可多删一个空目录，也不能让失效令牌的数据留在盘上。
        ResponseCache.shared.clear()
        OfflineStatus.shared.clear()
        state = .signedOut
    }

    private func clearToken() {
        Keychain.delete(account: SessionStore.tokenAccount)
        api.token = nil
    }

    private func setState(_ newState: AuthState) async {
        if Thread.isMainThread {
            state = newState
        } else {
            await MainActor.run {
                state = newState
            }
        }
    }

    // MARK: URL normalisation

    /// Accepts "192.168.1.28:4900", "http://host:4900/" or a full URL and
    /// returns a clean scheme+host+port(+path) URL without trailing slash.
    static func normalize(_ text: String) -> URL? {
        var raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            return nil
        }
        if !raw.contains("://") {
            raw = "http://" + raw
        }
        while raw.hasSuffix("/") {
            raw.removeLast()
        }
        guard var components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else {
            return nil
        }
        components.scheme = scheme
        components.query = nil
        components.fragment = nil
        return components.url
    }
}
