import Foundation
import SwiftUI

// The cards that make up the Today screen.

/// "MONDAY, 8 DECEMBER" and a one-line read of the day.
struct TodaySummaryLine: View {
    let today: Today
    let entries: Int
    let pending: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Eyebrow(text: dateText)
            Text(summary)
                .font(Theme.Typo.rowSubtitle)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, Theme.Space.xs)
        .accessibilityElement(children: .combine)
    }

    private var dateText: String {
        guard let d = RelayDate.date(fromDay: today.date) else { return today.date }
        return d.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    private var summary: String {
        var parts: [String] = []
        parts.append(entries == 0 ? "Nothing logged yet" : "\(entries) logged")
        let left = today.habits.due.filter { $0.due }.count
        if left > 0 { parts.append("\(left) habit\(left == 1 ? "" : "s") to go") }
        let due = today.tasks.overdue.count + today.tasks.dueToday.count
        if due > 0 { parts.append("\(due) task\(due == 1 ? "" : "s") due") }
        return parts.joined(separator: " · ")
    }
}

/// Agent changes waiting for sign-off.
struct TodayNeedsYouCard: View {
    let count: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            RowView(
                symbol: "sparkles",
                tint: Theme.agent,
                title: count == 1 ? "1 change to review" : "\(count) changes to review",
                subtitle: "Your agents made changes that need your OK."
            ) {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .surfaceCard()
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(Theme.agent)
                    .frame(width: 4)
                    .padding(.vertical, Theme.Space.m)
            }
        }
        .buttonStyle(.plain)
    }
}

/// Eat / drink / move rings, macros and one-tap water.
struct TodayRingsCard: View {
    let today: Today
    let targets: [String: Double]

    @Environment(LifeStore.self) private var life
    @Environment(AppRouter.self) private var router
    @State private var adding: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            HStack(alignment: .top, spacing: Theme.Space.s) {
                RingStat(title: "Calories", value: nutrient("calories"), target: targets["calories"], unit: "kcal", tint: LifeKind.food.tint)
                RingStat(title: "Water", value: today.waterMl, target: targets["water_ml"], unit: "ml", tint: LifeKind.water.tint)
                RingStat(title: "Move", value: today.workouts.minutes, target: dailyMinutesTarget, unit: "min", tint: LifeKind.workout.tint)
            }

            let macros = macroKeys
            if !macros.isEmpty {
                VStack(spacing: Theme.Space.m) {
                    ForEach(macros, id: \.self) { key in
                        TargetBar(title: Fmt.nutrient(key), value: nutrient(key), target: targets[key], unitKey: key, tint: LifeKind.food.tint)
                    }
                }
            }

            if !extraStats.isEmpty {
                HStack(spacing: Theme.Space.s) {
                    ForEach(extraStats, id: \.title) { stat in
                        StatTile(title: stat.title, value: stat.value, unit: stat.unit, caption: stat.caption, symbol: stat.symbol, tint: stat.tint)
                    }
                }
            }

