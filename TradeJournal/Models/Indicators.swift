import Foundation

// MARK: - 指标种类
//
// 与网页端 `chart.IndKind` 逐字一致（ma / boll / macd / rsi）。
// 两端共用同一份布局（服务端 `chart_prefs`），所以这里的字符串不能自己改：
// App 写的 kind 会被网页端拿去 `chart.ValidIndKind` 校验，写错就是 400。

enum IndKind: String, CaseIterable, Identifiable, Codable {
    case ma, boll, macd, rsi

    var id: String { return rawValue }

    var label: String {
        switch self {
        case .ma: return "均线"
        case .boll: return "布林带"
        case .macd: return "MACD"
        case .rsi: return "RSI"
        }
    }

    /// 与蜡烛共用价格轴、叠在主图上；其余进副图。
    /// 对应服务端 `chart.IsPriceOverlay`。
    var isPriceOverlay: Bool { return self == .ma || self == .boll }
}

// MARK: - 配置
//
// 服务端 `chart.IndConfig` 的镜像。Go 用 omitempty，字段缺省是常态，
// 所以解码必须逐字段给默认值——合成的 Codable 遇到缺字段会直接抛错，
// 一条老数据就能让整张图打不开。
struct IndConfig: Codable, Equatable {
    var kind: String = IndKind.ma.rawValue
    var maPeriods: [Int] = []
    var bollN: Int = 0
    var bollK: Double = 0
    var fast: Int = 0
    var slow: Int = 0
    var signal: Int = 0
    var rsiN: Int = 0
    var hidden: [String] = []

    init() {}

    var indKind: IndKind {
        return IndKind(rawValue: kind) ?? .ma
    }

    enum CodingKeys: String, CodingKey {
        case kind
        case maPeriods = "ma_periods"
        case bollN = "boll_n"
        case bollK = "boll_k"
        case fast, slow, signal
        case rsiN = "rsi_n"
        case hidden
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? IndKind.ma.rawValue
        maPeriods = (try? c.decodeIfPresent([Int].self, forKey: .maPeriods)) ?? []
        bollN = (try? c.decodeIfPresent(Int.self, forKey: .bollN)) ?? 0
        bollK = (try? c.decodeIfPresent(Double.self, forKey: .bollK)) ?? 0
        fast = (try? c.decodeIfPresent(Int.self, forKey: .fast)) ?? 0
        slow = (try? c.decodeIfPresent(Int.self, forKey: .slow)) ?? 0
        signal = (try? c.decodeIfPresent(Int.self, forKey: .signal)) ?? 0
        rsiN = (try? c.decodeIfPresent(Int.self, forKey: .rsiN)) ?? 0
        hidden = (try? c.decodeIfPresent([String].self, forKey: .hidden)) ?? []
    }

    /// 与 Go 端 `Normalize()` 同一套规则：填默认、夹范围、去重排序。
    /// 这里再做一遍不是为了重复，而是为了让用户在 App 里改坏的值在发出前就被拦住。
    func normalized() -> IndConfig {
        var out = self
        switch indKind {
        case .ma:
            var seen = Set<Int>()
            var periods: [Int] = []
            for p in maPeriods where p >= 1 && p <= 500 && !seen.contains(p) {
                seen.insert(p)
                periods.append(p)
            }
            out.maPeriods = periods.sorted()
            if out.maPeriods.isEmpty {
                out.maPeriods = [5, 10, 20, 60]
            }
        case .boll:
            out.bollN = IndConfig.clamp(bollN, lo: 2, hi: 500, def: 20)
            if !(bollK > 0) || !bollK.isFinite {
                out.bollK = 2
            }
            if out.bollK > 5 { out.bollK = 5 }
        case .macd:
            out.fast = IndConfig.clamp(fast, lo: 2, hi: 200, def: 12)
            out.slow = IndConfig.clamp(slow, lo: 2, hi: 400, def: 26)
            if out.slow <= out.fast {
                // 快线不快于慢线时 DIF 恒为负，柱状图永远不过零。
                out.fast = 12
                out.slow = 26
            }
            out.signal = IndConfig.clamp(signal, lo: 2, hi: 100, def: 9)
        case .rsi:
            out.rsiN = IndConfig.clamp(rsiN, lo: 2, hi: 500, def: 14)
        }
        out.hidden = IndConfig.dedupe(hidden)
        return out
    }

    /// 0 表示「没填」，和 Go 的 clampInt 一样落到默认值。
    private static func clamp(_ v: Int, lo: Int, hi: Int, def: Int) -> Int {
        if v == 0 { return def }
        if v < lo { return lo }
        if v > hi { return hi }
        return v
    }

