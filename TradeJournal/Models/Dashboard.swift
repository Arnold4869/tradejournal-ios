import Foundation

/// `top_tags` inside `/dashboard` (lowercase keys, unlike `/stats`).
struct DashboardTag: Decodable, Identifiable {
    var tag: String
    var count: Int

    var id: String { return tag }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.tag = c.tjValue(String.self, .tag, "")
        self.count = c.tjValue(Int.self, .count, 0)
    }

    private enum CodingKeys: String, CodingKey {
        case tag = "tag"
        case count = "count"
    }
}

struct Dashboard: Decodable {
    /// status = planned or entered
    var activePlans: [Plan]
    /// status = watching
    var watchTodos: [Watch]
    var monthCount: Int
    var monthWins: Int
    var monthWinRate: Double
    /// nil when no closed trade this month has an R
    var monthAvgR: Double?
    var monthPnL: Double
    var topTags: [DashboardTag]
    /// closed but not reviewed
    var pendingCount: Int
    var openWatch: Int
    var positionCount: Int

    static let empty = Dashboard(activePlans: [], watchTodos: [], monthCount: 0,
                                 monthWins: 0, monthWinRate: 0, monthAvgR: nil,
                                 monthPnL: 0, topTags: [], pendingCount: 0,
                                 openWatch: 0, positionCount: 0)

    init(activePlans: [Plan], watchTodos: [Watch], monthCount: Int, monthWins: Int,
         monthWinRate: Double, monthAvgR: Double?, monthPnL: Double,
         topTags: [DashboardTag], pendingCount: Int, openWatch: Int, positionCount: Int) {
        self.activePlans = activePlans
        self.watchTodos = watchTodos
        self.monthCount = monthCount
        self.monthWins = monthWins
        self.monthWinRate = monthWinRate
        self.monthAvgR = monthAvgR
        self.monthPnL = monthPnL
        self.topTags = topTags
        self.pendingCount = pendingCount
        self.openWatch = openWatch
        self.positionCount = positionCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.activePlans = c.tjValue([Plan].self, .activePlans, [])
        self.watchTodos = c.tjValue([Watch].self, .watchTodos, [])
        self.monthCount = c.tjValue(Int.self, .monthCount, 0)
        self.monthWins = c.tjValue(Int.self, .monthWins, 0)
        self.monthWinRate = c.tjValue(Double.self, .monthWinRate, 0)
        self.monthAvgR = c.tjOptional(Double.self, .monthAvgR)
        self.monthPnL = c.tjValue(Double.self, .monthPnL, 0)
        self.topTags = c.tjValue([DashboardTag].self, .topTags, [])
        self.pendingCount = c.tjValue(Int.self, .pendingCount, 0)
        self.openWatch = c.tjValue(Int.self, .openWatch, 0)
        self.positionCount = c.tjValue(Int.self, .positionCount, 0)
    }

    private enum CodingKeys: String, CodingKey {
        case activePlans = "active_plans"
        case watchTodos = "watch_todos"
        case monthCount = "month_count"
        case monthWins = "month_wins"
        case monthWinRate = "month_win_rate"
        case monthAvgR = "month_avg_r"
        case monthPnL = "month_pnl"
        case topTags = "top_tags"
        case pendingCount = "pending_count"
        case openWatch = "open_watch"
        case positionCount = "position_count"
    }
}

struct PlanListResponse: Decodable {
    var plans: [Plan]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.plans = c.tjValue([Plan].self, .plans, [])
    }

    private enum CodingKeys: String, CodingKey {
        case plans = "plans"
    }
}
