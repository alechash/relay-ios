import Foundation
import SwiftUI

/// Seven days around the selected one; tap a day, or use the chevrons / swipe to change week.
struct TimelineWeekStrip: View {
    let selected: String
    let today: String
    let select: (String) -> Void

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            chevron("chevron.left", label: "Previous week") { select(RelayDate.addDays(selected, -7)) }
            ForEach(days, id: \.self) { d in
                cell(d)
            }
            chevron("chevron.right", label: "Next week") {
                let next = RelayDate.addDays(selected, 7)
                select(next > today ? today : next)
            }
            .disabled(days.contains(today) || (days.last ?? today) > today)
        }
        .padding(.horizontal, Theme.Space.s)
        .gesture(
            DragGesture(minimumDistance: 24).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                if value.translation.width > 0 {
                    select(RelayDate.addDays(selected, -7))
                } else if !days.contains(today) {
                    let next = RelayDate.addDays(selected, 7)
                    select(next > today ? today : next)
                }
            }
        )
        .animation(Theme.animation, value: selected)
    }

    /// The week (locale's first weekday) containing `selected`.
    private var days: [String] {
        guard let date = RelayDate.date(fromDay: selected) else { return [selected] }
        let cal = Calendar.current
        let offset = (cal.component(.weekday, from: date) - cal.firstWeekday + 7) % 7
        let start = RelayDate.addDays(selected, -offset)
        return (0..<7).map { RelayDate.addDays(start, $0) }
    }

    private func cell(_ day: String) -> some View {
        let date = RelayDate.date(fromDay: day)
        let isSelected = day == selected
        let isToday = day == today
        let isFuture = day > today
        return Button { select(day) } label: {
            VStack(spacing: Theme.Space.xs) {
                Text(date.map { $0.formatted(.dateTime.weekday(.narrow)) } ?? "")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
                Text(date.map { $0.formatted(.dateTime.day()) } ?? "")
                    .font(Theme.Typo.metricSmall)
                    .monospacedDigit()
                    .frame(width: 36, height: 36)
                    .foregroundStyle(isSelected ? Theme.canvas : (isToday ? Theme.accent : (isFuture ? Color.secondary : Theme.ink)))
                    .background(isSelected ? Theme.ink : Color.clear, in: Circle())
                    .overlay(Circle().strokeBorder(isToday && !isSelected ? Theme.accent : Color.clear, lineWidth: 1.5))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isFuture)
        .accessibilityLabel(date?.formatted(date: .complete, time: .omitted) ?? day)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func chevron(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .frame(width: 28, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel(label)
    }
}

/// The day's header: its date, its name ("Yesterday") and one sentence of what it held.
struct TimelineDaySummary: View {
    let day: Day
    let today: String

    var body: some View {
        DayHeader(eyebrow: eyebrow, title: RelayDate.friendlyDay(day.date, today: today), sentence: TimelineDaySentence.text(day))
    }

    private var eyebrow: String {
        guard let d = RelayDate.date(fromDay: day.date) else { return day.date }
        return d.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
    }
}

/// "1,840 kcal, 2,100 ml of water and 45 min of movement. 3 rhythms kept, 2 tasks finished."
enum TimelineDaySentence {
    static func text(_ day: Day) -> String {
        var body: [String] = []
        let kcal = day.totals.nutrients["calories"] ?? 0
        if kcal > 0 { body.append("\(Fmt.num(kcal.rounded())) kcal") }
        if day.totals.waterMl > 0 { body.append("\(Fmt.num(day.totals.waterMl)) ml of water") }
        if day.totals.workouts.minutes > 0 { body.append("\(Fmt.num(day.totals.workouts.minutes.rounded())) min of movement") }

        var rest: [String] = []
        let kept = day.habits.filter { $0.done }.count
        if kept > 0 { rest.append("\(kept) \(kept == 1 ? "rhythm" : "rhythms") kept") }
        let finished = day.tasks.completed.count
        if finished > 0 { rest.append("\(finished) \(finished == 1 ? "task" : "tasks") finished") }

        var sentences: [String] = []
        if let first = sentence(body) { sentences.append(first) }
        if let second = sentence(rest) { sentences.append(second) }
        return sentences.isEmpty ? "Nothing logged for this day." : sentences.joined(separator: " ")
    }

    private static func sentence(_ parts: [String]) -> String? {
        guard let last = parts.last else { return nil }
        let joined = parts.count == 1 ? last : parts.dropLast().joined(separator: ", ") + " and " + last
        return joined.prefix(1).uppercased() + joined.dropFirst() + "."
    }
}

/// The day's story: its intention, then the journal in the reading voice, then the mood.
struct TimelineJournalRow: View {
    let journal: Journal

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if let intention = journal.intention, !intention.isEmpty {
                HStack(alignment: .top, spacing: Theme.Space.m) {
                    Capsule().fill(Theme.accent).frame(width: 3)
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        Eyebrow(text: "Intention", tint: Theme.accent)
                        Text(intention)
                            .font(Theme.Typo.statement)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if !journal.text.isEmpty {
                Text(journal.text)
                    .font(Theme.Typo.reading)
                    .lineSpacing(3)
                    .lineLimit(12)
            }
            HStack(spacing: Theme.Space.s) {
                if let mood = journal.mood {
                    Text(MoodPicker.face(mood))
                    Text(MoodPicker.word(mood))
                    Text("·")
                }
                Text("Journal · \(RelayDate.time(journal.updatedAt))")
            }
            .font(Theme.Typo.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, Theme.Space.s)
        .accessibilityElement(children: .combine)
    }

    /// Whether there's anything worth showing.
    static func hasContent(_ journal: Journal) -> Bool {
        !journal.text.isEmpty || !(journal.intention ?? "").isEmpty || journal.mood != nil
    }
}
