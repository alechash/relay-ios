import Foundation

// Responses that combine several things (today, a day, progress, sync…). Computed server-side:
// fetch them live rather than deriving them from the local cache.

struct TaskRef: Codable, Hashable, Identifiable {
    var id: String
    var ref: String
    var title: String
    var board: String
    var status: String?
    var dueOn: String?
    var priority: String?

    enum CodingKeys: String, CodingKey {
        case id, ref, title, board, status, priority
        case dueOn = "due_on"
    }
}

struct DayHabit: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var scheduled: Bool
    var due: Bool
    var done: Bool
    var value: Double?
    var target: Double?
    var unit: String?
    var streak: Int
}

struct WorkoutTotals: Codable, Hashable {
    var count: Int
    var minutes: Double
    var volumeKg: Double
    var caloriesBurned: Double
    var titles: [String]

    enum CodingKeys: String, CodingKey {
        case count, minutes, titles
        case volumeKg = "volume_kg"
        case caloriesBurned = "calories_burned"
    }
}

struct MetricReading: Codable, Hashable {
    var name: String
    var value: Double
    var unit: String?
}

struct Journal: Codable, Hashable {
    var id: String
    var text: String
    var mood: Int?
    /// The day's one line: what would make today good.
    var intention: String?
    var updatedAt: String

    enum CodingKeys: String, CodingKey {
        case id, text, mood, intention
        case updatedAt = "updated_at"
    }
}

struct Today: Codable {
    struct Tasks: Codable {
        var overdue: [TaskRef]
        var dueToday: [TaskRef]
        var dueTomorrow: [TaskRef]
        var inProgress: [TaskRef]
        var completedToday: [TaskRef]

        enum CodingKeys: String, CodingKey {
            case overdue
            case dueToday = "due_today"
            case dueTomorrow = "due_tomorrow"
            case inProgress = "in_progress"
            case completedToday = "completed_today"
        }
    }
    struct Habits: Codable { var due: [DayHabit]; var done: [DayHabit] }
    struct Nutrition: Codable {
        var soFar: [String: Double]
        var targets: [String: Double]
        var remaining: [String: Double]
        var foodEntries: Int

        enum CodingKeys: String, CodingKey {
            case targets, remaining
            case soFar = "so_far"
            case foodEntries = "food_entries"
        }
    }
    struct Recent: Codable, Identifiable { var id: String; var kind: String; var title: String; var at: String; var by: String }

    var date: String
    var timezone: String
    var now: String
    var tasks: Tasks
    var habits: Habits
    var nutrition: Nutrition
    var waterMl: Double
    var workouts: WorkoutTotals
    var metricsToday: [MetricReading]
    var journal: Journal?
    var recentEntries: [Recent]
    var pendingSignOff: Int

    enum CodingKeys: String, CodingKey {
        case date, timezone, now, tasks, habits, nutrition, workouts, journal
        case waterMl = "water_ml"
        case metricsToday = "metrics_today"
        case recentEntries = "recent_entries"
        case pendingSignOff = "pending_sign_off"
    }
}

struct TargetProgress: Codable, Hashable {
    var target: Double
    var value: Double?
    var pct: Double?
}

struct DayTotals: Codable {
    var date: String
    /// Nutrient totals; `micros` (a nested map) is decoded separately by `nutrients`.
    var nutrition: [String: JSONValue]
    var foodEntries: Int
    var waterMl: Double
    var workouts: WorkoutTotals
    var metrics: [MetricReading]
    var entries: Int

    var nutrients: [String: Double] { nutrition.compactMapValues { $0.double } }

    enum CodingKeys: String, CodingKey {
        case date, nutrition, workouts, metrics, entries
        case foodEntries = "food_entries"
        case waterMl = "water_ml"
    }
}

struct Day: Codable {
    struct Tasks: Codable { var completed: [TaskRef]; var created: [TaskRef]; var commented: [TaskRef] }
    struct TimelineItem: Codable, Hashable { var at: String; var type: String; var kind: String; var title: String; var id: String; var by: String; var board: String? }

    var date: String
    var timezone: String
    var journal: Journal?
    var totals: DayTotals
    var progress: [String: TargetProgress]
    var habits: [DayHabit]
    var tasks: Tasks
    var entries: [LogEntry]
    var timeline: [TimelineItem]
}

struct MetricPoint: Codable, Hashable {
    var date: String
    var value: Double
    var avg7d: Double

    enum CodingKeys: String, CodingKey {
        case date, value
        case avg7d = "avg_7d"
    }
}

struct WeekRow: Codable, Hashable {
    var week: String?
    var daysLogged: Int?
    var avgCalories: Double?
    var avgProteinG: Double?
    var workouts: Int?
    var workoutMinutes: Double?
    var volumeKg: Double?

    enum CodingKeys: String, CodingKey {
        case week, workouts
        case daysLogged = "days_logged"
        case avgCalories = "avg_calories"
        case avgProteinG = "avg_protein_g"
        case workoutMinutes = "workout_minutes"
        case volumeKg = "volume_kg"
    }
}

