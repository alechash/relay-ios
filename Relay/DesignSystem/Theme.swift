import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// Relay's design tokens: the "Daybook" language described in DESIGN.md at the repo root.
// Feature code takes every colour, font, space and radius from here.
//
// • Paper, ink and one ember. `canvas` behind screens, `surface` for cards, `raised` for wells,
//   `ink` for text (`.secondary` / `.tertiary` derive from it), `accent` (ember) for now and selected.
// • Each life area has one muted hue, reached through `LifeKind.tint`.
// • New York (serif) is the reading voice: titles, the day header, the intention, journal text and
//   hero figures. SF Pro is everything else.
//
// Colours live in Assets.xcassets with dark variants. They're referenced by name rather than
// through Color extensions, because the asset catalog already generates symbols with those names.

enum Theme {
    // MARK: Spacing (4-pt grid)

    enum Space {
        /// 2: between a title and its subtitle
        static let xxs: CGFloat = 2
        /// 4
        static let xs: CGFloat = 4
        /// 8
        static let s: CGFloat = 8
        /// 12: inside a section
        static let m: CGFloat = 12
        /// 16: card padding
        static let l: CGFloat = 16
        /// 20: screen side margins
        static let page: CGFloat = 20
        /// 24
        static let xl: CGFloat = 24
        /// 32: between sections
        static let xxl: CGFloat = 32
    }

    // MARK: Radii (always continuous corners)

    enum Radius {
        /// Small badges
        static let s: CGFloat = 8
        /// Icon badges, inputs, tiles and wells inside cards
        static let m: CGFloat = 12
        /// Cards
        static let card: CGFloat = 20
    }

    // MARK: Colour

    static let canvas = Color("Canvas")
    static let surface = Color("Surface")
    static let raised = Color("SurfaceRaised")
    static let hairline = Color("Hairline")
    static let ink = Color("Ink")
    /// Ember: today, selection, links, the intention.
    static let accent = Color.accentColor

    /// Anything an AI agent did (iris).
    static let agent = Color("Iris")
    static let positive = Color("Moss")
    /// Gentle attention (streaks, "in progress"): ember, not alarm.
    static let warning = Color.accentColor
    /// Only when something is actually wrong (overdue, reject, delete).
    static let danger = Color("Brick")

    // Life-area hues (prefer `LifeKind.tint`).
    static let ochre = Color("Ochre")
    static let lake = Color("Lake")
    static let moss = Color("Moss")
    static let rose = Color("Rose")
    static let teal = Color("Spruce")
    static let plum = Color("Plum")
    static let slate = Color("Slate")

    // MARK: Type

    enum Typo {
        /// Day / screen header (serif).
        static let display = Font.system(.largeTitle, design: .serif, weight: .bold)
        /// Hero figure: a number that is the point of its card (serif).
        static let figure = Font.system(.title, design: .serif, weight: .semibold)
        /// Section titles (serif).
        static let sectionTitle = Font.system(.title3, design: .serif, weight: .semibold)
        /// The intention, a quote, a sentence that reads the day (serif).
        static let statement = Font.system(.title3, design: .serif)
        /// Journal and other reading text (serif).
        static let reading = Font.system(.body, design: .serif)
        /// Row titles.
        static let rowTitle = Font.body.weight(.medium)
        /// Row subtitles and supporting text.
        static let rowSubtitle = Font.subheadline
        /// A stat inside a row.
        static let metric = Font.headline
        /// Timestamps, captions, footnotes.
        static let caption = Font.caption
        /// Over-line labels ("TODAY", "THIS WEEK").
        static let eyebrow = Font.caption.weight(.semibold)

        // Older names, kept so every screen moves to the new voice together.
        static var hero: Font { display }
        static var metricLarge: Font { Font.system(.title2, design: .serif, weight: .semibold) }
        static var metricSmall: Font { Font.subheadline.weight(.semibold) }
    }

    // MARK: Motion

    /// State changes: quick, settled, no bounce.
    static let spring = Animation.spring(response: 0.35, dampingFraction: 0.85)

    /// `spring`, or nil (snap) when Reduce Motion is on.
    static var animation: Animation? {
        #if canImport(UIKit)
        return UIAccessibility.isReduceMotionEnabled ? nil : spring
        #else
        return spring
        #endif
    }

    /// Navigation bars in the reading voice (serif titles, ink colour). Call once at launch.
    static func applyChrome() {
        #if os(iOS)
        func serif(_ style: UIFont.TextStyle, _ weight: UIFont.Weight) -> UIFont {
            let base = UIFont.preferredFont(forTextStyle: style)
            let weighted = base.fontDescriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight.rawValue]])
            let descriptor = weighted.withDesign(.serif) ?? weighted
            return UIFont(descriptor: descriptor, size: 0)
        }
        let ink = UIColor(named: "Ink") ?? .label
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: serif(.largeTitle, .bold), .foregroundColor: ink]
        bar.titleTextAttributes = [.font: serif(.headline, .semibold), .foregroundColor: ink]
        #endif
    }
}

/// What a life-log entry, habit or task *is*. One symbol and one hue per kind, used for icon
/// badges, meters, chips and charts everywhere in the app.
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

    /// The concrete noun ("Logged food", "Water").
    var title: String {
        switch self {
        case .food: return "Food"
        case .water: return "Water"
        case .workout: return "Workout"
        case .metric: return "Measure"
        case .habit: return "Habit"
        case .journal: return "Journal"
        case .task: return "Task"
        case .other: return "Note"
        }
    }

    /// The life-area word used for headings and meters (DESIGN.md § Vocabulary).
    var area: String {
        switch self {
        case .food: return "Nourish"
        case .water: return "Hydrate"
        case .workout: return "Move"
        case .metric: return "Measures"
        case .habit: return "Rhythms"
        case .journal: return "Mind"
        case .task: return "Plans"
        case .other: return "Notes"
        }
    }

    var symbol: String {
        switch self {
        case .food: return "fork.knife"
        case .water: return "drop.fill"
        case .workout: return "figure.walk"
        case .metric: return "heart.text.square.fill"
        case .habit: return "circle.dotted.circle"
        case .journal: return "text.book.closed.fill"
        case .task: return "square.stack.fill"
        case .other: return "square.and.pencil"
        }
    }

    var tint: Color {
        switch self {
        case .food: return Theme.ochre
        case .water: return Theme.lake
        case .workout: return Theme.moss
        case .metric: return Theme.rose
        case .habit: return Theme.teal
        case .journal: return Theme.plum
        case .task: return Theme.slate
        case .other: return Color.secondary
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

/// Time-of-day phrasing.
enum DayPart {
    case morning, afternoon, evening, night

    init(_ date: Date = Date()) {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: self = .morning
        case 12..<18: self = .afternoon
        case 18..<23: self = .evening
        default: self = .night
        }
    }

    var greeting: String {
        switch self {
        case .morning: return "Good morning"
        case .afternoon: return "Good afternoon"
        case .evening: return "Good evening"
        case .night: return "Still up"
        }
    }

    /// After 6 pm the day turns toward reflection.
    var isReflective: Bool { self == .evening || self == .night }
}
