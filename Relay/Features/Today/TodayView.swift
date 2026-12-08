import Foundation
import SwiftUI

/// The day at a glance: nutrition vs targets, quick actions, habits, workouts, tasks, journal and
/// recent entries, all from `GET /today` (computed server-side, so always fetched live).
struct TodayView: View {
    @Environment(Session.self) private var session
    @Environment(\.scenePhase) private var scenePhase

    @State private var today: Today?
    @State private var loadError: String?
    @State private var error: String?
    @State private var busy: Set<String> = []

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Today")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            Task { await load() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .accessibilityLabel("Refresh")
                    }
                }
        }
        .task { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
        .errorAlert($error)
    }

    @ViewBuilder private var content: some View {
        if let today {
            List {
                TodayHeaderSection(today: today, name: session.me?.actor.name)
                TodayQuickActionsSection(
                    dueHabits: today.habits.due.filter { !$0.done },
                    busy: busy,
                    onWater: { logWater() },
                    onCheck: { habit in check(habit, done: true) }
                )
                TodayNutritionSection(today: today)
                TodayHabitsSection(habits: allHabits(today), busy: busy, onToggle: { habit in check(habit, done: !habit.done) })
                TodayWorkoutsSection(workouts: today.workouts, metrics: today.metricsToday)
                TodayTasksSection(tasks: today.tasks, today: today.date)
                TodayJournalSection(journal: today.journal)
                TodayRecentSection(entries: today.recentEntries)
            }
            .refreshable { await load() }
        } else if let loadError {
            VStack(spacing: 12) {
                EmptyHint(title: "Couldn't load today", systemImage: "exclamationmark.triangle", message: loadError)
                Button("Try again") { Task { await load() } }
                    .buttonStyle(.bordered)
            }
            .padding()
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Due habits first, then the ones already done (without duplicates).
    private func allHabits(_ t: Today) -> [DayHabit] {
        let dueIds = Set(t.habits.due.map { $0.id })
        return t.habits.due + t.habits.done.filter { !dueIds.contains($0.id) }
    }

    // MARK: - Loading

    private func load() async {
        guard let api = session.api else { return }
        do {
            let fresh: Today = try await api.get("/today")
            today = fresh
            loadError = nil
        } catch {
            if Self.isCancellation(error) { return }
            if today == nil {
                loadError = error.localizedDescription
            } else {
                self.error = error.localizedDescription
            }
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let relay = error as? RelayError, case .network(let urlError) = relay, urlError.code == .cancelled { return true }
        return false
    }

    // MARK: - Actions

    private func logWater() {
        guard let api = session.api else { return }
        busy.insert("water")
        Task {
            defer { busy.remove("water") }
            do {
                let _: Ignored = try await api.send("POST", "/logs/water", ["amount": 250, "unit": "ml"])
                await load()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func check(_ habit: DayHabit, done: Bool) {
        guard let api = session.api else { return }
        let key = habit.id
        busy.insert(key)
        Task {
            defer { busy.remove(key) }
            do {
                // Unticking removes the check-in (undo) rather than recording a skip.
                let body: JSONBody = done ? ["habit": .string(habit.id), "done": true] : ["habit": .string(habit.id), "undo": true]
                let _: Ignored = try await api.send("POST", "/habits/check", body)
                await load()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: - Header and quick actions

struct TodayHeaderSection: View {
    let today: Today
    let name: String?

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(greeting)
                    .font(.title2.weight(.bold))
                Text(dateLine)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)

            if today.pendingSignOff > 0 {
                Label(signOffText, systemImage: "checkmark.seal")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var signOffText: String {
        let n = today.pendingSignOff
        return "\(n) change\(n == 1 ? "" : "s") waiting for sign-off"
    }

    private var greeting: String {
        var calendar = Calendar.current
        if let tz = TimeZone(identifier: today.timezone) { calendar.timeZone = tz }
        let hour = calendar.component(.hour, from: Date())
        let part: String
        switch hour {
        case 5..<12: part = "Good morning"
        case 12..<17: part = "Good afternoon"
        case 17..<22: part = "Good evening"
        default: part = "Hello"
        }
        if let name, !name.isEmpty { return "\(part), \(name)" }
        return part
    }

    private var dateLine: String {
        guard let d = RelayDate.date(fromDay: today.date) else { return today.date }
        return d.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

struct TodayQuickActionsSection: View {
    let dueHabits: [DayHabit]
    let busy: Set<String>
    let onWater: () -> Void
    let onCheck: (DayHabit) -> Void

    var body: some View {
        Section("Quick actions") {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Button {
                        onWater()
                    } label: {
                        Label("+250 ml", systemImage: "drop.fill")
                    }
                    .disabled(busy.contains("water"))
                    .accessibilityLabel("Log 250 millilitres of water")

                    ForEach(dueHabits) { habit in
                        Button {
                            onCheck(habit)
                        } label: {
                            Label(habit.name, systemImage: "checkmark.circle")
                        }
                        .disabled(busy.contains(habit.id))
                        .accessibilityLabel("Check \(habit.name)")
                    }
                }
                .buttonStyle(.bordered)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
        }
    }
}
