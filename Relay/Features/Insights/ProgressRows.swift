import SwiftUI

/// "This week": the server's highlights, then this week vs the week before.
struct InsightsThisWeekSection: View {
    let report: WeeklyReport

    init(report: WeeklyReport) {
        self.report = report
    }

    var body: some View {
        Section {
            ForEach(report.highlights.indices, id: \.self) { i in
                Label(report.highlights[i], systemImage: "sparkles")
                    .font(.subheadline)
            }
            InsightsCompareRow(
                title: "Avg calories",
                current: report.thisWeek.avgCalories,
                previous: report.previousWeek.avgCalories,
                unit: "kcal"
            )
            InsightsCompareRow(
                title: "Avg protein",
                current: report.thisWeek.avgProteinG,
                previous: report.previousWeek.avgProteinG,
                unit: "g"
            )
            InsightsCompareRow(
                title: "Workouts",
                current: report.thisWeek.workouts.map { Double($0) },
                previous: report.previousWeek.workouts.map { Double($0) },
                unit: ""
            )
            InsightsCompareRow(
                title: "Workout minutes",
                current: report.thisWeek.workoutMinutes,
                previous: report.previousWeek.workoutMinutes,
                unit: "min"
            )
            if report.thisWeek.weight != nil || report.previousWeek.weight != nil {
                InsightsCompareRow(
                    title: "Weight (7-day avg)",
                    current: report.thisWeek.weight?.avg7d,
                    previous: report.previousWeek.weight?.avg7d,
                    unit: ""
                )
            }
            InsightsCompareRow(
                title: "Tasks completed",
                current: Double(report.thisWeek.tasksCompleted),
                previous: Double(report.previousWeek.tasksCompleted),
                unit: ""
            )
            InsightsCompareRow(
                title: "Days with food logged",
                current: report.thisWeek.daysLogged.map { Double($0) },
                previous: report.previousWeek.daysLogged.map { Double($0) },
                unit: ""
            )
        } header: {
            Text("This week")
        } footer: {
            Text(spanText)
        }
    }

    private var spanText: String {
        let start = RelayDate.date(fromDay: report.week.start)
        let end = RelayDate.date(fromDay: report.week.end)
        guard let start, let end else { return "\(report.week.start) – \(report.week.end)" }
        let a = start.formatted(.dateTime.day().month(.abbreviated))
        let b = end.formatted(.dateTime.day().month(.abbreviated))
        return a + " – " + b + ", compared with the week before."
    }
}

struct InsightsCompareRow: View {
    let title: String
    let current: Double?
    let previous: Double?
    let unit: String

    init(title: String, current: Double?, previous: Double?, unit: String) {
        self.title = title
        self.current = current
        self.previous = previous
        self.unit = unit
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                Text(format(current))
                    .font(.body.monospacedDigit())
                Text("last week " + format(previous))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func format(_ v: Double?) -> String {
        guard let v else { return "–" }
        return unit.isEmpty ? Fmt.num(v) : "\(Fmt.num(v)) \(unit)"
    }
}

struct InsightsHabitRateRow: View {
    let rate: HabitRate

    init(rate: HabitRate) {
        self.rate = rate
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(rate.name)
                Spacer()
                Text(percentText)
                    .font(.body.monospacedDigit())
                    .foregroundStyle(rateColor)
            }
            if let r = rate.rate {
                ProgressView(value: Double(min(max(r, 0), 100)), total: 100)
                    .tint(rateColor)
            }
            Text("\(rate.completed) of \(rate.scheduled) \(rate.unit)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var percentText: String {
        guard let r = rate.rate else { return "–" }
        return "\(r)%"
    }

    private var rateColor: Color {
        guard let r = rate.rate else { return .secondary }
        if r >= 80 { return .green }
        if r >= 50 { return .orange }
        return .red
    }
}

struct InsightsRecordRow: View {
    let record: PersonalRecord

    init(record: PersonalRecord) {
        self.record = record
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(record.exercise).font(.body.weight(.medium))
                    if record.newInRange {
                        Text("New")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.green.opacity(0.2), in: Capsule())
                            .foregroundStyle(Color.green)
                    }
                }
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if let e = record.bestE1rm {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(Fmt.num(e.value)) kg")
                        .font(.body.monospacedDigit())
                    Text("e1RM")
                        .font(.caption2)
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
        parts.append("last \(RelayDate.friendlyDay(record.lastDone, today: RelayDate.day(Date())))")
        return parts.joined(separator: " · ")
    }
}
