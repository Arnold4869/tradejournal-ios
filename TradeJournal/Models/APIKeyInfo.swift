import Foundation

/// One long-lived API credential, as listed by `GET /api/v1/keys`.
///
/// The plaintext token is never in this response: the server stores only a hash,
/// so this is purely for showing the user what exists and letting them revoke it.
struct APIKeyInfo: Codable, Identifiable, Equatable {
    var id: Int
    var label: String
    /// First few characters, enough to tell two keys apart.
    var prefix: String
    var createdAt: String
    var lastUsedAt: String?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = c.tjValue(Int.self, .id, 0)
        self.label = c.tjValue(String.self, .label, "")
        self.prefix = c.tjValue(String.self, .prefix, "")
        self.createdAt = c.tjValue(String.self, .createdAt, "")
        self.lastUsedAt = c.tjOptional(String.self, .lastUsedAt)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case label
        case prefix
        case createdAt = "created_at"
        case lastUsedAt = "last_used_at"
    }
}

struct APIKeyListResponse: Decodable {
    var keys: [APIKeyInfo]

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.keys = c.tjValue([APIKeyInfo].self, .keys, [])
    }

    private enum CodingKeys: String, CodingKey {
        case keys
    }
}
