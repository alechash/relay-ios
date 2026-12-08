import Foundation

// Mirrors the server's response schemas (GET /api/v1/openapi.json → components.schemas).
// Timestamps stay as ISO 8601 strings and calendar dates as YYYY-MM-DD strings; see `RelayDate`.
// Enum-like fields (kind, status, priority…) are plain strings so new server values never break decoding.

struct ActorRef: Codable, Hashable {
    var id: String
    var name: String
    var kind: String
}

struct Board: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var description: String
    var position: Double
    var agentAutoApprove: [String]
    var archived: Bool
    var archivedAt: String?
    var createdAt: String
    var updatedAt: String
    var version: Int
    /// Only on list_boards.
    var cardCount: Int?
    var pendingReviews: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, description, position, archived, version
        case agentAutoApprove = "agent_auto_approve"
        case archivedAt = "archived_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case cardCount = "card_count"
        case pendingReviews = "pending_reviews"
    }
}

struct Column: Codable, Identifiable, Hashable {
    var id: String
    var boardId: String
    var name: String
    var wipLimit: Int?
    var isDone: Bool
    /// backlog | todo | in_progress | review | done | nil
    var category: String?
    var position: Double
    var archived: Bool
    var archivedAt: String?
    var createdAt: String
    var updatedAt: String
    var version: Int

    enum CodingKeys: String, CodingKey {
        case id, name, category, position, archived, version
        case boardId = "board_id"
        case wipLimit = "wip_limit"
        case isDone = "is_done"
        case archivedAt = "archived_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

struct Comment: Codable, Identifiable, Hashable {
    var id: String
    var cardId: String
    var body: String
    var author: ActorRef
    var createdAt: String
    var deleted: Bool

    enum CodingKeys: String, CodingKey {
        case id, body, author, deleted
        case cardId = "card_id"
        case createdAt = "created_at"
    }
}

/// A card. get_card / update_card / move_card also fill `columnName`, `boardName` and `comments`.
struct Card: Codable, Identifiable, Hashable {
    var id: String
    var number: Int
    var ref: String
    var boardId: String
    var columnId: String
    var title: String
    var description: String
    var labels: [String]
    /// none | low | medium | high | urgent
    var priority: String
    var assignee: String?
    var dueOn: String?
    var position: Double
    var archived: Bool
    var archivedAt: String?
    var completedAt: String?
    var createdAt: String
    var updatedAt: String
    var createdBy: ActorRef
    var updatedBy: ActorRef
    var version: Int
    var pendingReviews: Int?
    var commentCount: Int?
    var columnName: String?
    var boardName: String?
    var comments: [Comment]?

    enum CodingKeys: String, CodingKey {
        case id, number, ref, title, description, labels, priority, assignee, position, archived, version, comments
        case boardId = "board_id"
        case columnId = "column_id"
        case dueOn = "due_on"
        case archivedAt = "archived_at"
        case completedAt = "completed_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case createdBy = "created_by"
        case updatedBy = "updated_by"
        case pendingReviews = "pending_reviews"
        case commentCount = "comment_count"
        case columnName = "column_name"
        case boardName = "board_name"
    }
}

struct RelayLabel: Codable, Hashable, Identifiable {
    var name: String
    var hue: Double
    var color: String
    var textColor: String
    var darkColor: String
    var darkTextColor: String
    var custom: Bool
    var count: Int?
    var id: String { name.lowercased() }

    enum CodingKeys: String, CodingKey {
        case name, hue, color, custom, count
        case textColor = "text_color"
        case darkColor = "dark_color"
        case darkTextColor = "dark_text_color"
    }
}

/// One life-log entry. `data` depends on `kind`; see the typed accessors in LogData.swift.
struct LogEntry: Codable, Identifiable, Hashable {
    var id: String
    var kind: String
    var title: String
    var occurredAt: String
    /// Local day (Relay time zone) this entry counts toward.
    var date: String
    var data: [String: JSONValue]
    var notes: String
    var tags: [String]
    var cardId: String?
    var source: String?
    var externalId: String?
    var deleted: Bool
    var createdAt: String
    var updatedAt: String
    var createdBy: ActorRef
    var updatedBy: ActorRef
    var version: Int
    /// On writes: created | updated | unchanged | kept_deleted
    var status: String?

    enum CodingKeys: String, CodingKey {
        case id, kind, title, date, data, notes, tags, source, deleted, version, status
        case occurredAt = "occurred_at"
        case cardId = "card_id"
        case externalId = "external_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case createdBy = "created_by"
        case updatedBy = "updated_by"
    }
}

struct LibraryItem: Codable, Identifiable, Hashable {
    var id: String
    /// food | meal | workout
    var kind: String
    var name: String
    var aliases: [String]
    var data: [String: JSONValue]
    var notes: String
    var useCount: Int
    var lastUsedAt: String?
    var archived: Bool
    var createdAt: String
    var updatedAt: String
    var version: Int

