import CryptoKit
import Foundation

/// 离线只读缓存。
///
/// 目的只有一个：服务器连不上的时候，已经看过的页面还能再看一眼。
/// 所以规则刻意收得很紧：
///
///   - **只存 GET 的成功响应**。写操作（建计划、记成交、改策略…）一律不缓存、
///     不排队、不重放——离线时它们照旧报错，行为与以前完全一致。把写操作
///     排队重放会在网络恢复时凭空造出用户没做的改动。
///   - **只有网络类失败才回落缓存**。HTTP 4xx/5xx（含 401）是服务器明确
///     回答「不给你」，这时拿旧数据顶上就是拿错的数据冒充对的。401 还要
///     顺手清空整个缓存：换人了，上一个人的数据不能留给下一个人。
///   - 命中缓存时，调用方会拿到一份带时间戳的结果，界面必须把那个时间
///     显示出来（`CachedPayload.fetchedAt`）。不允许让用户以为这是最新的。
///   - 单个响应超过 2MB 不缓存（超大 bars 会瞬间吃掉配额）；整个目录
///     超过 20MB 就按 mtime 从旧到新删到 15MB 以下。
///
/// 一个 key 一个 JSON 文件，key 是「规范化后的完整 URL」的 SHA256：
/// 原始 URL 又长又带 `?` 和 `&`，直接当文件名在大小写不敏感、长度受限的
/// 文件系统上迟早出事。
final class ResponseCache {
    static let shared = ResponseCache()

    /// 单响应上限：超过就不缓存。
    static let maxEntryBytes = 2 * 1024 * 1024
    /// 目录上限与回收目标：超了从最旧删到 15MB 以下，留一点余量，
    /// 免得每次写入都触发一轮回收。
    static let maxTotalBytes = 20 * 1024 * 1024
    static let trimToBytes = 15 * 1024 * 1024

    /// 一次缓存命中：响应体原文 + 当初存下来的时间。
    struct CachedPayload {
        var data: Data
        /// 这份数据是什么时候从服务器拿到的（不是文件被读的时间）。
        var fetchedAt: Date
    }

    /// 落盘格式。版本号留着以后改结构时能整体作废旧文件。
    private struct Entry: Codable {
        var version: Int
        var url: String
        var fetchedAt: Date
        /// 响应体按 Base64 存：原样塞进 JSON 需要先确认是合法 UTF-8，
        /// 而 bars 之类里只要有一个坏字节，整个条目就再也读不出来了。
        var body: Data
    }

    private let root: URL
    private let io = DispatchQueue(label: "tj.response-cache", qos: .utility)
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(directory: URL? = nil) {
        let base = directory ?? ResponseCache.defaultDirectory()
        self.root = base
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    /// `Caches/tjcache/`：Caches 由系统在存储紧张时回收，正合语义——
    /// 这是可再生的副本，丢了只是要重新联网取一次。
    private static func defaultDirectory() -> URL {
        let fm = FileManager.default
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return caches.appendingPathComponent("tjcache", isDirectory: true)
    }

    // MARK: Key

    /// 规范化 URL：只保留 scheme/host/port/path/query，query 按键名排序。
    ///
    /// 去掉的正是「每次请求都可能变」的部分：base host 里反代前缀以外的
    /// 差异、fragment、query 顺序。同一份数据不该因为参数顺序不同就存两份。
    static func canonicalURL(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.absoluteString
        }
        components.fragment = nil
        if let items = components.queryItems, !items.isEmpty {
            components.queryItems = items.sorted { lhs, rhs in
                if lhs.name != rhs.name { return lhs.name < rhs.name }
                return (lhs.value ?? "") < (rhs.value ?? "")
            }
        }
        return components.string ?? url.absoluteString
    }

