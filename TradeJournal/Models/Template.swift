import Foundation

/// One checklist / psych-check row: a stable `key` plus its display `label`.
struct CheckItem: Codable, Identifiable, Equatable {
    var key: String
    var label: String

    var id: String { return key }

    init(key: String, label: String) {
        self.key = key
        self.label = label
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.key = c.tjValue(String.self, .key, "")
        self.label = c.tjValue(String.self, .label, "")
    }

    private enum CodingKeys: String, CodingKey {
        case key = "key"
        case label = "label"
    }
}

struct StrategyTemplate: Codable, Identifiable, Equatable {
    var id: Int
    var name: String
    var kind: String
    var description: String
    var entryCriteria: [CheckItem]
    var exitRules: [String]
    var stopRules: [String]
    /// The trading-psychology self-check list. Core feature: always rendered in
    /// full, with a note field per item.
    var psychChecks: [CheckItem]
    var isBuiltin: Bool

    var kindLabel: String { return StrategyKind.label(for: kind) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.tjValue(Int.self, .id, 0)
        self.name = c.tjValue(String.self, .name, "")
        self.kind = c.tjValue(String.self, .kind, "")
        self.description = c.tjValue(String.self, .description, "")
        self.entryCriteria = c.tjValue([CheckItem].self, .entryCriteria, [])
        self.exitRules = c.tjValue([String].self, .exitRules, [])
        self.stopRules = c.tjValue([String].self, .stopRules, [])
        self.psychChecks = c.tjValue([CheckItem].self, .psychChecks, [])
        self.isBuiltin = c.tjValue(Bool.self, .isBuiltin, false)
    }

    private enum CodingKeys: String, CodingKey {
        case id = "id"
        case name = "name"
        case kind = "kind"
        case description = "description"
        case entryCriteria = "entry_criteria"
        case exitRules = "exit_rules"
        case stopRules = "stop_rules"
        case psychChecks = "psych_checks"
        case isBuiltin = "is_builtin"
    }
}

struct TemplateListResponse: Decodable {
    var templates: [StrategyTemplate]
    var moodTags: [String]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.templates = c.tjValue([StrategyTemplate].self, .templates, [])
        self.moodTags = c.tjValue([String].self, .moodTags, MoodVocabulary.fallback)
    }

    private enum CodingKeys: String, CodingKey {
        case templates = "templates"
        case moodTags = "mood_tags"
    }
}
