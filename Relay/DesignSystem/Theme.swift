import SwiftUI

// Relay's design tokens. Every screen takes spacing, radii, colours and type from here, so the app
// reads as one system. Rules of thumb:
//   • Backgrounds: `Theme.canvas` behind screens, `Theme.surface` for cards and list rows,
//     `Theme.raised` for wells inside a card (inputs, segmented areas).
//   • Colour carries meaning, not decoration: a `LifeKind` tint says what something is,
//     `Theme.agent` marks work done by an agent, `Theme.positive` / `Theme.warning` /
//     `Theme.danger` mark state. Everything else is primary / secondary text.
//   • Numbers use the rounded design (`Theme.Typo.metric…`) so stats feel like one family.
//
// Colours live in Assets.xcassets (Canvas, Surface, SurfaceRaised, Hairline, AccentColor), each
// with a dark variant. They're referenced by name here rather than through Color extensions,
// because the asset catalog already generates symbols with those names.

enum Theme {
    // MARK: Spacing (4-pt grid)

    enum Space {
        /// 2: between a title and its subtitle
        static let xxs: CGFloat = 2
        /// 4
        static let xs: CGFloat = 4
        /// 8
        static let s: CGFloat = 8
        /// 12
        static let m: CGFloat = 12
        /// 16: card padding and screen margins
        static let l: CGFloat = 16
        /// 24: between sections
        static let xl: CGFloat = 24
        /// 32
        static let xxl: CGFloat = 32
    }

    // MARK: Radii (always continuous corners)

    enum Radius {
        /// Chips, small badges
        static let s: CGFloat = 8
        /// Icon badges, inputs, tiles inside cards
        static let m: CGFloat = 12
        /// Cards and sheets' content blocks
        static let card: CGFloat = 18
    }

    // MARK: Colour

    static let canvas = Color("Canvas")
    static let surface = Color("Surface")
    static let raised = Color("SurfaceRaised")
    static let hairline = Color("Hairline")
    static let accent = Color.accentColor

    /// Anything an AI agent did.
    static let agent = Color.purple
    static let positive = Color.green
    static let warning = Color.orange
    static let danger = Color.red

    // MARK: Type

    enum Typo {
        /// Screen greeting / hero number.
        static let hero = Font.system(.largeTitle, design: .rounded, weight: .bold)
        /// Big stat inside a ring or tile.
        static let metricLarge = Font.system(.title2, design: .rounded, weight: .semibold)
        /// Stat in a compact row.
        static let metric = Font.system(.headline, design: .rounded, weight: .semibold)
        /// Small stat / count in a badge.
        static let metricSmall = Font.system(.subheadline, design: .rounded, weight: .semibold)
        /// Card / section titles.
        static let sectionTitle = Font.system(.title3, design: .rounded, weight: .semibold)
        /// Row titles.
        static let rowTitle = Font.body.weight(.medium)
        /// Row subtitles and supporting text.
        static let rowSubtitle = Font.subheadline
        /// Timestamps, captions, footnotes.
        static let caption = Font.caption
        /// Over-line labels ("TODAY", "THIS WEEK").
        static let eyebrow = Font.caption.weight(.semibold)
    }

    // MARK: Motion

    static let spring = Animation.spring(response: 0.35, dampingFraction: 0.82)
}

/// What a life-log entry, habit or task *is*. Gives every kind one symbol and one tint, used for
/// icon badges, rings, chips and charts everywhere in the app.
enum LifeKind: String, CaseIterable, Identifiable, Hashable {
    case food, water, workout, metric, habit, journal, task, other

    var id: String { rawValue }

    /// From a server `kind` string (log entries, timeline items, events).
    init(kind: String) {
        switch kind {
        case "food", "nutrition", "meal": self = .food
        case "water": self = .water
        case "workout": self = .workout
        case "metric", "weight": self = .metric
        case "habit": self = .habit
        case "journal", "note": self = .journal
        case "card", "task", "comment": self = .task
        default: self = .other
        }
    }

    var title: String {
        switch self {
        case .food: return "Food"
        case .water: return "Water"
        case .workout: return "Workout"
        case .metric: return "Body"
        case .habit: return "Habit"
        case .journal: return "Journal"
        case .task: return "Task"
        case .other: return "Note"
        }
    }

    var symbol: String {
        switch self {
        case .food: return "fork.knife"
        case .water: return "drop.fill"
        case .workout: return "figure.run"
        case .metric: return "scalemass.fill"
        case .habit: return "checkmark.circle.fill"
        case .journal: return "book.closed.fill"
        case .task: return "square.stack.fill"
        case .other: return "square.and.pencil"
        }
    }

    var tint: Color {
        switch self {
        case .food: return .orange
        case .water: return .cyan
        case .workout: return .green
        case .metric: return .pink
        case .habit: return .teal
        case .journal: return .indigo
        case .task: return .blue
        case .other: return .gray
        }
    }
}

extension LogEntry {
    var lifeKind: LifeKind { LifeKind(kind: kind) }
}

extension ActorRef {
    /// Changes by an agent (as opposed to you, from this app, the web UI or a personal token).
    var isAgent: Bool { kind == "agent" }
}
