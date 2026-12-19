import Foundation

/// One row of `GET /reviews?limit=`.
///
/// This payload is the joined review view: it carries plan context (`symbol`,
/// `name`, `strategy_name`, `direction`, `plan_status`) and its `pnl` is the
/// SYSTEM P&L. It has no `r_multiple` key at all, so there is nothing here that
/// could accidentally surface the hand-typed review R.
struct ReviewRow: Decodable, Identifiable {
    var planID: Int
    var result: String
    var pnl: Double?
    var deviationTags: [String]
    var executionNote: String
    var psychNote: String
    var lesson: String
    var followedPlan: Bool?
    var reviewedAt: String
    var symbol: String
    var name: String
    var strategyName: String
    var direction: String
    var planStatus: String

    var id: Int { return planID }

    var resultLabel: String { return TJLabel.result(result) }
    var followedLabel: String {
        guard let followedPlan = followedPlan else { return "未记录" }
        return followedPlan ? "按计划" : "没按计划"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.planID = c.tjValue(Int.self, .planID, 0)
        self.result = c.tjValue(String.self, .result, "open")
        self.pnl = c.tjOptional(Double.self, .pnl)
        self.deviationTags = c.tjValue([String].self, .deviationTags, [])
        self.executionNote = c.tjValue(String.self, .executionNote, "")
        self.psychNote = c.tjValue(String.self, .psychNote, "")
        self.lesson = c.tjValue(String.self, .lesson, "")
        self.followedPlan = c.tjOptional(Bool.self, .followedPlan)
        self.reviewedAt = c.tjValue(String.self, .reviewedAt, "")
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.name = c.tjValue(String.self, .name, "")
        self.strategyName = c.tjValue(String.self, .strategyName, "")
        self.direction = c.tjValue(String.self, .direction, "")
        self.planStatus = c.tjValue(String.self, .planStatus, "")
    }

    private enum CodingKeys: String, CodingKey {
        case planID = "plan_id"
        case result = "result"
        case pnl = "pnl"
        case deviationTags = "deviation_tags"
        case executionNote = "execution_note"
        case psychNote = "psych_note"
        case lesson = "lesson"
        case followedPlan = "followed_plan"
        case reviewedAt = "reviewed_at"
        case symbol = "symbol"
        case name = "name"
        case strategyName = "strategy_name"
        case direction = "direction"
        case planStatus = "plan_status"
    }
}

struct ReviewListResponse: Decodable {
    var reviews: [ReviewRow]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.reviews = c.tjValue([ReviewRow].self, .reviews, [])
    }

    private enum CodingKeys: String, CodingKey {
        case reviews = "reviews"
    }
}
