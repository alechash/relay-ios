import Foundation
import SwiftUI

/// The day page (DESIGN.md § Screen patterns). It reads top to bottom like a daybook: who and when,
/// anything agents need you for, the day's intention, the few things in focus, rhythms, body, mind,
/// and what's been logged so far. After 6 pm Mind moves up and asks how the day went.
struct TodayView: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(LifeStore.self) private var life
    @Environment(AppRouter.self) private var router
    @AppStorage("displayName") private var displayName = ""

    @State private var selectedEntry: LogEntry?
    @State private var showHabits = false
    @State private var showJournal = false
    @State private var showIntention = false

    var body: some View {
        NavigationStack {
            ScreenScroll {
                if let today = life.today {
                    let part = DayPart()
                    DayHeader(eyebrow: dateText(today), title: greeting(part), sentence: TodaySentence.text(today: today, focus: focusCount(today)))

                    if life.pendingCount > 0 {
                        AgentNote(count: life.pendingCount, agents: life.pendingAgents) { router.tab = .inbox }
                    }

                    TodayIntentionCard(intention: today.journal?.intention) { showIntention = true }

                    TodayFocusSection(tasks: today.tasks)

                    if part.isReflective {
                        mind(today, reflective: true)
                    }

                    let habits = orderedHabits(today)
                    if !habits.isEmpty {
                        ScreenSection(title: "Rhythms", detail: "\(today.habits.done.count) of \(habits.count) kept", actionTitle: "Manage", action: { showHabits = true }) {
                            TodayHabitGrid(habits: habits)
                        }
                    }

                    ScreenSection(title: "Body") {
                        TodayBodyCard(today: today, targets: targets(today))
                    }

                    if !part.isReflective {
                        mind(today, reflective: false)
                    }

                    ScreenSection(title: "So far today", actionTitle: "Day", action: {
                        router.timelineDay = today.date
                        router.tab = .timeline
                    }) {
                        TodayActivityCard(entries: recentEntries) { selectedEntry = $0 }
                    }
                } else if let error = life.todayError {
                    EmptyState(symbol: "wifi.exclamationmark", title: "Couldn't load today", message: error, actionTitle: "Try again") {
                        Task { await life.refreshToday() }
                    }
                    .padding(.top, Theme.Space.xxl)
                } else {
                    LoadingCard(height: 96)
                    LoadingCard(height: 120)
                    LoadingCard(height: 180)
                }
            }
            .navigationTitle("Today")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .principal) {
                    // The DayHeader is the title; "Today" stays for back buttons only.
                    Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
                }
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
            .sheet(isPresented: $showIntention) {
                TodayIntentionSheet(current: life.today?.journal?.intention ?? "")
            }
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

    private func mind(_ today: Today, reflective: Bool) -> some View {
        ScreenSection(title: reflective ? "How did today go?" : "Mind") {
            TodayMindCard(journal: today.journal, reflective: reflective) { showJournal = true }
        }
    }

    // MARK: - Words

    private func greeting(_ part: DayPart) -> String {
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? part.greeting : "\(part.greeting), \(name)"
    }

    private func dateText(_ today: Today) -> String {
        guard let d = RelayDate.date(fromDay: today.date) else { return today.date }
        return d.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    // MARK: - Data

    private func focusCount(_ today: Today) -> Int {
        TodayFocusSection.items(today.tasks).count
    }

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
            .filter { !$0.deleted && $0.kind != "habit" && $0.kind != "journal" }
            .sorted { $0.occurredAt > $1.occurredAt }
    }
}

/// The one sentence under the greeting: what the day holds, in words.
enum TodaySentence {
    static func text(today: Today, focus: Int) -> String {
        var parts: [String] = []
        if focus > 0 { parts.append("\(words(focus)) \(focus == 1 ? "thing" : "things") in focus") }
        let left = today.habits.due.filter { $0.due && !$0.done }.count
        let kept = today.habits.done.count
        if left > 0 {
            parts.append("\(words(left)) \(left == 1 ? "rhythm" : "rhythms") to keep")
        } else if kept > 0 {
            parts.append("every rhythm kept")
        }
        guard let last = parts.last else {
            return DayPart().isReflective ? "A quiet day. Time to wind down." : "Nothing pressing. Room for what matters."
        }
        let joined = parts.count == 1 ? last : parts.dropLast().joined(separator: ", ") + " and " + last
        return joined.prefix(1).uppercased() + joined.dropFirst() + "."
    }

    /// "one" … "nine", then digits.
    static func words(_ n: Int) -> String {
        guard (1...9).contains(n) else { return "\(n)" }
        let f = NumberFormatter()
        f.numberStyle = .spellOut
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}
