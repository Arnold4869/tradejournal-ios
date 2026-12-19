import Foundation

// MARK: - Version

/// Semantic version: "1.2.0", "v1.2.0", "1.2.0-beta.1" all parse; anything
/// unreadable compares as 0.0.0 so a broken tag never prompts an update.
struct AppVersion: Comparable, Equatable {
    var major: Int
    var minor: Int
    var patch: Int
    var prerelease: String

    static let zero = AppVersion(major: 0, minor: 0, patch: 0, prerelease: "")

    init(major: Int, minor: Int, patch: Int, prerelease: String = "") {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    init(_ text: String) {
        var raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("v") || raw.hasPrefix("V") {
            raw.removeFirst()
        }
        var core = raw
        var pre = ""
        if let dash = raw.firstIndex(of: "-") {
            core = String(raw[raw.startIndex..<dash])
            pre = String(raw[raw.index(after: dash)...])
        }
        let parts = core.split(separator: ".").map { String($0) }
        var numbers: [Int] = []
        for part in parts {
            // Tolerate "1.2.0+build" and non-numeric tails.
            let digits = part.prefix(while: { $0.isNumber })
            numbers.append(Int(digits) ?? 0)
        }
        self.major = numbers.count > 0 ? numbers[0] : 0
        self.minor = numbers.count > 1 ? numbers[1] : 0
        self.patch = numbers.count > 2 ? numbers[2] : 0
        self.prerelease = pre
    }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        // A release (no prerelease suffix) outranks a prerelease of the same core.
        if lhs.prerelease.isEmpty && !rhs.prerelease.isEmpty { return false }
        if !lhs.prerelease.isEmpty && rhs.prerelease.isEmpty { return true }
        return lhs.prerelease < rhs.prerelease
    }

    var display: String {
        if prerelease.isEmpty {
            return "\(major).\(minor).\(patch)"
        }
        return "\(major).\(minor).\(patch)-\(prerelease)"
    }
}

// MARK: - Release payload

struct GitHubAsset: Decodable {
    var name: String
    var browserDownloadURL: String
    var size: Int

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = c.tjValue(String.self, .name, "")
        self.browserDownloadURL = c.tjValue(String.self, .browserDownloadURL, "")
        self.size = c.tjValue(Int.self, .size, 0)
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
        case size
    }
}

struct GitHubRelease: Decodable {
    var tagName: String
    var name: String
    var htmlURL: String
    var body: String
    var publishedAt: String
    var assets: [GitHubAsset]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.tagName = c.tjValue(String.self, .tagName, "")
        self.name = c.tjValue(String.self, .name, "")
        self.htmlURL = c.tjValue(String.self, .htmlURL, "")
        self.body = c.tjValue(String.self, .body, "")
        self.publishedAt = c.tjValue(String.self, .publishedAt, "")
        self.assets = c.tjValue([GitHubAsset].self, .assets, [])
    }

    private enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case htmlURL = "html_url"
        case body
        case publishedAt = "published_at"
        case assets
    }

    /// Direct link to the unsigned IPA, falling back to the release page.
    var ipaURL: URL? {
        let ipa = assets.first(where: { $0.name.lowercased().hasSuffix(".ipa") })
        if let ipa = ipa, let url = URL(string: ipa.browserDownloadURL) {
            return url
        }
        return URL(string: htmlURL)
    }

    var version: AppVersion {
        return AppVersion(tagName.isEmpty ? name : tagName)
    }
}

struct UpdateInfo: Identifiable, Equatable {
    var version: AppVersion
    var tag: String
    var notes: String
    var downloadURL: URL?
    var releaseURL: URL?

    var id: String { return tag }

    var displayVersion: String {
        return tag.isEmpty ? version.display : tag
    }
}

// MARK: - Checker

