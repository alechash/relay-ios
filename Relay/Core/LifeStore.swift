import Foundation
import Observation
import SwiftUI

/// Which main tab is showing; screens switch tabs through this (e.g. the agent note → Inbox).
/// `timeline` is shown as "Days" and `tasks` as "Plans" (DESIGN.md § Vocabulary).
enum AppTab: Hashable {
    case today, timeline, inbox, tasks, you
}

@Observable
final class AppRouter {
    var tab: AppTab = .today
    /// Open the quick-add sheet (from any tab).
    var showQuickAdd = false
    /// The day quick add logs to (nil = today, stamped with the current time).
    var quickAddDate: String?

    func quickAdd(on date: String? = nil) {
        quickAddDate = date
        showQuickAdd = true
    }
    /// A day the Days tab should show next time it appears.
    var timelineDay: String?
    /// A card the Plans tab should open next time it appears.
    var openCard: String?

    func open(card id: String) {
        openCard = id
        tab = .tasks
    }
}

/// A short confirmation shown at the bottom of the screen ("Logged 250 ml water · Undo").
struct Toast: Identifiable, Equatable {
    let id = UUID()
    var message: String
    var symbol: String
    var tint: Color
    var undo: (() async -> Void)? = nil

    static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
}

/// Live life-log state: today's summary, loaded days and the sign-off count. These are aggregates
/// computed by the server, so they're fetched rather than derived from the sync cache. Every write
/// made through here refreshes what it affects, so screens never have to coordinate reloads.
@Observable
final class LifeStore {
    private(set) var api: RelayAPI?

    /// Connects to the signed-in server (nil on sign-out, which clears everything).
    func connect(_ api: RelayAPI?) {
        if api == nil || api !== self.api { reset() }
        self.api = api
    }

    private(set) var today: Today?
    /// `/days/{date}` responses by date (today's included).
    private(set) var days: [String: Day] = [:]
    private(set) var loadingDays: Set<String> = []
    private(set) var todayError: String?
    /// Pending sign-off count (badge on the Inbox tab).
    var pendingCount = 0
    /// Pending sign-offs per card id (the sync cache doesn't carry review state).
    private(set) var pendingByCard: [String: Int] = [:]
    /// Names of the agents whose changes are waiting (for "Claude made 3 changes…").
    private(set) var pendingAgents: [String] = []
    /// The latest error from an action (shown by the root view).
    var actionError: String?
    var toast: Toast?

    /// Today's date in the Relay time zone ("YYYY-MM-DD").
    var todayDate: String { today?.date ?? RelayDate.day(Date()) }
    var todayDay: Day? { days[todayDate] }

    // MARK: - Loading

    /// Refreshes `/today` and today's `/days` entry together.
    func refreshToday() async {
        guard let api else { return }
        do {
            let fresh: Today = try await api.get("/today")
            today = fresh
            pendingCount = fresh.pendingSignOff
            todayError = nil
            await loadDay(fresh.date, force: true)
            if fresh.pendingSignOff > 0 {
                if let queue: ReviewQueue = try? await api.get("/reviews", query: ["limit": "500"]) { setPending(queue) }
            } else {
                pendingByCard = [:]
                pendingAgents = []
            }
        } catch {
            if Self.isCancellation(error) { return }
            todayError = error.localizedDescription
        }
    }

    /// Loads one day (cached unless `force`).
    func loadDay(_ date: String, force: Bool = false) async {
        guard let api, force || days[date] == nil, !loadingDays.contains(date) else { return }
        loadingDays.insert(date)
        defer { loadingDays.remove(date) }
        do {
            let day: Day = try await api.get("/days/\(date)")
            days[date] = day
        } catch {
            if Self.isCancellation(error) { return }
            if days[date] == nil { actionError = error.localizedDescription }
        }
    }

    /// Updates the badge and per-card counts from a freshly loaded sign-off queue.
    func setPending(_ queue: ReviewQueue) {
        pendingCount = queue.pendingCount
        var byCard: [String: Int] = [:]
        for e in queue.events {
            if let card = e.cardId ?? (e.entityType == "card" ? e.entityId : nil) { byCard[card, default: 0] += 1 }
        }
        pendingByCard = byCard
        var names: [String] = []
        for g in queue.groups where !names.contains(g.actor.name) { names.append(g.actor.name) }
        pendingAgents = names
    }

