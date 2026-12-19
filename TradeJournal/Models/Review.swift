import Foundation

struct Review: Codable, Equatable {
    var id: Int
    var result: String
    /// Hand-typed note from the review form. The app never displays or uses it:
    /// every statistic reads `PnL.rMultiple` (system R) instead.
    var rMultiple: Double?
    var pnl: Double?
    var deviationTags: [String]
    var executionNote: String
    var psychNote: String
    var lesson: String
    var followedPlan: Bool?
    var reviewedAt: String

    var resultEnum: ReviewResult? { return ReviewResult(rawValue: result) }
    var resultLabel: String { return resultEnum?.label ?? result }

    init(id: Int, result: String, deviationTags: [String], executionNote: String,
         psychNote: String, lesson: String, followedPlan: Bool?) {
        self.id = id
        self.result = result
        self.rMultiple = nil
        self.pnl = nil
        self.deviationTags = deviationTags
        self.executionNote = executionNote
        self.psychNote = psychNote
        self.lesson = lesson
        self.followedPlan = followedPlan
        self.reviewedAt = ""
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.tjValue(Int.self, .id, 0)
        self.result = c.tjValue(String.self, .result, "open")
        self.rMultiple = c.tjOptional(Double.self, .rMultiple)
        self.pnl = c.tjOptional(Double.self, .pnl)
        self.deviationTags = c.tjValue([String].self, .deviationTags, [])
        self.executionNote = c.tjValue(String.self, .executionNote, "")
        self.psychNote = c.tjValue(String.self, .psychNote, "")
        self.lesson = c.tjValue(String.self, .lesson, "")
        self.followedPlan = c.tjOptional(Bool.self, .followedPlan)
        self.reviewedAt = c.tjValue(String.self, .reviewedAt, "")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(result, forKey: .result)
        try c.encode(deviationTags, forKey: .deviationTags)
        try c.encode(executionNote, forKey: .executionNote)
        try c.encode(psychNote, forKey: .psychNote)
        try c.encode(lesson, forKey: .lesson)
        try c.encodeIfPresent(followedPlan, forKey: .followedPlan)
        try c.encode(reviewedAt, forKey: .reviewedAt)
        // r_multiple and pnl are intentionally not written by the client.
    }
    private enum CodingKeys: String, CodingKey {
        case id = "id"
        case result = "result"
        case rMultiple = "r_multiple"
        case pnl = "pnl"
        case deviationTags = "deviation_tags"
        case executionNote = "execution_note"
        case psychNote = "psych_note"
        case lesson = "lesson"
        case followedPlan = "followed_plan"
        case reviewedAt = "reviewed_at"
    }
}