            HStack(spacing: Theme.Space.s) {
                waterButton(250)
                waterButton(500)
                Spacer(minLength: 0)
                Button {
                    router.quickAdd()
                } label: {
                    Label("Log", systemImage: "plus")
                }
                .buttonStyle(.relaySecondary)
            }
        }
        .surfaceCard()
    }

    private func waterButton(_ ml: Double) -> some View {
        Button {
            adding = ml
            Task {
                await life.addWater(ml)
                adding = nil
            }
        } label: {
            HStack(spacing: Theme.Space.xs) {
                if adding == ml {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "drop.fill")
                }
                Text("\(Fmt.num(ml)) ml")
            }
        }
        .buttonStyle(.relaySecondary(LifeKind.water.tint))
        .disabled(adding != nil)
        .accessibilityLabel("Add \(Fmt.num(ml)) millilitres of water")
    }

    private func nutrient(_ key: String) -> Double { today.nutrition.soFar[key] ?? 0 }

    /// Weekly minutes target spread over seven days.
    private var dailyMinutesTarget: Double? {
        targets["workout_minutes_per_week"].map { ($0 / 7).rounded() }
    }

    /// Protein, carbs and fat when there's a target or something logged.
    private var macroKeys: [String] {
        ["protein_g", "carbs_g", "fat_g"].filter { targets[$0] != nil || nutrient($0) > 0 }
    }

    private struct Extra { var title: String; var value: String; var unit: String?; var caption: String?; var symbol: String; var tint: Color }

    private var extraStats: [Extra] {
        var out: [Extra] = []
        if today.workouts.count > 0 {
            out.append(Extra(
                title: today.workouts.count == 1 ? "Workout" : "Workouts",
                value: "\(today.workouts.count)",
                unit: nil,
                caption: today.workouts.titles.prefix(2).joined(separator: ", "),
                symbol: LifeKind.workout.symbol,
                tint: LifeKind.workout.tint
            ))
        }
        for m in today.metricsToday.prefix(2) {
            out.append(Extra(title: m.name, value: Fmt.num(m.value), unit: m.unit, caption: nil, symbol: LifeKind.metric.symbol, tint: LifeKind.metric.tint))
        }
        return Array(out.prefix(3))
    }
}

/// Tappable habit tiles: tap to tick off, tap again to undo.
struct TodayHabitGrid: View {
    let habits: [DayHabit]
    @Environment(LifeStore.self) private var life
    @State private var checked = 0

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
            ForEach(habits) { habit in
                Button {
                    if !habit.done { checked += 1 }
                    Task { await life.setHabit(habit, done: !habit.done) }
                } label: {
                    TodayHabitTile(habit: habit)
                }
                .buttonStyle(.plain)
            }
        }
        .sensoryFeedback(.success, trigger: checked)
    }
}

struct TodayHabitTile: View {
    let habit: DayHabit

    var body: some View {
        let tint = LifeKind.habit.tint
        HStack(spacing: Theme.Space.s) {
            Image(systemName: habit.done ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(habit.done ? tint : Color.secondary)
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(habit.name)
                    .font(Theme.Typo.rowSubtitle.weight(.medium))
                    .foregroundStyle(habit.done ? .secondary : .primary)
                    .strikethrough(habit.done, color: .secondary)
                    .lineLimit(1)
                if habit.streak > 0 {
                    HStack(spacing: Theme.Space.xxs) {
                        Image(systemName: "flame.fill").foregroundStyle(Theme.warning)
                        Text("\(habit.streak)")
                    }
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
                } else if !habit.due && !habit.done {
                    Text("Optional today")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Theme.Space.m)
        .background(habit.done ? tint.opacity(0.1) : Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.m, style: .continuous).strokeBorder(habit.done ? tint.opacity(0.3) : Theme.hairline, lineWidth: 0.5))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(habit.done ? "Done" : "Not done")
    }
}

/// Overdue, due today and in progress (up to five), with a done count.
struct TodayTasksSection: View {
    let tasks: Today.Tasks
    let openTasks: () -> Void

    var body: some View {
        let items = upNext
        if !items.isEmpty || !tasks.completedToday.isEmpty {
            ScreenSection(title: "Up next", detail: tasks.completedToday.isEmpty ? nil : "\(tasks.completedToday.count) done", actionTitle: "Tasks", action: openTasks) {
                VStack(spacing: 0) {
                    if items.isEmpty {
                        RowView(symbol: "checkmark.seal.fill", tint: Theme.positive, title: "Nothing due", subtitle: "You finished \(tasks.completedToday.count) today.")
                    }
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { RowDivider() }
                        TodayTaskRow(task: item.task, urgency: item.urgency)
                            .padding(.vertical, Theme.Space.s)
                    }
                }
                .surfaceCard(padding: Theme.Space.m)
            }
        }
    }

