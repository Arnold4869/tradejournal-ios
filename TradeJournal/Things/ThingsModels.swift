import SwiftUI

// MARK: - 三级结构

enum ThingsCategory: String, CaseIterable, Identifiable, Hashable {
    case watch
    case plan
    case position
    case review
    case strategy

    var id: String { return rawValue }

    var title: String {
        switch self {
        case .watch: return "关注"
        case .plan: return "计划"
        case .position: return "持仓"
        case .review: return "复盘"
        case .strategy: return "策略"
        }
    }

    var icon: String {
        switch self {
        case .watch: return "eye"
        case .plan: return "calendar"
        case .position: return "chart.line.uptrend.xyaxis"
        case .review: return "checkmark.circle"
        case .strategy: return "lightbulb"
        }
    }
}

enum ThingsRoute: Hashable {
    case category(ThingsCategory)
    case watchDetail(Int)
    case planDetail(Int)
    case dossierDetail(String)
    case settings
    case overview
    case strategyList
    case strategyDetail(Int)
    case strategyEdit(Int?)
}

struct ThingsListItem: Identifiable {
    let id: String
    let title: String
    let detail: String
    let route: ThingsRoute
    /// 3.5.0：列表行上的 T+0 小标记。**只读服务端下发的 `day_trade`**，
    /// 不走 `DayTrade.fallback` 本地猜测——老板实测服务端三个标的中只有
    /// 豆粕ETF是 T+0，而本地兜底会把场内基金全判成 T+0，那正是「全是 T+0」
    /// 的观感来源。
    var dayTrade: Bool = false
}

// MARK: - 主页「我的标的」分组（3.5.0）

/// 主页上的一组标的（已关注 / 已计划 / 已关闭计划）。
/// 只是展示用的扁平结构，不参与任何写操作——点行进详情页，和列表页同一路由。
struct ThingsSymbolGroup: Identifiable {
    struct Row: Identifiable {
        let id: String
        let symbol: String
        let title: String
        /// 状态小字（如「观察中」「等信号」「已平仓」），来自服务端 status。
        let state: String
        let dayTrade: Bool
        let route: ThingsRoute
    }

    let key: String
    let title: String
    let items: [Row]

    var id: String { return key }
}

// MARK: - 数据映射与加载

func thingsErrorText(_ error: Error) -> String {
    return (error as? APIError)?.errorDescription ?? error.localizedDescription
}

enum ThingsMarket {
    static func normal(_ value: String) -> String {
        switch value {
        case "stock", "fund", "hk", "futures": return value
        default: return "stock"
        }
    }
}

extension Watch {
    var thingsTitle: String { return name.isEmpty ? symbol : name }
}

extension Plan {
    var thingsTitle: String { return name.isEmpty ? symbol : name }
}

extension DossierListItem {
    var thingsTitle: String { return name.isEmpty ? symbol : name }
}

final class ThingsStore: ObservableObject {
    let api: APIClient

    @Published var watches: [Watch] = []
    @Published var plans: [Plan] = []
    @Published var dossiers: [DossierListItem] = []
    @Published var strategies: [StrategyTemplate] = []
    @Published var loading = false
    @Published var errorMessage: String?
    @Published var hasLoaded = false

    init(api: APIClient) {
        self.api = api
    }

    /// 关注：服务端 watchlist 里仍在关注中的记录（converted / dropped 不进这一栏）。
    var activeWatches: [Watch] {
        return watches.filter { $0.status == "watching" }
    }

    /// 计划：尚未建仓的计划（planned / watching）。
    var plannedPlans: [Plan] {
        return plans.filter { $0.status == "planned" || $0.status == "watching" }
    }

    /// 持仓：服务端 status=entered 的计划。
    var positionPlans: [Plan] {
        return plans.filter { $0.status == "entered" }
    }

    /// 复盘：已平仓或已复盘的计划。
    var reviewPlans: [Plan] {
        return plans.filter { $0.status == "closed" || $0.status == "reviewed" }
    }

    func count(for category: ThingsCategory) -> Int {
        switch category {
        case .watch: return activeWatches.count
        case .plan: return plannedPlans.count
        case .position: return positionPlans.count
        case .review: return reviewPlans.count
        case .strategy: return strategies.count
        }
    }