    /// Call after anything changed the log for `date` (nil = today).
    func didChange(date: String? = nil) async {
        let d = date ?? todayDate
        if d != todayDate { await loadDay(d, force: true) }
        await refreshToday()
    }

    // MARK: - Actions

    /// Logs water for today with an undo toast.
    func addWater(_ ml: Double) async {
        guard let api else { return }
        do {
            let entry: LogEntry = try await api.send("POST", "/logs/water", ["amount": .number(ml), "unit": "ml"])
            show(Toast(message: "Logged \(Fmt.num(ml)) ml water", symbol: LifeKind.water.symbol, tint: LifeKind.water.tint) { [weak self] in
                await self?.delete(entry, toast: false)
            })
            await didChange()
        } catch {
            actionError = error.localizedDescription
        }
    }

    /// Marks a habit done or not done for today (optimistic).
    func setHabit(_ habit: DayHabit, done: Bool) async {
        guard let api else { return }
        if var t = today {
            var h = habit
            h.done = done
            t.habits.due.removeAll { $0.id == habit.id }
            t.habits.done.removeAll { $0.id == habit.id }
            if done { t.habits.done.append(h) } else { t.habits.due.append(h) }
            withAnimation(Theme.animation) { today = t }
        }
        var body: JSONBody = ["habit": .string(habit.id)]
        if !done { body["undo"] = true }
        do {
            let _: HabitCheck = try await api.send("POST", "/habits/check", body)
        } catch {
            actionError = error.localizedDescription
        }
        await didChange()
    }

    /// Sets (or, with nil, clears) today's mood. Optimistic; silent on success.
    func setMood(_ mood: Int?) async {
        guard let api else { return }
        let before = today?.journal
        editTodayJournal { $0.mood = mood }
        do {
            let _: LogEntry = try await api.send("POST", "/journal", ["mood": JSONValue(mood)])
        } catch {
            restoreTodayJournal(before)
            actionError = error.localizedDescription
        }
        await didChange()
    }

    /// Sets today's intention ("" clears it). Optimistic; silent on success.
    func setIntention(_ text: String) async {
        guard let api else { return }
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let before = today?.journal
        editTodayJournal { $0.intention = line.isEmpty ? nil : line }
        do {
            let _: LogEntry = try await api.send("POST", "/journal", ["intention": .string(line)])
        } catch {
            restoreTodayJournal(before)
            actionError = error.localizedDescription
        }
        await didChange()
    }

    private func restoreTodayJournal(_ journal: Journal?) {
        guard var t = today else { return }
        t.journal = journal
        withAnimation(Theme.animation) { today = t }
    }

    /// Applies a local edit to today's journal, creating a placeholder when there's none yet.
    private func editTodayJournal(_ edit: (inout Journal) -> Void) {
        guard var t = today else { return }
        var j = t.journal ?? Journal(id: "local", text: "", mood: nil, intention: nil, updatedAt: RelayDate.timestamp(Date()))
        edit(&j)
        t.journal = j
        withAnimation(Theme.animation) { today = t }
    }

    /// Soft-deletes an entry (with an undo-free confirmation toast).
    func delete(_ entry: LogEntry, toast: Bool = true) async {
        guard let api else { return }
        do {
            let _: LogEntry = try await api.send("DELETE", "/logs/\(entry.id)")
            if toast { show(Toast(message: "Deleted \(entry.title)", symbol: "trash", tint: .secondary)) }
        } catch {
            actionError = error.localizedDescription
        }
        await didChange(date: entry.date)
    }

    func show(_ t: Toast) {
        withAnimation(Theme.animation) { toast = t }
        let id = t.id
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if toast?.id == id { withAnimation(Theme.animation) { toast = nil } }
        }
    }

    // MARK: - Helpers

    private func reset() {
        today = nil
        days = [:]
        pendingCount = 0
        pendingByCard = [:]
        pendingAgents = []
        todayError = nil
    }

    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let relay = error as? RelayError, case .network(let e) = relay, e.code == .cancelled { return true }
        return false
    }
}