    enum CodingKeys: String, CodingKey {
        case id, kind, name, aliases, data, notes, archived, version
        case useCount = "use_count"
        case lastUsedAt = "last_used_at"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

struct Habit: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var description: String
    /// daily | weekdays | weekly (weekly uses timesPerWeek)
    var schedule: String
    var timesPerWeek: Int?
    /// 0 = Sunday … 6 = Saturday (used when schedule is "weekdays")
    var weekdays: [Int]
    var targetValue: Double?
    var unit: String?
    var position: Double
    var archived: Bool
    var createdAt: String
    var updatedAt: String
    var version: Int

    enum CodingKeys: String, CodingKey {
        case id, name, description, schedule, weekdays, unit, position, archived, version
        case timesPerWeek = "times_per_week"
        case targetValue = "target_value"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

struct HabitDay: Codable, Hashable {
    var date: String
    var scheduled: Bool
    var done: Bool
    var value: Double?
    var due: Bool?
}

/// A habit with today's state, streaks and the last 14 days (list_habits, check_habit).
struct HabitStatus: Codable, Identifiable, Hashable {
    struct Week: Codable, Hashable { var done: Int; var target: Int? }
    struct Streak: Codable, Hashable { var current: Int; var best: Int; var unit: String }

    var id: String
    var name: String
    var description: String
    var schedule: String
    var timesPerWeek: Int?
    var weekdays: [Int]
    var targetValue: Double?
    var unit: String?
    var position: Double
    var archived: Bool
    var version: Int
    var today: HabitDay
    var thisWeek: Week
    var streak: Streak
    var last14: [HabitDay]

    enum CodingKeys: String, CodingKey {
        case id, name, description, schedule, weekdays, unit, position, archived, version, today, streak
        case timesPerWeek = "times_per_week"
        case targetValue = "target_value"
        case thisWeek = "this_week"
        case last14 = "last_14"
    }
}

struct LogSettings: Codable, Hashable {
    var timezone: String?
    /// calories, protein_g, carbs_g, fat_g, fiber_g, sugar_g, sodium_mg, water_ml, workouts_per_week, workout_minutes_per_week
    var targets: [String: Double]
    var agentAutoApprove: Bool
    var effectiveTimezone: String?

    enum CodingKeys: String, CodingKey {
        case timezone, targets
        case agentAutoApprove = "agent_auto_approve"
        case effectiveTimezone = "effective_timezone"
    }
}

struct Review: Codable, Hashable {
    /// none | pending | approved | rejected
    var status: String
    var reviewedAt: String?
    var reviewedBy: ActorRef?
    var autoApproved: Bool
    var note: String?

    enum CodingKeys: String, CodingKey {
        case status, note
        case reviewedAt = "reviewed_at"
        case reviewedBy = "reviewed_by"
        case autoApproved = "auto_approved"
    }
}

/// One recorded change (history, sign-off queue).
struct Event: Codable, Identifiable, Hashable {
    struct CardRef: Codable, Hashable { var id: String; var number: Int?; var ref: String?; var title: String? }

    var id: String
    var seq: Int
    var createdAt: String
    var actor: ActorRef
    var via: String
    var client: String?
    var sessionId: String?
    var reason: String?
    var entityType: String
    var entityId: String
    var boardId: String?
    var cardId: String?
    var action: String
    var changes: [String]
    var before: [String: JSONValue]?
    var after: [String: JSONValue]?
    var review: Review
    var revertedBy: String?
    var revertOf: String?
    /// Only in list_reviews.
    var card: CardRef?

    enum CodingKeys: String, CodingKey {
        case id, seq, actor, via, client, reason, action, changes, before, after, review, card
        case createdAt = "created_at"
        case sessionId = "session_id"
        case entityType = "entity_type"
        case entityId = "entity_id"
        case boardId = "board_id"
        case cardId = "card_id"
        case revertedBy = "reverted_by"
        case revertOf = "revert_of"
    }
}

struct Refs: Codable, Hashable {
    struct CardRef: Codable, Hashable { var ref: String; var title: String }
    var columns: [String: String]
    var boards: [String: String]
    var cards: [String: CardRef]
}

struct Me: Codable {
    var actor: ActorRef
    var scope: String
    var requiresReview: Bool
    var canReview: Bool
    var apiVersion: Int
    var serverVersion: String
    var schemaVersion: Int
    var serverTime: String

    enum CodingKeys: String, CodingKey {
        case actor, scope
        case requiresReview = "requires_review"
        case canReview = "can_review"
        case apiVersion = "api_version"
        case serverVersion = "server_version"
        case schemaVersion = "schema_version"
        case serverTime = "server_time"
    }
}