    private static func dedupe(_ list: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for s in list where !s.isEmpty && !seen.contains(s) {
            seen.insert(s)
            out.append(s)
        }
        return out
    }

    /// 工具栏上「5 10 20 60」「20, 2σ」「12 26 9」那一行摘要。
    var summary: String {
        let cfg = normalized()
        switch cfg.indKind {
        case .ma:
            return cfg.maPeriods.map { String($0) }.joined(separator: " ")
        case .boll:
            let k = cfg.bollK == cfg.bollK.rounded() ? String(Int(cfg.bollK)) : String(format: "%g", cfg.bollK)
            return "\(cfg.bollN), \(k)σ"
        case .macd:
            return "\(cfg.fast) \(cfg.slow) \(cfg.signal)"
        case .rsi:
            return String(cfg.rsiN)
        }
    }
}

// MARK: - 算好的指标

enum IndLineKind {
    case line, band, hist
}

/// 一条可画的序列。`values` 与蜡烛一一对应，暖机期是 NaN。
struct IndLine: Identifiable {
    var key: String
    var label: String
    var values: [Double]
    var kind: IndLineKind
    var color: Int

    var id: String { return key }
}

struct Indicator: Identifiable {
    /// 哪个槽算出来的（ma / boll / sub）。主图和副图可能都是均线，
    /// 只有 kind+label 做 id 会重样，让 ForEach 把两组当成一组。
    var slot: String = ""
    var kind: IndKind
    var label: String
    var lines: [IndLine]
    var bars = false
    var zero = false
    var hasFixed = false
    var fixedLo: Double = 0
    var fixedHi: Double = 0
    /// 轴上的数字不是价格（MACD 的 DIF 是差值），不要按价格格式印。
    var ratio = false

    var id: String { return slot + "-" + kind.rawValue }
}

// MARK: - 计算
//
// 逐条对应 `internal/chart/indicator.go`。两端的算法必须一样，
// 否则同一个布局在网页和 App 上会给出不同的数字——那比没有指标更糟。

enum IndMath {

    static let paletteSize = 6

    static func compute(_ cfg: IndConfig, bars: [KBar], slot: String = "") -> Indicator {
        let c = cfg.normalized()
        let closes = bars.map { $0.close }
        let hidden = Set(c.hidden)
        var ind = Indicator(slot: slot, kind: c.indKind, label: c.indKind.label, lines: [])

        switch c.indKind {
        case .ma:
            for (i, p) in c.maPeriods.enumerated() {
                let key = "ma\(p)"
                if hidden.contains(key) { continue }
                ind.lines.append(IndLine(key: key, label: "MA\(p)",
                                         values: sma(closes, p), kind: .line,
                                         color: i % paletteSize))
            }
        case .boll:
            let (mid, up, low) = boll(closes, c.bollN, c.bollK)
            let all = [IndLine(key: "boll_up", label: "BOLL 上轨", values: up, kind: .band, color: 1),
                       IndLine(key: "boll_mid", label: "BOLL 中轨", values: mid, kind: .line, color: 0),
                       IndLine(key: "boll_low", label: "BOLL 下轨", values: low, kind: .band, color: 2)]
            for line in all where !hidden.contains(line.key) {
                ind.lines.append(line)
            }
        case .macd:
            let (dif, dea, hist) = macd(closes, c.fast, c.slow, c.signal)
            let all = [IndLine(key: "dif", label: "DIF", values: dif, kind: .line, color: 0),
                       IndLine(key: "dea", label: "DEA", values: dea, kind: .line, color: 1),
                       IndLine(key: "hist", label: "MACD", values: hist, kind: .hist, color: 2)]
            for line in all where !hidden.contains(line.key) {
                ind.lines.append(line)
            }
            ind.bars = true
            ind.zero = true
            ind.ratio = true
        case .rsi:
            if !hidden.contains("rsi") {
                ind.lines = [IndLine(key: "rsi", label: "RSI\(c.rsiN)",
                                     values: rsi(closes, c.rsiN), kind: .line, color: 3)]
            }
            ind.hasFixed = true
            ind.fixedLo = 0
            ind.fixedHi = 100
            ind.ratio = true
        }
        return ind
    }

    // ---- 数学 ----

    /// 简单均线。窗口未满的部分是 NaN，不是 0。
    static func sma(_ v: [Double], _ n: Int) -> [Double] {
        let period = max(n, 1)
        var out = [Double](repeating: .nan, count: v.count)
        var sum = 0.0
        for i in 0..<v.count {
            sum += v[i]
            if i >= period { sum -= v[i - period] }
            if i >= period - 1 { out[i] = sum / Double(period) }
        }
        return out
    }

