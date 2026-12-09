import Foundation
import SwiftUI

// The Daybook components (DESIGN.md § Components): the pieces that make a screen read like a page
// rather than a dashboard: a header that says what the day is, a calm line when agents need you,
// meters that speak in words, and a mood picker.

// MARK: - DayHeader

/// Eyebrow date, serif display title and one sentence that reads the day. Every top-level screen
/// opens with this shape.
struct DayHeader: View {
    let eyebrow: String
    let title: String
    var sentence: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Eyebrow(text: eyebrow, tint: Theme.accent)
            Text(title)
                .font(Theme.Typo.display)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let sentence, !sentence.isEmpty {
                Text(sentence)
                    .font(Theme.Typo.rowSubtitle)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Space.xs)
        .padding(.top, Theme.Space.s)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - AgentNote

/// The one calm line that says agents need you: "✦ Claude made 3 changes for you to check ›".
/// The only way agent attention is surfaced on Today.
struct AgentNote: View {
    let count: Int
    /// Names of the agents with pending changes.
    var agents: [String] = []
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.m) {
                Image(systemName: "sparkles")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.agent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text(sentence)
                        .font(Theme.Typo.rowTitle)
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                    Text("Applied already. Keep or undo in Inbox.")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: Theme.Space.s)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.agent.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.agent.opacity(0.25), lineWidth: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Inbox")
    }

    private var sentence: String {
        let things = count == 1 ? "1 change" : "\(count) changes"
        let who = agents.count == 1 ? agents[0] : "Your agents"
        return "\(who) made \(things) for you to check"
    }
}

// MARK: - BalanceMeter

/// One life area against its target, in words first: "Hydrate · About halfway · 1,250 / 2,500 ml"
/// over a thin bar in the area's hue. Replaces rings and gauges.
struct BalanceMeter<Accessory: View>: View {
    let kind: LifeKind
    var title: String
    let value: Double
    let target: Double?
    let unit: String
    @ViewBuilder var accessory: () -> Accessory

    init(kind: LifeKind, title: String? = nil, value: Double, target: Double?, unit: String, @ViewBuilder accessory: @escaping () -> Accessory) {
        self.kind = kind
        self.title = title ?? kind.area
        self.value = value
        self.target = target
        self.unit = unit
        self.accessory = accessory
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .center, spacing: Theme.Space.m) {
                Image(systemName: kind.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(kind.tint)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text(title)
                        .font(Theme.Typo.rowTitle)
                        .foregroundStyle(Theme.ink)
                    Text(status)
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: Theme.Space.s)
                amount
                accessory()
            }
            if let target, target > 0 {
                BalanceBar(progress: value / target, tint: kind.tint)
                    .padding(.leading, 24 + Theme.Space.m)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityValue("\(status), \(spoken)")
    }

    private var amount: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(Fmt.num(value.rounded()))
                .font(Theme.Typo.metric)
                .foregroundStyle(Theme.ink)
            Text(target.map { " / \(Fmt.num($0)) \(unit)" } ?? " \(unit)")
                .font(Theme.Typo.caption)
                .foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private var spoken: String {
        target.map { "\(Fmt.num(value)) of \(Fmt.num($0)) \(unit)" } ?? "\(Fmt.num(value)) \(unit)"
    }

    /// Plain-language progress. Calm on both sides of the target.
    private var status: String {
        BalanceMeterStatus.text(value: value, target: target)
    }
}

extension BalanceMeter where Accessory == EmptyView {
    init(kind: LifeKind, title: String? = nil, value: Double, target: Double?, unit: String) {
        self.init(kind: kind, title: title, value: value, target: target, unit: unit) { EmptyView() }
    }
}

enum BalanceMeterStatus {
    static func text(value: Double, target: Double?) -> String {
        guard let target, target > 0 else { return value > 0 ? "No target set" : "Nothing yet" }
        let ratio = value / target
        switch ratio {
        case ..<0.01: return "Nothing yet"
        case ..<0.3: return "Just started"
        case ..<0.65: return "About halfway"
        case ..<0.95: return "Nearly there"
        case ..<1.1: return "On target"
        default: return "Past your target"
        }
    }
}

/// The 6-pt bar under a meter (0…1, clamped).
struct BalanceBar: View {
    let progress: Double
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let p = max(0, min(progress, 1))
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.raised)
                Capsule()
                    .fill(tint)
                    .frame(width: p > 0 ? max(6, geo.size.width * p) : 0)
            }
        }
        .frame(height: 6)
        .animation(Theme.animation, value: progress)
        .accessibilityHidden(true)
    }
}

// MARK: - MoodPicker

/// Five faces from low to great. Tap to set; tap the selected face again to clear.
struct MoodPicker: View {
    let selection: Int?
    let onChange: (Int?) -> Void

    struct Mood: Hashable {
        let value: Int
        let face: String
        let word: String
    }

    static let moods: [Mood] = [
        Mood(value: 1, face: "😞", word: "Low"),
        Mood(value: 2, face: "😕", word: "Meh"),
        Mood(value: 3, face: "😐", word: "Okay"),
        Mood(value: 4, face: "🙂", word: "Good"),
        Mood(value: 5, face: "😄", word: "Great"),
    ]

    static func face(_ mood: Int) -> String {
        moods.first { $0.value == min(max(mood, 1), 5) }?.face ?? "😐"
    }

    static func word(_ mood: Int) -> String {
        moods.first { $0.value == min(max(mood, 1), 5) }?.word ?? "Okay"
    }

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            ForEach(Self.moods, id: \.value) { mood in
                let selected = selection == mood.value
                Button {
                    onChange(selected ? nil : mood.value)
                } label: {
                    VStack(spacing: Theme.Space.xxs) {
                        Text(mood.face)
                            .font(.title2)
                            .grayscale(selection == nil || selected ? 0 : 0.9)
                            .opacity(selection == nil || selected ? 1 : 0.5)
                        Text(mood.word)
                            .font(Theme.Typo.caption.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Theme.ink : Color.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(selected ? Theme.raised : Color.clear, in: RoundedRectangle(cornerRadius: Theme.Radius.m, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.m, style: .continuous).strokeBorder(selected ? Theme.ink.opacity(0.25) : Color.clear, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mood.word)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(Theme.animation, value: selection)
        .sensoryFeedback(.selection, trigger: selection)
    }
}