    func items(for category: ThingsCategory) -> [ThingsListItem] {
        switch category {
        case .watch:
            return activeWatches.map { watch in
                // 3.5.0：右侧只留「代码 · 状态」，观察条数移到详情页。
                // 列表行的重点是「这是哪个标的、现在什么状态」。
                let detail = "\(watch.symbol) · \(watch.statusLabel)"
                return ThingsListItem(id: "w-\(watch.id)", title: watch.thingsTitle,
                                      detail: detail, route: .watchDetail(watch.id),
                                      dayTrade: watch.dayTrade)
            }
        case .plan:
            return plannedPlans.map { plan in
                let detail = "\(plan.symbol) · \(plan.statusLabel)"
                return ThingsListItem(id: "p-\(plan.id)", title: plan.thingsTitle,
                                      detail: detail, route: .planDetail(plan.id),
                                      dayTrade: plan.dayTrade)
            }
        case .position:
            return positionPlans.map { plan in
                let detail: String
                if plan.pnl.hasTrades {
                    detail = "\(plan.symbol) · \(TJFormat.signedMoney(plan.pnl.totalPnl))"
                } else {
                    detail = "\(plan.symbol) · \(plan.statusLabel)"
                }
                return ThingsListItem(id: "p-\(plan.id)", title: plan.thingsTitle,
                                      detail: detail, route: .planDetail(plan.id),
                                      dayTrade: plan.dayTrade)
            }
        case .review:
            return reviewPlans.map { plan in
                let detail: String
                if let review = plan.review {
                    detail = "\(review.resultLabel) · \(TJFormat.r(review.rMultiple))"
                } else {
                    detail = "\(plan.symbol) · \(plan.statusLabel)"
                }
                return ThingsListItem(id: "p-\(plan.id)", title: plan.thingsTitle,
                                      detail: detail, route: .planDetail(plan.id),
                                      dayTrade: plan.dayTrade)
            }
        case .strategy:
            return strategies.map { strategy in
                let detail = "\(strategy.kindLabel) · \(strategy.entryCriteria.count) 条条件"
                return ThingsListItem(id: "s-\(strategy.id)", title: strategy.name,
                                      detail: detail, route: .strategyDetail(strategy.id))
            }
        }
    }

    /// 主页分组用的「已关闭计划」：closed / cancelled。
    /// 3.5.0：老板要求主页把标的分组显示，且「已关闭计划」这类标题加粗。
    var closedPlans: [Plan] {
        return plans.filter { $0.status == "closed" || $0.status == "cancelled" }
    }

    /// 主页「我的标的」分组（3.5.0）。
    ///
    /// 老板原话：「这三个标的直接在主页显示的有点不知道干嘛的。或者可以就是
    /// 分类，是已关注的还是已计划的。然后这种已关闭计划这种标题的话，记得加粗。」
    ///
    /// 数据来源分别是 watches / plans 的真实字段，不新造接口：
    ///   - 已关注：`status == "watching"` 的关注（与「关注」分类同一口径）；
    ///   - 已计划：`planned` / `watching` 的计划（与「计划」分类同一口径）；
    ///   - 已关闭计划：`closed` / `cancelled`。
    /// 每组只在**非空**时出现——空分组不占位置，也不显示「暂无」。
    var mySymbolGroups: [ThingsSymbolGroup] {
        var groups: [ThingsSymbolGroup] = []
        let watching = activeWatches
        if !watching.isEmpty {
            groups.append(ThingsSymbolGroup(
                key: "watch",
                title: "已关注",
                items: watching.map { watch in
                    ThingsSymbolGroup.Row(
                        id: "gw-\(watch.id)",
                        symbol: watch.symbol,
                        title: watch.thingsTitle,
                        state: watch.statusLabel,
                        dayTrade: watch.dayTrade,
                        route: .watchDetail(watch.id))
                }))
        }
        let planned = plannedPlans
        if !planned.isEmpty {
            groups.append(ThingsSymbolGroup(
                key: "plan",
                title: "已计划",
                items: planned.map { plan in
                    ThingsSymbolGroup.Row(
                        id: "gp-\(plan.id)",
                        symbol: plan.symbol,
                        title: plan.thingsTitle,
                        state: plan.statusLabel,
                        dayTrade: plan.dayTrade,
                        route: .planDetail(plan.id))
                }))
        }
        let closed = closedPlans
        if !closed.isEmpty {
            groups.append(ThingsSymbolGroup(
                key: "closed",
                title: "已关闭计划",
                items: closed.map { plan in
                    ThingsSymbolGroup.Row(
                        id: "gc-\(plan.id)",
                        symbol: plan.symbol,
                        title: plan.thingsTitle,
                        state: plan.statusLabel,
                        dayTrade: plan.dayTrade,
                        route: .planDetail(plan.id))
                }))
        }
        return groups
    }

