import SwiftUI

// The read-only parts of a day: targets, activity totals, the habit strip and the entries list.

/// Progress toward daily targets.
struct LogTargetsSection: View {
    let progress: [String: TargetProgress]

    static let preferredOrder = ["calories", "protein_g", "carbs_g", "fat_g", "fiber_g", "water_ml"]

    /// Preferred keys first, then the rest alphabetically. Weekly targets are left out: on a single
    /// day the server reports them as "this day × 7", which reads as noise here.
    static func orderedKeys(_ progress: [String: TargetProgress]) -> [String] {
        let keys = progress.keys.filter { !$0.hasSuffix("_per_week") }
        return keys.sorted { a, b in
            let ra = preferredOrder.firstIndex(of: a) ?? Int.max
            let rb = preferredOrder.firstIndex(of: b) ?? Int.max
            return ra != rb ? ra < rb : a < b
        }
    }

    var body: some View {
        let keys = Self.orderedKeys(progress)
        if !keys.isEmpty {
            Section("Targets") {
                ForEach(keys, id: \.self) { key in
                    if let p = progress[key] {
                        TargetBar(title: Fmt.nutrient(key), value: p.value ?? 0, target: p.target, unitKey: key)
                    }
                }
            }
        }
    }
}

/// Water, workouts and the day's latest metrics.
struct LogActivitySection: View {
    let totals: DayTotals

    private var workoutSummary: String {
        let w = totals.workouts
        guard w.count > 0 else { return "None" }
        var parts = ["\(w.count)"]
        if w.minutes > 0 { parts.append("\(Fmt.num(w.minutes)) min") }
        if w.volumeKg > 0 { parts.append("\(Fmt.num(w.volumeKg)) kg") }
        if w.caloriesBurned > 0 { parts.append("\(Fmt.num(w.caloriesBurned)) kcal") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Section("Activity") {
            LabeledContent("Water", value: "\(Fmt.num(totals.waterMl)) ml")
            LabeledContent("Workouts", value: workoutSummary)
            ForEach(totals.metrics, id: \.name) { metric in
                LabeledContent(Fmt.nutrient(metric.name), value: [Fmt.num(metric.value), metric.unit ?? ""].joined(separator: " ").logTrimmed)
            }
        }
    }
}

/// Tappable habit chips; tapping toggles today's check-in.
struct LogHabitStrip: View {
    let habits: [DayHabit]
    let busyId: String?
    let toggle: (DayHabit) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(habits) { habit in
                    Button { toggle(habit) } label: {
                        LogHabitChip(habit: habit, isBusy: busyId == habit.id)
                    }
                    .buttonStyle(.plain)
                    .disabled(busyId != nil)
                    .accessibilityLabel(habit.name)
                    .accessibilityValue(habit.done ? "Done" : "Not done")
                    .accessibilityHint(habit.done ? "Marks it not done" : "Marks it done")
                }
            }
            .padding(.vertical, 4)
        }
        .scrollIndicators(.hidden)
    }
}

struct LogHabitChip: View {
    let habit: DayHabit
    let isBusy: Bool

    var body: some View {
        HStack(spacing: 6) {
            if isBusy {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: habit.done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(habit.done ? Color.green : Color.secondary)
            }
            Text(habit.name).lineLimit(1)
            if habit.streak > 0 {
                Label("\(habit.streak)", systemImage: "flame.fill")
                    .labelStyle(.titleAndIcon)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .font(.subheadline)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(habit.done ? Color.green.opacity(0.18) : Color.secondary.opacity(0.12), in: Capsule())
        .opacity(habit.scheduled || habit.done ? 1 : 0.55)
        .contentShape(Capsule())
    }
}

/// The day's entries (journal excluded); tap to edit, swipe to delete.
struct LogEntriesSection: View {
    let entries: [LogEntry]
    let onEdit: (LogEntry) -> Void
    let onDelete: (LogEntry) -> Void

    var body: some View {
        Section("Entries") {
            if entries.isEmpty {
                Text("Nothing logged yet. Use + to add food, water, a workout or a metric.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(entries) { entry in
                Button { onEdit(entry) } label: {
                    LogEntryRow(entry: entry)
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { onDelete(entry) } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
                .contextMenu {
                    Button { onEdit(entry) } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    Button(role: .destructive) { onDelete(entry) } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
    }
}

struct LogEntryRow: View {
    let entry: LogEntry

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: entry.symbol)
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).lineLimit(2)
                let subtitle = entry.subtitle
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text(RelayDate.time(entry.occurredAt))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