    /// SHA256(规范化 URL) 做文件名。加 `.json` 只为在文件浏览器里看得懂。
    private func fileURL(for canonical: String) -> URL {
        let digest = SHA256.hash(data: Data(canonical.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(name + ".json")
    }

    // MARK: Read / write

    /// 读缓存。没有、读坏、版本不符都返回 nil——缓存坏了就当没有，
    /// 绝不让它变成一个新的错误来源。
    func load(_ url: URL) -> CachedPayload? {
        let canonical = ResponseCache.canonicalURL(url)
        let file = fileURL(for: canonical)
        guard let data = try? Data(contentsOf: file) else { return nil }
        guard let entry = try? decoder.decode(Entry.self, from: data) else { return nil }
        guard entry.version == 1, !entry.body.isEmpty else { return nil }
        return CachedPayload(data: entry.body, fetchedAt: entry.fetchedAt)
    }

    /// 写缓存。同步在专用队列上做，调用方已经在后台的 async 上下文里。
    ///
    /// 超过单条上限直接不写（并且顺手删掉旧的同 key 条目：留着一条过期
    /// 的大响应，比没有更危险）。写完之后统一跑一次容量回收。
    func store(_ url: URL, data: Data, fetchedAt: Date = Date()) {
        guard !data.isEmpty, data.count <= ResponseCache.maxEntryBytes else {
            if data.count > ResponseCache.maxEntryBytes {
                remove(url)
            }
            return
        }
        let canonical = ResponseCache.canonicalURL(url)
        let file = fileURL(for: canonical)
        let entry = Entry(version: 1, url: canonical, fetchedAt: fetchedAt, body: data)
        guard let encoded = try? encoder.encode(entry) else { return }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        io.sync {
            try? encoded.write(to: file, options: .atomic)
            trimIfNeeded()
        }
    }

    /// 删掉一条。写操作成功后也用它：同 id 的 GET 详情可能已经过期。
    func remove(_ url: URL) {
        let file = fileURL(for: ResponseCache.canonicalURL(url))
        io.sync {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// 整个目录清空。401 与登出时调用。
    func clear() {
        io.sync {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else {
                return
            }
            for name in names where name.hasSuffix(".json") {
                try? FileManager.default.removeItem(at: root.appendingPathComponent(name))
            }
        }
    }

    /// 目录当前占用（测试与自检用；不在界面里显示）。
    func totalBytes() -> Int {
        return io.sync {
            ResponseCache.directoryBytes(root)
        }
    }

    // MARK: 容量回收

    /// 超过 20MB 就从最旧的文件开始删，直到降到 15MB 以下。
    ///
    /// 用 mtime 而不是条目里的 fetchedAt：mtime 由文件系统保证单调，
    /// 而 fetchedAt 在设备改过时间之后可能倒退，导致「新文件被当成旧的」。
    private func trimIfNeeded() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { return }
        var files: [(url: URL, bytes: Int, mtime: Date)] = []
        var total = 0
        for name in names where name.hasSuffix(".json") {
            let url = root.appendingPathComponent(name)
            guard let attrs = try? fm.attributesOfItem(atPath: url.path) else { continue }
            let bytes = (attrs[.size] as? NSNumber)?.intValue ?? 0
            let mtime = (attrs[.modificationDate] as? Date) ?? Date.distantPast
            total += bytes
            files.append((url, bytes, mtime))
        }
        guard total > ResponseCache.maxTotalBytes else { return }

        files.sort { $0.mtime < $1.mtime }
        var current = total
        for file in files {
            if current <= ResponseCache.trimToBytes { break }
            try? fm.removeItem(at: file.url)
            current -= file.bytes
        }
    }

    private static func directoryBytes(_ dir: URL) -> Int {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return 0 }
        var total = 0
        for name in names where name.hasSuffix(".json") {
            let attrs = try? fm.attributesOfItem(atPath: dir.appendingPathComponent(name).path)
            total += (attrs?[.size] as? NSNumber)?.intValue ?? 0
        }
        return total
    }
}

/// 缓存命中后给界面用的时间文案。放在这里而不是各视图里，
/// 是因为「缓存时间」的格式必须处处一致，否则用户会以为它们是不同东西。
enum CacheStamp {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    /// 「12-20 14:05」
    static func text(_ date: Date) -> String {
        return formatter.string(from: date)
    }
}