    func search(_ keyword: String) -> [ThingsListItem] {
        let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        var results: [ThingsListItem] = []

        for watch in watches {
            let hay = "\(watch.symbol) \(watch.name) \(watch.thesis)".lowercased()
            if hay.contains(q) {
                results.append(ThingsListItem(
                    id: "sw-\(watch.id)",
                    title: watch.thingsTitle,
                    detail: "\(watch.symbol) · \(watch.statusLabel)",
                    route: .watchDetail(watch.id),
                    dayTrade: watch.dayTrade))
            }
        }
        for plan in plans {
            let hay = "\(plan.symbol) \(plan.name) \(plan.thesis)".lowercased()
            if hay.contains(q) {
                results.append(ThingsListItem(
                    id: "sp-\(plan.id)",
                    title: plan.thingsTitle,
                    detail: "\(plan.symbol) · \(plan.statusLabel)",
                    route: .planDetail(plan.id),
                    dayTrade: plan.dayTrade))
            }
        }
        for item in dossiers {
            let hay = "\(item.symbol) \(item.name)".lowercased()
            if hay.contains(q) {
                results.append(ThingsListItem(
                    id: "sd-\(item.symbol)",
                    title: item.thingsTitle,
                    detail: item.symbol,
                    route: .dossierDetail(item.symbol),
                    dayTrade: item.dayTrade))
            }
        }
        for strategy in strategies {
            let hay = "\(strategy.name) \(strategy.description) \(strategy.kind)".lowercased()
            if hay.contains(q) {
                results.append(ThingsListItem(
                    id: "ss-\(strategy.id)",
                    title: strategy.name,
                    detail: "\(strategy.kindLabel) · \(strategy.entryCriteria.count) 条条件",
                    route: .strategyDetail(strategy.id)))
            }
        }
        return Array(results.prefix(30))
    }

    func load() async {
        if loading { return }
        await MainActor.run {
            loading = true
            errorMessage = nil
        }

        var errors: [String] = []
        var loadedWatches: [Watch] = []
        var loadedPlans: [Plan] = []
        var loadedDossiers: [DossierListItem] = []
        var loadedStrategies: [StrategyTemplate] = []

        do {
            loadedWatches = try await api.watches()
        } catch {
            errors.append(thingsErrorText(error))
        }
        do {
            loadedPlans = try await api.plans()
        } catch {
            errors.append(thingsErrorText(error))
        }
        do {
            let response = try await api.dossiers(page: 1, pageSize: 50)
            loadedDossiers = response.items
        } catch {
            errors.append(thingsErrorText(error))
        }
        do {
            let response = try await api.templates()
            loadedStrategies = response.templates
        } catch {
            errors.append(thingsErrorText(error))
        }

        let finalWatches = loadedWatches
        let finalPlans = loadedPlans
        let finalDossiers = loadedDossiers
        let finalStrategies = loadedStrategies
        let finalErrors = errors
        await MainActor.run {
            watches = finalWatches
            plans = finalPlans
            dossiers = finalDossiers
            strategies = finalStrategies
            loading = false
            hasLoaded = true
            if finalWatches.isEmpty && finalPlans.isEmpty && finalDossiers.isEmpty && finalStrategies.isEmpty && !finalErrors.isEmpty {
                errorMessage = finalErrors.joined(separator: "\n")
            } else {
                errorMessage = nil
            }
        }
    }
}

// MARK: - 栏目摘要

enum ThingsColumnSummary {
    static func text(key: ColumnKey, columns: DossierColumns) -> String {
        switch key {
        case .thesis:
            return columns.thesis.text.isEmpty ? ThingsTheme.dash : columns.thesis.text
        case .entry:
            if let t = columns.entry.trades.first {
                return "\(shortTime(t.at)) · \(TJFormat.qty(t.qty)) 股 @ \(TJFormat.price(t.price))"
            }
            return ThingsTheme.dash
        case .adds:
            if columns.adds.batches.isEmpty { return ThingsTheme.dash }
            return "\(columns.adds.batches.count) 批 · 累计 \(TJFormat.qty(columns.adds.totalQty)) 股"
        case .observe:
            if let log = columns.observe.logs.first {
                return "\(columns.observe.logs.count) 条 · \(shortTime(log.at))"
            }
            return ThingsTheme.dash
        case .close:
            if let at = columns.close.closedAt, !at.isEmpty {
                return "\(shortTime(at)) · \(TJFormat.signedMoney(columns.close.realized))"
            }
            return ThingsTheme.dash
        case .review:
            if !columns.review.lesson.isEmpty { return columns.review.lesson }
            if columns.review.rMultiple != nil { return TJFormat.r(columns.review.rMultiple) }
            return ThingsTheme.dash
        }
    }

    static func shortTime(_ text: String?) -> String {
        guard let text = text, !text.isEmpty else { return ThingsTheme.dash }
        if text.count >= 16 {
            let head = String(text.prefix(16))
            let parts = head.split(separator: "T")
            if parts.count == 2 {
                let day = parts[0].dropFirst(5)
                return "\(day) \(parts[1])"
            }
        }
        if text.count >= 5 {
            return String(text.suffix(5))
        }
        return text
    }
}

enum ThingsRoundFormat {
    static func shortDate(_ text: String?) -> String {
        guard let text = text, !text.isEmpty else { return ThingsTheme.dash }
        if text.count >= 10 {
            return String(text.prefix(10).dropFirst(5))
        }
        return text
    }

    static func two(_ value: Int) -> String {
        return String(format: "%02d", value)
    }
}
