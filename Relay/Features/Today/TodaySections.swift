import Foundation
import SwiftUI

// MARK: - Nutrition

struct TodayNutritionSection: View {
    let today: Today

    private static let preferredOrder = ["calories", "protein_g", "carbs_g", "fat_g", "fiber_g", "water_ml"]

    /// Daily target keys in a stable order: the common ones first, then the rest alphabetically.
    /// Weekly targets (workouts_per_week…) aren't per-day, so they're left out here.
    private var keys: [String] {
        let targetKeys = Set(today.nutrition.targets.keys.filter { !$0.hasSuffix("_per_week") })
        if targetKeys.isEmpty { return ["calories", "water_ml"] }
        let preferred = Self.preferredOrder.filter { targetKeys.contains($0) }
        let others = targetKeys.subtracting(Self.preferredOrder).sorted()
        return preferred + others
    }

    private func value(_ key: String) -> Double {
        key == "water_ml" ? today.waterMl : (today.nutrition.soFar[key] ?? 0)
    }

    var body: some View {
        Section {
            ForEach(keys, id: \.self) { key in
                TargetBar(title: Fmt.nutrient(key), value: value(key), target: today.nutrition.targets[key], unitKey: key)
            }
        } header: {
            Text("Nutrition")
        } footer: {
            Text(footerText)
        }
    }

    private var footerText: String {
        let n = today.nutrition.foodEntries
        let entries = n == 0 ? "No food logged yet" : "\(n) food entr\(n == 1 ? "y" : "ies")"
        return today.nutrition.targets.isEmpty ? entries + " · set targets in Settings" : entries
    }
}

// MARK: - Habits

struct TodayHabitsSection: View {
    let habits: [DayHabit]
    let busy: Set<String>
    let onToggle: (DayHabit) -> Void

    var body: some View {
        if !habits.isEmpty {
            Section("Habits") {
                ForEach(habits) { habit in
                    Button {
                        onToggle(habit)
                    } label: {
                        TodayHabitRow(habit: habit, busy: busy.contains(habit.id))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy.contains(habit.id))
                    .accessibilityValue(habit.done ? "Done" : "Not done")
                    .accessibilityHint(habit.done ? "Marks it as not done" : "Marks it as done")
                }
            }
        }
    }
}

struct TodayHabitRow: View {
    let habit: DayHabit
    let busy: Bool

    var body: some View {
        HStack(spacing: 12) {
            if busy {
                ProgressView()
                    .frame(width: 24)
            } else {
                Image(systemName: habit.done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(habit.done ? Color.green : Color.secondary)
                    .frame(width: 24)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(habit.name)
                    .strikethrough(habit.done)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if habit.streak > 0 {
                Label("\(habit.streak)", systemImage: "flame")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.orange)
                    .accessibilityLabel("Streak \(habit.streak)")
            }
        }
        .contentShape(Rectangle())
    }

    private var detail: String? {
        guard habit.value != nil || habit.target != nil else { return nil }
        let unit = habit.unit.map { " \($0)" } ?? ""
        let value = Fmt.num(habit.value ?? 0)
        if let target = habit.target { return "\(value) / \(Fmt.num(target))\(unit)" }
        return "\(value)\(unit)"
    }
}

// MARK: - Workouts and metrics

struct TodayWorkoutsSection: View {
    let workouts: WorkoutTotals
    let metrics: [MetricReading]

    var body: some View {
        Section("Workouts") {
            if workouts.count == 0 {
                Text("No workouts logged yet.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Label(summary, systemImage: LogKind.symbol("workout"))
                    if !workouts.titles.isEmpty {
                        Text(workouts.titles.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            ForEach(Array(metrics.enumerated()), id: \.offset) { pair in
                LabeledContent(pair.element.name, value: metricValue(pair.element))
            }
        }
    }

    private var summary: String {
        var parts = ["\(workouts.count) workout\(workouts.count == 1 ? "" : "s")"]
        if workouts.minutes > 0 { parts.append("\(Fmt.num(workouts.minutes)) min") }
        if workouts.volumeKg > 0 { parts.append("\(Fmt.num(workouts.volumeKg)) kg") }
        if workouts.caloriesBurned > 0 { parts.append("\(Fmt.num(workouts.caloriesBurned)) kcal") }
        return parts.joined(separator: " · ")
    }

    private func metricValue(_ m: MetricReading) -> String {
        if let unit = m.unit, !unit.isEmpty { return "\(Fmt.num(m.value)) \(unit)" }
        return Fmt.num(m.value)
    }
}

// MARK: - Tasks

struct TodayTasksSection: View {
    let tasks: Today.Tasks
    let today: String

    private var isEmpty: Bool {
        tasks.overdue.isEmpty && tasks.dueToday.isEmpty && tasks.dueTomorrow.isEmpty
            && tasks.inProgress.isEmpty && tasks.completedToday.isEmpty
    }

    var body: some View {
        if isEmpty {
            Section("Tasks") {
                Text("Nothing due, nothing in progress.")
                    .foregroundStyle(.secondary)
            }
        } else {
            group("Overdue", tasks.overdue, tint: .red)
            group("Due today", tasks.dueToday, tint: nil)
            group("Due tomorrow", tasks.dueTomorrow, tint: nil)
            group("In progress", tasks.inProgress, tint: nil)
            group("Completed today", tasks.completedToday, tint: .green)
        }
    }

    @ViewBuilder private func group(_ title: String, _ items: [TaskRef], tint: Color?) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items) { task in
                    TodayTaskRow(task: task, today: today, tint: tint)
                }
            } header: {
                Text(title)
                    .foregroundStyle(tint ?? Color.secondary)
            }
        }
    }
}

/// Read-only task row: ref, title, board, status (and due day when it's not today).
struct TodayTaskRow: View {
    let task: TaskRef
    let today: String
    var tint: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(task.ref)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(tint ?? Color.secondary)
                Text(task.title)
                    .foregroundStyle(tint == Color.red ? Color.red : Color.primary)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if let p = task.priority, p != "none" {
                    Circle()
                        .fill(priorityColor(p))
                        .frame(width: 8, height: 8)
                        .accessibilityLabel("\(p) priority")
                }
            }
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        var parts: [String] = [task.board]
        if let status = task.status, !status.isEmpty { parts.append(status) }
        if let due = task.dueOn, due != today {
            let friendly = RelayDate.friendlyDay(due, today: today)
            let isWord = ["Yesterday", "Tomorrow", "Today"].contains(friendly)
            parts.append("Due " + (isWord ? friendly.lowercased() : friendly))
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Journal and recent entries

struct TodayJournalSection: View {
    let journal: Journal?

    var body: some View {
        if let journal, !journal.text.isEmpty {
            Section("Journal") {
                VStack(alignment: .leading, spacing: 4) {
                    Text(journal.text)
                        .lineLimit(4)
                    HStack {
                        if let mood = journal.mood {
                            Text("Mood \(mood)")
                        }
                        Spacer()
                        Text("Updated \(RelayDate.time(journal.updatedAt))")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct TodayRecentSection: View {
    let entries: [Today.Recent]

    var body: some View {
        if !entries.isEmpty {
            Section("Recent entries") {
                ForEach(entries) { entry in
                    HStack(spacing: 12) {
                        Image(systemName: LogKind.symbol(entry.kind))
                            .foregroundStyle(.tint)
                            .frame(width: 24)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.title)
                                .lineLimit(1)
                            Text("\(RelayDate.time(entry.at)) · \(entry.by)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
