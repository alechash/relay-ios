import SwiftUI

/// The home screen: a calm summary of today. What needs you first (agent changes to sign off),
/// then how the day is going (eat / drink / move), habits, what's next, and what you and your
/// agents logged. Logging itself is one tap away (+), but most of it arrives from agents.
struct TodayView: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(LifeStore.self) private var life
    @Environment(AppRouter.self) private var router

    @State private var selectedEntry: LogEntry?
    @State private var showHabits = false
    @State private var showJournal = false

    var body: some View {
        NavigationStack {
            ScreenScroll {
                if let today = life.today {
                    TodaySummaryLine(today: today, entries: life.todayDay?.entries.count ?? 0, pending: life.pendingCount)

                    if life.pendingCount > 0 {
                        TodayNeedsYouCard(count: life.pendingCount) { router.tab = .inbox }
                    }

                    TodayRingsCard(today: today, targets: targets(today))

                    let habits = orderedHabits(today)
                    if !habits.isEmpty {
                        ScreenSection(title: "Habits", detail: "\(today.habits.done.count) of \(habits.count)", actionTitle: "Manage", action: { showHabits = true }) {
                            TodayHabitGrid(habits: habits)
                        }
                    }

                    TodayTasksSection(tasks: today.tasks) { router.tab = .tasks }

                    ScreenSection(title: "Logged today", actionTitle: "Timeline", action: {
                        router.timelineDay = today.date
                        router.tab = .timeline
                    }) {
                        TodayActivityCard(entries: recentEntries) { selectedEntry = $0 }
                    }

                    ScreenSection(title: "Journal") {
                        TodayJournalCard(journal: today.journal) { showJournal = true }
                    }
                } else if let error = life.todayError {
                    EmptyState(symbol: "wifi.exclamationmark", title: "Couldn't load today", message: error, actionTitle: "Try again") {
                        Task { await life.refreshToday() }
                    }
                    .padding(.top, Theme.Space.xxl)
                } else {
                    LoadingCard(height: 40)
                    LoadingCard(height: 180)
                    LoadingCard(height: 120)
                }
            }
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        router.quickAdd()
                    } label: {
                        Label("Log", systemImage: "plus")
                    }
                }
            }
            .refreshable {
                await life.refreshToday()
                if let api = session.api { await store.sync(api) }
            }
            .task {
                if life.today == nil { await life.refreshToday() }
            }
            .navigationDestination(isPresented: $showHabits) { HabitsScreen() }
            .sheet(item: $selectedEntry) { EntryDetailSheet(entry: $0) }
            .sheet(isPresented: $showJournal) {
                NavigationStack {
                    JournalForm(date: nil) { showJournal = false }
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { showJournal = false }
                            }
                        }
                }
            }
        }
    }

    // MARK: - Data

    private func targets(_ today: Today) -> [String: Double] {
        var t = today.nutrition.targets
        if let settings = store.logSettings {
            for (k, v) in settings.targets where t[k] == nil { t[k] = v }
        }
        return t
    }

    /// Due first, then done; within each in the order the habits are arranged.
    private func orderedHabits(_ today: Today) -> [DayHabit] {
        let rank = Dictionary(store.liveHabits.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { a, _ in a })
        let all = today.habits.due + today.habits.done
        var seen = Set<String>()
        return all
            .filter { seen.insert($0.id).inserted }
            .sorted { (rank[$0.id] ?? Int.max, $0.name) < (rank[$1.id] ?? Int.max, $1.name) }
    }

    private var recentEntries: [LogEntry] {
        (life.todayDay?.entries ?? [])
            .filter { !$0.deleted && $0.kind != "habit" }
            .sorted { $0.occurredAt > $1.occurredAt }
    }
}