    /// 指数均线，用首个值起算（MACD 的标准做法），不等窗口走满。
    static func ema(_ v: [Double], _ n: Int) -> [Double] {
        var out = [Double](repeating: 0, count: v.count)
        guard !v.isEmpty else { return out }
        let period = max(n, 1)
        let k = 2 / (Double(period) + 1)
        out[0] = v[0]
        if v.count > 1 {
            for i in 1..<v.count {
                out[i] = v[i] * k + out[i - 1] * (1 - k)
            }
        }
        return out
    }

    /// 布林带。标准差用总体口径（除以 n），和所有行情终端一致。
    static func boll(_ v: [Double], _ n: Int, _ k: Double) -> (mid: [Double], up: [Double], low: [Double]) {
        let period = max(n, 2)
        let mid = sma(v, period)
        var up = [Double](repeating: .nan, count: v.count)
        var low = [Double](repeating: .nan, count: v.count)
        guard v.count >= period else { return (mid, up, low) }
        for i in 0..<v.count {
            let mean = mid[i]
            guard mean.isFinite else { continue }
            var sum = 0.0
            for j in (i - period + 1)...i {
                let d = v[j] - mean
                sum += d * d
            }
            let sd = (sum / Double(period)).squareRoot()
            up[i] = mean + k * sd
            low[i] = mean - k * sd
        }
        return (mid, up, low)
    }

    /// DIF / DEA / 柱。柱取 2*(DIF-DEA)，国内习惯，振幅加倍才看得清。
    static func macd(_ v: [Double], _ fast: Int, _ slow: Int, _ signal: Int)
        -> (dif: [Double], dea: [Double], hist: [Double]) {
        let fe = ema(v, fast)
        let se = ema(v, slow)
        var dif = [Double](repeating: 0, count: v.count)
        for i in 0..<v.count { dif[i] = fe[i] - se[i] }
        let dea = ema(dif, signal)
        var hist = [Double](repeating: 0, count: v.count)
        for i in 0..<v.count { hist[i] = (dif[i] - dea[i]) * 2 }
        return (dif, dea, hist)
    }

    /// Wilder RSI：前 n 根是 NaN，之后用平滑而不是简单平均，
    /// 长周期上两者肉眼可见地不一样。
    static func rsi(_ v: [Double], _ n: Int) -> [Double] {
        var out = [Double](repeating: .nan, count: v.count)
        guard v.count > n, n > 0 else { return out }
        var gain = 0.0
        var loss = 0.0
        for i in 1...n {
            let d = v[i] - v[i - 1]
            if d >= 0 { gain += d } else { loss -= d }
        }
        var ag = gain / Double(n)
        var al = loss / Double(n)
        out[n] = rsiValue(ag, al)
        if n + 1 < v.count {
            for i in (n + 1)..<v.count {
                let d = v[i] - v[i - 1]
                let g = d > 0 ? d : 0
                let l = d < 0 ? -d : 0
                ag = (ag * Double(n - 1) + g) / Double(n)
                al = (al * Double(n - 1) + l) / Double(n)
                out[i] = rsiValue(ag, al)
            }
        }
        return out
    }

    private static func rsiValue(_ avgGain: Double, _ avgLoss: Double) -> Double {
        if avgLoss == 0 {
            return avgGain == 0 ? 50 : 100
        }
        let rs = avgGain / avgLoss
        return 100 - 100 / (1 + rs)
    }

    /// 序列里最后一个有定义的值，图例和副图标题用。
    static func lastValue(_ line: IndLine) -> Double? {
        for v in line.values.reversed() where v.isFinite {
            return v
        }
        return nil
    }

    static func lastValue(_ ind: Indicator) -> Double? {
        for line in ind.lines {
            if let v = lastValue(line) { return v }
        }
        return nil
    }
}

// MARK: - 服务端布局

/// `chart_prefs` 里的一行。`on=false` 表示关掉，但 `config` 还在，
/// 下次打开恢复的是用户选过的周期，不是默认值。
struct ChartSlotState: Decodable, Equatable {
    var slot: String
    var on: Bool
    var config: IndConfig?

    enum CodingKeys: String, CodingKey { case slot, on, config }

    init(slot: String, on: Bool, config: IndConfig?) {
        self.slot = slot
        self.on = on
        self.config = config
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slot = (try? c.decodeIfPresent(String.self, forKey: .slot)) ?? ""
        on = (try? c.decodeIfPresent(Bool.self, forKey: .on)) ?? false
        config = try? c.decodeIfPresent(IndConfig.self, forKey: .config)
    }
}

struct ChartPrefs: Decodable, Equatable {
    var slots: [ChartSlotState]

    enum CodingKeys: String, CodingKey { case slots }

