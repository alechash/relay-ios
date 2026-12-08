import Foundation
import SwiftUI

// Cards and rows for Trends: this week vs last, habit completion, personal records.

/// One "this week vs last" measure.
struct TrendsCompareStat: Identifiable {
    var title: String
    var current: Double?
    var previous: Double?
    var unit: String
    var symbol: String
    var tint: Color
    /// Whether going up is good; nil = neutral (calories, weight depend on your goal).
    var upIsGood: Bool?
    var id: String { title }
}

/// "This week vs last": the server's highlights, then a grid of stat tiles with deltas.
struct TrendsWeekCard: View {
    let report: WeeklyReport

    init(report: WeeklyReport) {
        self.report = report
    }

    private let columns = [
        GridItem(.flexible(), spacing: Theme.Space.s),
        GridItem(.flexible(), spacing: Theme.Space.s),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if !report.highlights.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    ForEach(report.highlights.indices, id: \.self) { i in
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                            Image(systemName: "sparkles")
                                .imageScale(.small)
                                .foregroundStyle(Theme.accent)
                                .accessibilityHidden(true)
                            Text(report.highlights[i])
                                .font(Theme.Typo.rowSubtitle)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            LazyVGrid(columns: columns, spacing: Theme.Space.s) {
                ForEach(stats) { stat in
                    tile(stat)
                }
            }
            Text(spanText)
                .font(Theme.Typo.caption)
                .foregroundStyle(.secondary)
        }
        .surfaceCard()
    }

    private func tile(_ stat: TrendsCompareStat) -> some View {
        StatTile(
            title: stat.title,
            value: stat.current.map(Fmt.num) ?? "–",
            unit: stat.unit.isEmpty ? nil : stat.unit,
            caption: "Last week " + (stat.previous.map(Fmt.num) ?? "–"),
            symbol: stat.symbol,
            tint: stat.tint
        )
        .overlay(alignment: .bottomTrailing) {
            if let current = stat.current, let previous = stat.previous {
                DeltaLabel(delta: current - previous, upIsGood: stat.upIsGood)
                    .padding(Theme.Space.m)
            }
        }
    }

    private var stats: [TrendsCompareStat] {
        let this = report.thisWeek
        let last = report.previousWeek
        var out: [TrendsCompareStat] = [
            TrendsCompareStat(title: "Calories / day", current: this.avgCalories, previous: last.avgCalories, unit: "kcal",
                              symbol: "flame.fill", tint: LifeKind.food.tint, upIsGood: nil),
            TrendsCompareStat(title: "Protein / day", current: this.avgProteinG, previous: last.avgProteinG, unit: "g",
                              symbol: "bolt.fill", tint: LifeKind.food.tint, upIsGood: true),
            TrendsCompareStat(title: "Workouts", current: this.workouts.map { Double($0) }, previous: last.workouts.map { Double($0) }, unit: "",
                              symbol: LifeKind.workout.symbol, tint: LifeKind.workout.tint, upIsGood: true),
            TrendsCompareStat(title: "Training", current: this.workoutMinutes, previous: last.workoutMinutes, unit: "min",
                              symbol: "timer", tint: LifeKind.workout.tint, upIsGood: true),
        ]
        if this.weight != nil || last.weight != nil {
            out.append(TrendsCompareStat(title: "Weight · 7d avg", current: this.weight?.avg7d, previous: last.weight?.avg7d, unit: "",
                                         symbol: LifeKind.metric.symbol, tint: LifeKind.metric.tint, upIsGood: nil))
        }
        out.append(TrendsCompareStat(title: "Tasks done", current: Double(this.tasksCompleted), previous: Double(last.tasksCompleted), unit: "",
                                     symbol: "checkmark.square.fill", tint: LifeKind.task.tint, upIsGood: true))
        out.append(TrendsCompareStat(title: "Days logged", current: this.daysLogged.map { Double($0) }, previous: last.daysLogged.map { Double($0) }, unit: "",
                                     symbol: "calendar", tint: LifeKind.food.tint, upIsGood: true))
        return out
    }

    private var spanText: String {
        let a = YouDay.short(report.week.start)
        let b = YouDay.short(report.week.end)
        return "\(a) – \(b), compared with the week before. Days logged counts days with food logged."
    }
}

// MARK: - Habit completion

struct TrendsHabitRateRow: View {
    let rate: HabitRate

    init(rate: HabitRate) {
        self.rate = rate
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text(rate.name)
                    .font(Theme.Typo.rowTitle)
                    .lineLimit(1)
                Spacer(minLength: Theme.Space.s)
                Text(rate.rate.map { "\($0)%" } ?? "–")
                    .font(Theme.Typo.metricSmall)
                    .monospacedDigit()
                    .foregroundStyle(rate.rate == nil ? Color.secondary : Color.primary)
            }
            ProgressCapsule(progress: Double(min(max(rate.rate ?? 0, 0), 100)) / 100, tint: LifeKind.habit.tint)
            Text("\(rate.completed) of \(rate.scheduled) \(rate.unit)")
                .font(Theme.Typo.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Personal records

struct TrendsRecordRow: View {
    let record: PersonalRecord
    /// Today ("YYYY-MM-DD"), for "last Yesterday" style dates.
    let today: String

    init(record: PersonalRecord, today: String) {
        self.record = record
        self.today = today
    }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            IconBadge(.workout)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                HStack(spacing: Theme.Space.s) {
                    Text(record.exercise)
                        .font(Theme.Typo.rowTitle)
                        .lineLimit(1)
                    if record.newInRange {
                        Pill(text: "New", tint: Theme.positive, symbol: "star.fill")
                    }
                }
                Text(subtitle)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: Theme.Space.s)
            if let e = record.bestE1rm {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(Fmt.num(e.value)) kg")
                        .font(Theme.Typo.metric)
                        .monospacedDigit()
                    Text("e1RM")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let h = record.heaviest {
            var top = "Heaviest \(Fmt.num(h.weightKg)) kg"
            if let reps = h.reps, reps > 0 { top += " × \(Fmt.num(reps))" }
            parts.append(top)
        }
        parts.append("\(record.sessions) session\(record.sessions == 1 ? "" : "s")")
        parts.append("last \(RelayDate.friendlyDay(record.lastDone, today: today))")
        return parts.joined(separator: " · ")
    }
}
