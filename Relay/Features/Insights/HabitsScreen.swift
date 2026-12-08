import SwiftUI

/// Habits with today's check-in, streaks and the last 14 days (`GET /habits`).
struct HabitsScreen: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store

    @State private var habits: [HabitStatus] = []
    @State private var loaded = false
    @State private var busy: Set<String> = []
    @State private var error: String?
    @State private var showNew = false
    @State private var editing: HabitStatus?
    @State private var valueHabit: HabitStatus?
    @State private var showValue = false
    @State private var valueText = ""

    init() {}

    var body: some View {
        List {
            if loaded && habits.isEmpty {
                EmptyHint(title: "No habits yet", systemImage: "checkmark.circle", message: "Tap + to add a habit to track.")
            }
            ForEach(habits) { habit in
                InsightsHabitRow(habit: habit, busy: busy.contains(habit.id)) {
                    toggle(habit)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button {
                        archive(habit)
                    } label: {
                        Label("Archive", systemImage: "archivebox")
                    }
                    .tint(.orange)
                    Button {
                        editing = habit
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    .tint(.blue)
                }
                .contextMenu {
                    Button {
                        editing = habit
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    Button {
                        archive(habit)
                    } label: {
                        Label("Archive", systemImage: "archivebox")
                    }
                }
            }
        }
        .overlay {
            if !loaded && habits.isEmpty { ProgressView() }
        }
        .navigationTitle("Habits")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showNew = true
                } label: {
                    Label("New habit", systemImage: "plus")
                }
                .accessibilityLabel("New habit")
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showNew) {
            InsightsHabitEditor(original: nil) { await load() }
        }
        .sheet(item: $editing) { habit in
            InsightsHabitEditor(original: habit) { await load() }
        }
        .alert(valueHabit?.name ?? "Check in", isPresented: $showValue) {
            TextField(valueHabit?.unit ?? "Value", text: $valueText)
                .decimalKeyboard()
            Button("Save") { submitValue() }
            Button("Mark done") { markDoneWithoutValue() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(valuePromptMessage)
        }
        .errorAlert($error)
    }

    private var valuePromptMessage: String {
        guard let h = valueHabit, let target = h.targetValue else { return "How much today?" }
        let unit = h.unit ?? ""
        return "Target: \(Fmt.num(target))" + (unit.isEmpty ? "" : " \(unit)") + ". Reaching it counts as done."
    }

    // MARK: - Actions

    private func load() async {
        guard let api = session.api else { return }
        do {
            let list: HabitList = try await api.get("/habits")
            habits = list.habits
        } catch {
            if let message = InsightsErrors.message(error) { self.error = message }
        }
        loaded = true
    }

    private func toggle(_ habit: HabitStatus) {
        if !habit.today.done && habit.targetValue != nil {
            valueHabit = habit
            valueText = habit.today.value.map { InsightsNumber.plain($0) } ?? ""
            showValue = true
            return
        }
        check(habit, done: !habit.today.done, value: nil)
    }

    private func submitValue() {
        guard let habit = valueHabit else { return }
        guard let value = InsightsNumber.parse(valueText) else {
            error = "Enter a number for \(habit.name)."
            return
        }
        check(habit, done: nil, value: value)
    }

    private func markDoneWithoutValue() {
        guard let habit = valueHabit else { return }
        check(habit, done: true, value: nil)
    }

    /// `POST /habits/check`. With only a value, the server decides done (value ≥ target).
    private func check(_ habit: HabitStatus, done: Bool?, value: Double?) {
        guard let api = session.api else { return }
        var body: JSONBody = ["habit": .string(habit.id)]
        // Unticking removes the check-in (undo) rather than recording a skip.
        if let done { body[done ? "done" : "undo"] = JSONValue.bool(true) }
        if let value { body["value"] = JSONValue.number(value) }
        busy.insert(habit.id)
        Task {
            defer { busy.remove(habit.id) }
            do {
                let result: HabitCheck = try await api.send("POST", "/habits/check", body)
                replace(result.habit)
            } catch {
                if let message = InsightsErrors.message(error) { self.error = message }
            }
        }
    }

    private func archive(_ habit: HabitStatus) {
        guard let api = session.api else { return }
        busy.insert(habit.id)
        Task {
            defer { busy.remove(habit.id) }
            do {
                let updated: Habit = try await api.send("PATCH", "/habits/\(habit.id)", ["archived": true])
                store.upsert(updated)
                habits.removeAll { $0.id == habit.id }
            } catch {
                if let message = InsightsErrors.message(error) { self.error = message }
            }
        }
    }

    private func replace(_ status: HabitStatus) {
        if let i = habits.firstIndex(where: { $0.id == status.id }) {
            habits[i] = status
        } else {
            habits.append(status)
        }
    }
}