struct HabitRate: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var schedule: String
    var completed: Int
    var scheduled: Int
    var rate: Int?
    var unit: String
}

struct PersonalRecord: Codable, Hashable, Identifiable {
    struct Heaviest: Codable, Hashable {
        var weightKg: Double
        var reps: Double?
        var date: String
        enum CodingKeys: String, CodingKey { case reps, date; case weightKg = "weight_kg" }
    }
    struct E1RM: Codable, Hashable { var value: Double; var date: String }

    var exercise: String
    var heaviest: Heaviest?
    var bestE1rm: E1RM?
    var lastDone: String
    var sessions: Int
    var newInRange: Bool
    var id: String { exercise }

    enum CodingKeys: String, CodingKey {
        case exercise, heaviest, sessions
        case bestE1rm = "best_e1rm"
        case lastDone = "last_done"
        case newInRange = "new_in_range"
    }
}

struct ProgressReport: Codable {
    struct Metric: Codable, Hashable, Identifiable {
        var name: String
        var unit: String?
        var points: Int
        var first: MetricPoint?
        var latest: MetricPoint?
        var change: Double?
        var series: [MetricPoint]
        var id: String { name }
    }

    var timezone: String
    var dateFrom: String
    var dateTo: String
    var metrics: [Metric]
    var weekly: [WeekRow]
    var personalRecords: [PersonalRecord]
    var habits: [HabitRate]

    enum CodingKeys: String, CodingKey {
        case timezone, metrics, weekly, habits
        case dateFrom = "date_from"
        case dateTo = "date_to"
        case personalRecords = "personal_records"
    }
}

struct WeeklyReport: Codable {
    struct Span: Codable { var start: String; var end: String }
    struct Week: Codable {
        var daysLogged: Int?
        var avgCalories: Double?
        var avgProteinG: Double?
        var workouts: Int?
        var workoutMinutes: Double?
        var weight: MetricPoint?
        var tasksCompleted: Int

        enum CodingKeys: String, CodingKey {
            case workouts, weight
            case daysLogged = "days_logged"
            case avgCalories = "avg_calories"
            case avgProteinG = "avg_protein_g"
            case workoutMinutes = "workout_minutes"
            case tasksCompleted = "tasks_completed"
        }
    }

    var week: Span
    var targets: [String: Double]
    var thisWeek: Week
    var previousWeek: Week
    var highlights: [String]

    enum CodingKeys: String, CodingKey {
        case week, targets, highlights
        case thisWeek = "this_week"
        case previousWeek = "previous_week"
    }
}

struct HabitList: Codable {
    var date: String
    var timezone: String
    var habits: [HabitStatus]
}

struct HabitCheck: Codable {
    /// nil after an undo.
    var entry: LogEntry?
    var habit: HabitStatus
}

struct LibraryList: Codable {
    var items: [LibraryItem]
}

struct LogPage: Codable {
    var entries: [LogEntry]
    var total: Int
    var hasMore: Bool
    var nextOffset: Int?

    enum CodingKeys: String, CodingKey {
        case entries, total
        case hasMore = "has_more"
        case nextOffset = "next_offset"
    }
}

struct ReviewQueue: Codable {
    struct Group: Codable, Hashable {
        var sessionId: String?
        var actor: ActorRef
        var client: String?
        var count: Int
        var cards: Int
        var firstAt: String
        var lastAt: String

        enum CodingKeys: String, CodingKey {
            case actor, client, count, cards
            case sessionId = "session_id"
            case firstAt = "first_at"
            case lastAt = "last_at"
        }
    }

    var pendingCount: Int
    var refs: Refs
    var groups: [Group]
    var events: [Event]

    enum CodingKeys: String, CodingKey {
        case refs, groups, events
        case pendingCount = "pending_count"
    }
}

struct EventPage: Codable {
    var events: [Event]
    var refs: Refs
    var hasMore: Bool
    var nextBeforeSeq: Int?

    enum CodingKeys: String, CodingKey {
        case events, refs
        case hasMore = "has_more"
        case nextBeforeSeq = "next_before_seq"
    }
}

struct ApproveResult: Codable { var approved: Int }
struct RejectResult: Codable { var rejected: Int }

struct SyncPage: Codable {
    struct Removed: Codable { var type: String; var id: String }
    struct Order: Codable {
        var boards: [String]?
        var habits: [String]?
        var columns: [String: [String]]
        var cards: [String: [String]]
    }
    struct Settings: Codable {
        var log: LogSettings
        var labels: [RelayLabel]
    }

    var cursor: String
    var hasMore: Bool
    var full: Bool
    var serverTime: String
    var boards: [Board]
    var columns: [Column]
    var cards: [Card]
    var comments: [Comment]
    var logs: [LogEntry]
    var library: [LibraryItem]
    var habits: [Habit]
    var removed: [Removed]
    var order: Order
    var settings: Settings

    enum CodingKeys: String, CodingKey {
        case cursor, full, boards, columns, cards, comments, logs, library, habits, removed, order, settings
        case hasMore = "has_more"
        case serverTime = "server_time"
    }
}
