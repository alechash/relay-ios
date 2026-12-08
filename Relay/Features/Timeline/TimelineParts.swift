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
        .animation(Theme.spring, value: selected)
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
                    .foregroundStyle(isSelected ? Color.white : (isToday ? Theme.accent : (isFuture ? Color.secondary : Color.primary)))
                    .background(isSelected ? Theme.accent : Color.clear, in: Circle())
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

/// The day's totals against targets: eat, protein, drink, move.
struct TimelineDaySummary: View {
    let day: Day

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            stat("Calories", value: day.totals.nutrients["calories"] ?? 0, target: day.progress["calories"]?.target, unit: "kcal", kind: .food)
            stat("Protein", value: day.totals.nutrients["protein_g"] ?? 0, target: day.progress["protein_g"]?.target, unit: "g", kind: .food)
            stat("Water", value: day.totals.waterMl, target: day.progress["water_ml"]?.target, unit: "ml", kind: .water)
            stat("Move", value: day.totals.workouts.minutes, target: day.progress["workout_minutes_per_week"].map { $0.target / 7 }, unit: "min", kind: .workout)
        }
        .padding(Theme.Space.m)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
    }

    private func stat(_ title: String, value: Double, target: Double?, unit: String, kind: LifeKind) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Eyebrow(text: title)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xxs) {
                Text(Fmt.num(value.rounded()))
                    .font(Theme.Typo.metric)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(unit).font(.caption2).foregroundStyle(.secondary)
            }
            ProgressCapsule(progress: target.map { $0 > 0 ? value / $0 : 0 } ?? (value > 0 ? 1 : 0), tint: kind.tint, height: 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(target.map { "\(Fmt.num(value)) of \(Fmt.num($0)) \(unit)" } ?? "\(Fmt.num(value)) \(unit)")
    }
}

struct TimelineJournalRow: View {
    let journal: Journal

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            IconBadge(.journal)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(journal.text)
                    .font(.body)
                    .lineLimit(8)
                HStack(spacing: Theme.Space.s) {
                    if let mood = journal.mood { Text(TodayJournalCard.moodFace(mood)) }
                    Text("Journal · \(RelayDate.time(journal.updatedAt))")
                }
                .font(Theme.Typo.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, Theme.Space.xs)
    }
}