// MARK: - Row

struct InsightsHabitRow: View {
    let habit: HabitStatus
    let busy: Bool
    let onToggle: () -> Void

    init(habit: HabitStatus, busy: Bool, onToggle: @escaping () -> Void) {
        self.habit = habit
        self.busy = busy
        self.onToggle = onToggle
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(habit.name).font(.headline)
                Text(InsightsHabitText.describe(habit))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                stats
                InsightsHabitDots(days: habit.last14)
            }
            Spacer(minLength: 8)
            checkButton
        }
        .padding(.vertical, 4)
    }

    private var stats: some View {
        HStack(spacing: 12) {
            Label("\(habit.streak.current) \(streakUnit)", systemImage: "flame")
                .accessibilityLabel("Current streak \(habit.streak.current) \(streakUnit)")
            Label("Best \(habit.streak.best)", systemImage: "trophy")
                .accessibilityLabel("Best streak \(habit.streak.best) \(streakUnit)")
            if let target = habit.thisWeek.target {
                Text("\(habit.thisWeek.done)/\(target) this week")
            }
            if let todayValue = valueText {
                Text(todayValue)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .labelStyle(.titleAndIcon)
    }

    private var streakUnit: String {
        habit.streak.unit == "weeks" ? (habit.streak.current == 1 ? "week" : "weeks") : (habit.streak.current == 1 ? "day" : "days")
    }

    /// "5 / 8 glasses today" for habits with a target.
    private var valueText: String? {
        guard let target = habit.targetValue else { return nil }
        let unit = habit.unit ?? ""
        let current = habit.today.value ?? 0
        return "\(Fmt.num(current)) / \(Fmt.num(target))" + (unit.isEmpty ? "" : " \(unit)")
    }

    private var checkButton: some View {
        Button(action: onToggle) {
            if busy {
                ProgressView()
                    .frame(width: 32, height: 32)
            } else {
                Image(systemName: habit.today.done ? "checkmark.circle.fill" : "circle")
                    .font(.title)
                    .foregroundStyle(checkColor)
                    .frame(width: 32, height: 32)
            }
        }
        .buttonStyle(.borderless)
        .disabled(busy)
        .accessibilityLabel(habit.today.done ? "Undo check-in for \(habit.name)" : "Check in \(habit.name)")
    }

    private var checkColor: Color {
        if habit.today.done { return .green }
        if habit.today.due == true { return .accentColor }
        return .secondary
    }
}

/// Last 14 days: filled = done, outlined = scheduled but not done, faint = not scheduled.
struct InsightsHabitDots: View {
    let days: [HabitDay]

    init(days: [HabitDay]) {
        self.days = days
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(days, id: \.date) { day in
                InsightsHabitDot(day: day)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Done on \(days.filter { $0.done }.count) of the last \(days.count) days")
    }
}

private struct InsightsHabitDot: View {
    let day: HabitDay

    var body: some View {
        if day.done {
            Circle()
                .fill(Color.green)
                .frame(width: 10, height: 10)
        } else if day.scheduled {
            Circle()
                .strokeBorder(Color.secondary, lineWidth: 1.5)
                .frame(width: 10, height: 10)
        } else {
            Circle()
                .fill(Color.secondary.opacity(0.15))
                .frame(width: 10, height: 10)
        }
    }
}
