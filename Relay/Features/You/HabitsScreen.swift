import Foundation
import SwiftUI

/// Habits with today's check-in, streaks and the last 14 days (`GET /habits`).
struct HabitsScreen: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(LifeStore.self) private var life

    @State private var habits: [HabitStatus] = []
    @State private var today = ""
    @State private var loaded = false
    @State private var busy: Set<String> = []
    @State private var error: String?
    @State private var showNew = false
    @State private var editing: HabitStatus?
    @State private var valueHabit: HabitStatus?
    @State private var showValue = false
    @State private var valueText = ""
    @State private var checkedCount = 0

    init() {}

    var body: some View {
        List {
            if loaded && habits.isEmpty {
                EmptyState(
                    symbol: LifeKind.habit.symbol,
                    title: "No habits yet",
                    message: "Add a habit to track, or ask an agent to set one up for you.",
                    tint: LifeKind.habit.tint,
                    actionTitle: "New habit"
                ) {
                    showNew = true
                }
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(habits) { habit in
                    HabitListRow(habit: habit, today: today, busy: busy.contains(habit.id)) {
                        toggle(habit)
                    }
                    .listRowBackground(Theme.surface)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button {
                            archive(habit)
                        } label: {
                            Label("Archive", systemImage: "archivebox")
                        }
                        .tint(Theme.slate)
                        Button {
                            editing = habit
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        .tint(Theme.accent)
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
            } footer: {
                if !habits.isEmpty {
                    Text("Tap the circle to check in today; tap again to undo. Swipe a habit to edit or archive it.")
                }
            }
        }
        .groupedList()
        .canvasList()
        .overlay {
            if !loaded && habits.isEmpty { ProgressView() }
        }
        .navigationTitle("Habits")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showNew = true
                } label: {
                    Label("New habit", systemImage: "plus")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showNew) {
            HabitEditorSheet(original: nil) { await load() }
        }
        .sheet(item: $editing) { habit in
            HabitEditorSheet(original: habit) { await load() }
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
        .sensoryFeedback(.success, trigger: checkedCount)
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
            withAnimation(Theme.animation) {
                habits = list.habits
                today = list.date
            }
        } catch {
            if let message = YouErrors.message(error) { self.error = message }
        }
        loaded = true
    }

    private func toggle(_ habit: HabitStatus) {
        if !habit.today.done && habit.targetValue != nil {
            valueHabit = habit
            valueText = habit.today.value.map { YouNumber.plain($0) } ?? ""
            showValue = true
            return
        }
        check(habit, done: !habit.today.done, value: nil)
    }

    private func submitValue() {
        guard let habit = valueHabit else { return }
        guard let value = YouNumber.parse(valueText) else {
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
                withAnimation(Theme.animation) { replace(result.habit) }
                if result.habit.today.done && !habit.today.done { checkedCount += 1 }
                await life.didChange()
            } catch {
                if let message = YouErrors.message(error) { self.error = message }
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
                withAnimation(Theme.animation) { habits.removeAll { $0.id == habit.id } }
                await life.didChange()
            } catch {
                if let message = YouErrors.message(error) { self.error = message }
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

/// A habit: name, schedule, streak, the last 14 days and a round check button for today.
struct HabitListRow: View {
    let habit: HabitStatus
    /// Today ("YYYY-MM-DD") per the server, to mark today in the strip.
    let today: String
    let busy: Bool
    let onToggle: () -> Void

    init(habit: HabitStatus, today: String, busy: Bool, onToggle: @escaping () -> Void) {
        self.habit = habit
        self.today = today
        self.busy = busy
        self.onToggle = onToggle
    }

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(habit.name)
                        .font(Theme.Typo.rowTitle)
                        .lineLimit(2)
                    Text(HabitScheduleText.describe(habit))
                        .font(Theme.Typo.rowSubtitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                stats
                HabitDayStrip(days: habit.last14, today: today.isEmpty ? habit.today.date : today)
            }
            Spacer(minLength: Theme.Space.s)
            checkButton
        }
        .padding(.vertical, Theme.Space.xs)
    }

    private var stats: some View {
        HStack(spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.xs) {
                Image(systemName: "flame.fill")
                    .foregroundStyle(habit.streak.current > 0 ? Theme.warning : Color.secondary)
                Text("\(habit.streak.current) \(streakUnit(habit.streak.current))")
                    .foregroundStyle(.primary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Current streak \(habit.streak.current) \(streakUnit(habit.streak.current))")
            Text("Best \(habit.streak.best)")
                .accessibilityLabel("Best streak \(habit.streak.best) \(streakUnit(habit.streak.best))")
            if let target = habit.thisWeek.target {
                Text("\(habit.thisWeek.done)/\(target) this week")
            }
            if let todayValue = valueText {
                Text(todayValue)
            }
        }
        .font(Theme.Typo.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    private func streakUnit(_ n: Int) -> String {
        habit.streak.unit == "weeks" ? (n == 1 ? "week" : "weeks") : (n == 1 ? "day" : "days")
    }

    /// "5 / 8 glasses today" for habits with a target.
    private var valueText: String? {
        guard let target = habit.targetValue else { return nil }
        let unit = habit.unit ?? ""
        let current = habit.today.value ?? 0
        return "\(Fmt.num(current))/\(Fmt.num(target))" + (unit.isEmpty ? "" : " \(unit)") + " today"
    }

    private var checkButton: some View {
        let tint = LifeKind.habit.tint
        let done = habit.today.done
        return Button(action: onToggle) {
            ZStack {
                if done {
                    Circle().fill(tint)
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.canvas)
                } else {
                    Circle().fill(habit.today.due == true ? tint.opacity(0.12) : Color.clear)
                    Circle().strokeBorder(habit.today.due == true ? tint : Theme.hairline, lineWidth: 2)
                }
                if busy {
                    ProgressView()
                }
            }
            .frame(width: 40, height: 40)
            .contentShape(Circle())
            .animation(Theme.animation, value: done)
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityLabel(done ? "Undo check-in for \(habit.name)" : "Check in \(habit.name)")
        .accessibilityAddTraits(done ? .isSelected : [])
    }
}

/// The last 14 days: done = habit tint, missed (scheduled, not done) = raised, unscheduled = hairline ring.
struct HabitDayStrip: View {
    let days: [HabitDay]
    let today: String

    init(days: [HabitDay], today: String) {
        self.days = days
        self.today = today
    }

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            ForEach(days, id: \.date) { day in
                dot(day)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Done on \(days.filter { $0.done }.count) of the last \(days.count) days")
    }

    @ViewBuilder private func dot(_ day: HabitDay) -> some View {
        let isToday = day.date == today
        Group {
            if day.done {
                Circle().fill(LifeKind.habit.tint)
            } else if day.scheduled {
                Circle().fill(Theme.raised)
            } else {
                Circle().strokeBorder(Theme.hairline, lineWidth: 1)
            }
        }
        .frame(width: 11, height: 11)
        .overlay {
            if isToday && !day.done {
                Circle().strokeBorder(LifeKind.habit.tint, lineWidth: 1.5)
            }
        }
    }
}
