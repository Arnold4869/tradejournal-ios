import Foundation

/// One checklist / psych-check row: a stable `key` plus its display `label`.
struct CheckItem: Codable, Identifiable, Equatable, Hashable {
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

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(key, forKey: .key)
        try c.encode(label, forKey: .label)
    }

    private enum CodingKeys: String, CodingKey {
        case key = "key"
        case label = "label"
    }
}

struct StrategyTemplate: Decodable, Identifiable, Equatable, Hashable {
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
    /// Whether the server holds a factory snapshot this strategy can be reset
    /// to. Older servers do not send the key at all, so a missing field means
    /// "no default" and the edit screen simply offers no reset button.
    var hasDefault: Bool

    var kindLabel: String { return StrategyKind.label(for: kind) }

    /// 策略选单里那一行的文案：「名称 · 类别」。
    ///
    /// 两者相同时只显示一次。内置策略的模板名和类别名都是产品词，1.15.0 把
    /// 「抓底/左侧」与 `bottom` 的显示名一起改成「抄底」之后，「抄底 · 抄底」
    /// 这种重复就真的出现了——看着像渲染出错。
    var pickerLabel: String {
        let kind = kindLabel
        if kind.isEmpty || name == kind {
            return name
        }
        return "\(name) · \(kind)"
    }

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
        self.hasDefault = c.tjValue(Bool.self, .hasDefault, false)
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
        case hasDefault = "has_default"
    }
}

/// The writable shape of a strategy. Keys are explicit so the server's
/// snake_case contract cannot drift from the Swift property names.
struct TemplateBody: Encodable {
    var name: String
    var kind: String
    var description: String
    var entryCriteria: [CheckItem]
    var exitRules: [String]
    var stopRules: [String]
    var psychChecks: [CheckItem]

    private enum CodingKeys: String, CodingKey {
        case name = "name"
        case kind = "kind"
        case description = "description"
        case entryCriteria = "entry_criteria"
        case exitRules = "exit_rules"
        case stopRules = "stop_rules"
        case psychChecks = "psych_checks"
    }

    init(name: String, kind: String, description: String,
         entryCriteria: [CheckItem], exitRules: [String],
         stopRules: [String], psychChecks: [CheckItem]) {
        self.name = name
        self.kind = kind
        self.description = description
        self.entryCriteria = entryCriteria
        self.exitRules = exitRules
        self.stopRules = stopRules
        self.psychChecks = psychChecks
    }

    /// Build from an existing strategy, so "编辑" starts from its current state.
    init(from t: StrategyTemplate) {
        self.init(name: t.name, kind: t.kind, description: t.description,
                  entryCriteria: t.entryCriteria, exitRules: t.exitRules,
                  stopRules: t.stopRules, psychChecks: t.psychChecks)
    }
}

struct TemplateEnvelope: Decodable {
    var template: StrategyTemplate

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.template = try c.decode(StrategyTemplate.self, forKey: .template)
    }

    private enum CodingKeys: String, CodingKey {
        case template = "template"
    }
}

struct DuplicateBody: Encodable {
    var name: String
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