/// Checks `GET https://api.github.com/repos/Arnold4869/tradejournal-ios/releases/latest`
/// against the `VERSION` file baked into the bundle at build time.
final class UpdateChecker: ObservableObject {
    static let repository = "Arnold4869/tradejournal-ios"
    static let releasesAPI = "https://api.github.com/repos/Arnold4869/tradejournal-ios/releases/latest"

    enum Status: Equatable {
        case idle
        case checking
        case upToDate(AppVersion)
        case available(UpdateInfo)
        case failed(String)
    }

    @Published private(set) var status: Status = .idle
    /// True once a newer release has been seen; drives the settings red dot.
    @Published private(set) var hasUnseenUpdate: Bool = false

    private let session: URLSession
    private var inFlight = false
    private let defaults: UserDefaults

    /// The last tag the user acknowledged. Persisted, because an in-memory flag
    /// resets on every cold start and would re-announce the same release forever.
    private static let seenTagKey = "tj.update.seenTag"

    init(defaults: UserDefaults = .standard) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        self.session = URLSession(configuration: config)
        self.defaults = defaults
    }

    /// Tag the user already said "later" to. Used to keep the red dot off.
    private var seenTag: String {
        return defaults.string(forKey: UpdateChecker.seenTagKey) ?? ""
    }

    /// The `VERSION` file is written into CFBundleShortVersionString by the
    /// build workflow (PlistBuddy), so that key is the single source of truth.
    /// A placeholder left by a local build parses as 0.0.0 and never prompts.
    var currentVersion: AppVersion {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !trimmed.hasPrefix("$(") {
                return AppVersion(trimmed)
            }
        }
        return AppVersion.zero
    }

    var currentVersionText: String {
        return currentVersion.display
    }

    /// Silent launch check: never surfaces an error to the user.
    func checkSilently() async {
        await run(silent: true)
    }

    /// Manual check from Settings: errors are shown.
    func checkNow() async {
        await run(silent: false)
    }

    /// Records the tag so the same release is not announced again after a
    /// relaunch. Passing nil clears it (used by tests and by "check again").
    func markUpdateSeen(tag: String? = nil) {
        hasUnseenUpdate = false
        let resolved = tag ?? currentAvailableTag
        if !resolved.isEmpty {
            defaults.set(resolved, forKey: UpdateChecker.seenTagKey)
        }
    }

    /// Tag of the release currently on offer, or "" when there is none.
    private var currentAvailableTag: String {
        if case .available(let info) = status {
            return info.tag
        }
        return ""
    }

    private func run(silent: Bool) async {
        if inFlight { return }
        inFlight = true
        await setStatus(.checking)
        defer { inFlight = false }

        guard let url = URL(string: UpdateChecker.releasesAPI) else {
            await setStatus(silent ? .idle : .failed("更新地址无效"))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("TradeJournal-iOS", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                await setStatus(silent ? .idle : .failed("更新检查失败"))
                return
            }
            if http.statusCode == 404 {
                await setStatus(silent ? .idle : .failed("还没有发布过版本"))
                return
            }
            guard (200..<300).contains(http.statusCode) else {
                await setStatus(silent ? .idle : .failed("更新检查失败（HTTP \(http.statusCode)）"))
                return
            }
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            let latest = release.version
            let current = currentVersion
            if latest > current {
                let info = UpdateInfo(version: latest,
                                      tag: release.tagName.isEmpty ? "v" + latest.display : release.tagName,
                                      notes: release.body,
                                      downloadURL: release.ipaURL,
                                      releaseURL: URL(string: release.htmlURL))
                let alreadySeen = self.seenTag == info.tag
                await MainActor.run {
                    self.status = .available(info)
                    self.hasUnseenUpdate = !alreadySeen
                }
            } else {
                await setStatus(.upToDate(current))
            }
        } catch {
            await setStatus(silent ? .idle : .failed("无法连接 GitHub，请检查网络"))
        }
    }

    private func setStatus(_ newStatus: Status) async {
        await MainActor.run {
            self.status = newStatus
        }
    }
}