    init(slots: [ChartSlotState] = []) {
        self.slots = slots
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slots = (try? c.decodeIfPresent([ChartSlotState].self, forKey: .slots)) ?? []
    }

    /// 三个槽永远按 ma / boll / sub 的顺序存在，缺行当关闭处理。
    static let slotOrder = ["ma", "boll", "sub"]

    func slot(_ name: String) -> ChartSlotState {
        for s in slots where s.slot == name { return s }
        return ChartSlotState(slot: name, on: false, config: nil)
    }

    /// 某个槽当前实际持有的指标种类：ma / boll 由槽名决定，
    /// sub 记住上次选的种类，默认 MACD（空面板等于一条空白条）。
    func kind(of name: String) -> IndKind {
        if name == "sub" {
            return slot(name).config?.indKind ?? .macd
        }
        return IndKind(rawValue: name) ?? .ma
    }

    func config(of name: String) -> IndConfig {
        var cfg = slot(name).config ?? IndConfig()
        cfg.kind = kind(of: name).rawValue
        return cfg.normalized()
    }

    func isOn(_ name: String) -> Bool {
        return slot(name).on
    }

    /// 保存成功后的合并口径：**只把服务端回的这一个槽写回**，其余槽保持
    /// `current` 里的当前值。
    ///
    /// 3.6.0（N-1）：`savingSlots` 让两个槽可以同时发 PUT，服务端回的却是
    /// **全量**布局——而那个全量是「它处理那次 PUT 那一刻」的快照。先发的请求
    /// 后回时，快照里另一个槽还是旧值，整份覆盖会把刚打开的 chip 弹回去。
    /// 所以成功分支不能 `prefs = updated`，只能取本槽。
    ///
    /// `current == nil`（布局还没取到）时才退回服务端那份：那时没有别的槽
    /// 状态可保，且 chip 在 `prefs == nil` 时本来就是禁用的。
    static func afterSave(current: ChartPrefs?, slot: String,
                          server: ChartPrefs) -> ChartPrefs {
        let base = current ?? server
        let state = server.slot(slot)
        return base.replacing(slot, on: state.on, config: state.config ?? IndConfig())
    }

    /// 替换一个槽，其余保持——PUT 之后服务端回的是全量，这里用于乐观更新。
    func replacing(_ name: String, on: Bool, config: IndConfig) -> ChartPrefs {
        var list: [ChartSlotState] = []
        for s in slots where s.slot != name {
            list.append(s)
        }
        list.append(ChartSlotState(slot: name, on: on, config: config))
        list.sort { a, b in
            let ia = ChartPrefs.slotOrder.firstIndex(of: a.slot) ?? 99
            let ib = ChartPrefs.slotOrder.firstIndex(of: b.slot) ?? 99
            return ia < ib
        }
        return ChartPrefs(slots: list)
    }
}

/// 一次渲染需要的全部指标：主图上的（均线 + 布林，可同时开）和副图里的一个。
struct ChartLayout {
    var main: [Indicator] = []
    var sub: Indicator?

    var isEmpty: Bool { return main.isEmpty && sub == nil }

    static func resolve(_ prefs: ChartPrefs?, bars: [KBar]) -> ChartLayout {
        var out = ChartLayout()
        guard let prefs = prefs, !bars.isEmpty else { return out }
        for name in ChartPrefs.slotOrder where prefs.isOn(name) {
            let cfg = prefs.config(of: name)
            let ind = IndMath.compute(cfg, bars: bars, slot: name)
            if name == "sub" {
                out.sub = ind
            } else {
                out.main.append(ind)
            }
        }
        return out
    }

    /// 图例：每个指标一组，组名后面跟最新值。没算出来的线不出现，
    /// 免得一屏「250:—」。
    var legendGroups: [LegendGroup] {
        var out: [LegendGroup] = []
        for ind in main + (sub.map { [$0] } ?? []) {
            var chips: [LegendChip] = []
            for (i, line) in ind.lines.enumerated() where line.kind != .hist {
                guard let v = IndMath.lastValue(line) else { continue }
                var name = line.label
                if name.hasPrefix("BOLL ") { name = String(name.dropFirst(5)) }
                if name.hasPrefix("MA") { name = String(name.dropFirst(2)) }
                chips.append(LegendChip(id: ind.id + "-\(i)", color: line.color,
                                        text: name + ":" + String(format: "%.3f", v)))
            }
            if chips.isEmpty { continue }
            out.append(LegendGroup(id: ind.id, name: ind.label, chips: chips))
        }
        return out
    }
}

struct LegendGroup: Identifiable {
    var id: String
    var name: String
    var chips: [LegendChip]
}

struct LegendChip: Identifiable {
    var id: String
    var color: Int
    var text: String
}