    private var upNext: [TodayUpNextItem] {
        var seen = Set<String>()
        var out: [TodayUpNextItem] = []
        for t in tasks.overdue where seen.insert(t.id).inserted { out.append(TodayUpNextItem(task: t, urgency: .overdue)) }
        for t in tasks.dueToday where seen.insert(t.id).inserted { out.append(TodayUpNextItem(task: t, urgency: .today)) }
        for t in tasks.inProgress where seen.insert(t.id).inserted { out.append(TodayUpNextItem(task: t, urgency: .doing)) }
        return Array(out.prefix(5))
    }
}

struct TodayUpNextItem: Identifiable {
    enum Urgency { case overdue, today, doing }
    var task: TaskRef
    var urgency: Urgency
    var id: String { task.id }
}

struct TodayTaskRow: View {
    let task: TaskRef
    let urgency: TodayUpNextItem.Urgency

    var body: some View {
        RowView(symbol: symbol, tint: tint, title: task.title, subtitle: subtitle) {
            if let p = task.priority, p == "high" || p == "urgent" {
                Circle().fill(priorityColor(p)).frame(width: 8, height: 8)
                    .accessibilityLabel("\(p) priority")
            }
        }
    }

    private var symbol: String {
        switch urgency {
        case .overdue: return "exclamationmark.circle.fill"
        case .today: return "calendar"
        case .doing: return "circle.lefthalf.filled"
        }
    }

    private var tint: Color {
        switch urgency {
        case .overdue: return Theme.danger
        case .today: return LifeKind.task.tint
        case .doing: return Theme.warning
        }
    }

    private var subtitle: String {
        var parts = [task.ref, task.board]
        switch urgency {
        case .overdue: if let due = task.dueOn { parts.append("due \(RelayDate.friendlyDay(due, today: RelayDate.day(Date())).lowercased())") }
        case .today: parts.append("due today")
        case .doing: if let s = task.status { parts.append(s) }
        }
        return parts.joined(separator: " · ")
    }
}

/// The latest entries, newest first, with who logged them.
struct TodayActivityCard: View {
    let entries: [LogEntry]
    let select: (LogEntry) -> Void

    var body: some View {
        if entries.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                HStack(spacing: Theme.Space.s) {
                    IconBadge("sparkles", tint: Theme.agent, size: .small)
                    Text("Nothing logged yet").font(Theme.Typo.rowTitle)
                }
                Text("Tell your agent what you ate or how your workout went and it shows up here. Or tap + to log it yourself.")
                    .font(Theme.Typo.rowSubtitle)
                    .foregroundStyle(.secondary)
            }
            .surfaceCard()
        } else {
            VStack(spacing: 0) {
                ForEach(Array(entries.prefix(6).enumerated()), id: \.element.id) { index, entry in
                    if index > 0 { RowDivider() }
                    Button { select(entry) } label: {
                        EntryRow(entry: entry).padding(.vertical, Theme.Space.s)
                    }
                    .buttonStyle(.plain)
                }
            }
            .surfaceCard(padding: Theme.Space.m)
        }
    }
}

/// Today's journal snippet, or a gentle prompt.
struct TodayJournalCard: View {
    let journal: Journal?
    let write: () -> Void

    var body: some View {
        Button(action: write) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                IconBadge(.journal)
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    if let journal, !journal.text.isEmpty {
                        Text(journal.text)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .lineLimit(4)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: Theme.Space.s) {
                            if let mood = journal.mood { Text(TodayJournalCard.moodFace(mood)) }
                            Text("Updated \(RelayDate.time(journal.updatedAt))")
                        }
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                    } else {
                        Text("How's today going?").font(Theme.Typo.rowTitle).foregroundStyle(.primary)
                        Text("A line or two is enough.").font(Theme.Typo.rowSubtitle).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .surfaceCard()
        }
        .buttonStyle(.plain)
    }

    static func moodFace(_ mood: Int) -> String {
        switch mood {
        case ...1: return "😞"
        case 2: return "😕"
        case 3: return "😐"
        case 4: return "🙂"
        default: return "😄"
        }
    }
}
