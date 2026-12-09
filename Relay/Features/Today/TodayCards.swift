import Foundation
import SwiftUI

// The sections of the Today page, in page order.

// MARK: - Intention

/// The day's one line, set off by an ember rule like a pull quote. Tap to set or change it.
struct TodayIntentionCard: View {
    let intention: String?
    let edit: () -> Void

    var body: some View {
        Button(action: edit) {
            HStack(alignment: .top, spacing: Theme.Space.l) {
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    Eyebrow(text: "Intention", tint: Theme.accent)
                    if let intention, !intention.isEmpty {
                        Text(intention)
                            .font(Theme.Typo.statement)
                            .foregroundStyle(Theme.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("What would make today good?")
                            .font(Theme.Typo.statement)
                            .foregroundStyle(.secondary)
                        Text("Set one line for the day. Your agents can read it too.")
                            .font(Theme.Typo.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, Theme.Space.xs)
            .padding(.horizontal, Theme.Space.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Intention")
        .accessibilityValue(intention ?? "Not set")
        .accessibilityHint(intention == nil ? "Sets today's intention" : "Changes today's intention")
    }
}

/// Set, change or clear today's intention.
struct TodayIntentionSheet: View {
    let current: String
    @Environment(LifeStore.self) private var life
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @FocusState private var focused: Bool

    private static let limit = 280

    init(current: String) {
        self.current = current
        _text = State(initialValue: current)
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("What would make today good?")
                    .font(Theme.Typo.sectionTitle)
                TextField("Be present at dinner", text: $text, axis: .vertical)
                    .font(Theme.Typo.statement)
                    .lineLimit(1...4)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { if !trimmed.isEmpty { save(trimmed) } }
                    .raisedWell(padding: Theme.Space.l)
                    .onChange(of: text) { _, new in
                        if new.count > Self.limit { text = String(new.prefix(Self.limit)) }
                    }
                Text("One line is enough. It stays with today.")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
                if !current.isEmpty {
                    Button("Clear intention", role: .destructive) { save("") }
                        .buttonStyle(.relaySecondary(Theme.danger))
                }
                Spacer(minLength: 0)
            }
            .padding(Theme.Space.page)
            .background(Theme.canvas.ignoresSafeArea())
            .navigationTitle("Intention")
            .inlineTitle()
            .formToolbar(confirm: "Set", isSaving: false, canSave: !trimmed.isEmpty && trimmed != current, onCancel: { dismiss() }) {
                save(trimmed)
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }

    private func save(_ line: String) {
        dismiss()
        let life = self.life
        Task { await life.setIntention(line) }
    }
}

// MARK: - Focus

/// The few tasks that matter today (overdue, due today, in progress), at most three. Tick to finish
/// a task (it moves to its board's done column, with Undo); tap the row to open it in Plans.
struct TodayFocusSection: View {
    let tasks: Today.Tasks

    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(LifeStore.self) private var life
    @Environment(AppRouter.self) private var router
    @State private var completing: Set<String> = []
    @State private var finished = 0

    static let limit = 3

    static func items(_ tasks: Today.Tasks) -> [TodayUpNextItem] {
        var seen = Set<String>()
        var out: [TodayUpNextItem] = []
        for t in tasks.overdue where seen.insert(t.id).inserted { out.append(TodayUpNextItem(task: t, urgency: .overdue)) }
        for t in tasks.dueToday where seen.insert(t.id).inserted { out.append(TodayUpNextItem(task: t, urgency: .today)) }
        for t in tasks.inProgress where seen.insert(t.id).inserted { out.append(TodayUpNextItem(task: t, urgency: .doing)) }
        return out
    }

    var body: some View {
        let all = Self.items(tasks)
        let shown = Array(all.prefix(Self.limit))
        let doneToday = tasks.completedToday.count
        ScreenSection(title: "Focus", detail: doneToday > 0 ? "\(doneToday) done today" : nil, actionTitle: "Plans", action: { router.tab = .tasks }) {
            VStack(spacing: 0) {
                if shown.isEmpty {
                    Text(doneToday > 0 ? "Nothing else pressing. You finished \(doneToday) today." : "Nothing pressing today. When an agent or you add a due date, it shows here.")
                        .font(Theme.Typo.rowSubtitle)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, Theme.Space.s)
                }
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        Divider().padding(.leading, TodayFocusRow.checkWidth + Theme.Space.m)
                    }
                    TodayFocusRow(
                        item: item,
                        isCompleting: completing.contains(item.id),
                        canComplete: doneColumn(for: item.task) != nil,
                        complete: { complete(item.task) },
                        open: { router.open(card: item.task.id) }
                    )
                }
                if all.count > shown.count {
                    Divider().padding(.leading, TodayFocusRow.checkWidth + Theme.Space.m)
                    Button {
                        router.tab = .tasks
                    } label: {
                        Text("\(all.count - shown.count) more in Plans")
                            .font(Theme.Typo.rowSubtitle.weight(.medium))
                            .foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, TodayFocusRow.checkWidth + Theme.Space.m)
                            .padding(.vertical, Theme.Space.m)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .surfaceCard(padding: Theme.Space.m)
        }
        .sensoryFeedback(.success, trigger: finished)
    }

    private func doneColumn(for task: TaskRef) -> Column? {
        guard let card = store.cards[task.id] else { return nil }
        return store.columns(in: card.boardId).first { $0.isDone }
    }

    private func complete(_ task: TaskRef) {
        guard let api = session.api, let card = self.store.cards[task.id], let done = doneColumn(for: task) else { return }
        let store = self.store
        let life = self.life
        let fromColumnId = card.columnId
        completing.insert(task.id)
        Task {
            do {
                _ = try await TasksActions.move(task.id, to: done.id, api: api, store: store)
                finished += 1
                life.show(Toast(message: "Done: \(task.title)", symbol: "checkmark.circle.fill", tint: Theme.positive) {
                    do {
                        _ = try await TasksActions.move(task.id, to: fromColumnId, api: api, store: store)
                    } catch {
                        life.actionError = error.localizedDescription
                    }
                    await life.refreshToday()
                })
                await life.refreshToday()
            } catch {
                life.actionError = error.localizedDescription
            }
            completing.remove(task.id)
        }
    }
}

struct TodayUpNextItem: Identifiable {
    enum Urgency { case overdue, today, doing }
    var task: TaskRef
    var urgency: Urgency
    var id: String { task.id }
}

/// A check to finish the task, then its title and when it's due. The row opens the card.
struct TodayFocusRow: View {
    let item: TodayUpNextItem
    let isCompleting: Bool
    let canComplete: Bool
    let complete: () -> Void
    let open: () -> Void

    static let checkWidth: CGFloat = 28

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Button(action: complete) {
                Image(systemName: isCompleting ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isCompleting ? Theme.positive : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: Self.checkWidth, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canComplete || isCompleting)
            .opacity(canComplete ? 1 : 0.35)
            .accessibilityLabel("Finish \(item.task.title)")

            Button(action: open) {
                HStack(spacing: Theme.Space.s) {
                    VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                        Text(item.task.title)
                            .font(Theme.Typo.rowTitle)
                            .foregroundStyle(isCompleting ? .secondary : .primary)
                            .strikethrough(isCompleting, color: .secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: Theme.Space.xs) {
                            Text(when)
                                .foregroundStyle(item.urgency == .overdue ? Theme.danger : Color.secondary)
                            Text("· \(item.task.board)")
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .font(Theme.Typo.caption)
                    }
                    Spacer(minLength: Theme.Space.s)
                    if let p = item.task.priority, p == "high" || p == "urgent" {
                        Pill(text: p.capitalized, tint: priorityColor(p))
                    }
                }
                .padding(.vertical, Theme.Space.s)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .animation(Theme.animation, value: isCompleting)
    }

    private var when: String {
        switch item.urgency {
        case .overdue:
            if let due = item.task.dueOn {
                return "Due \(RelayDate.friendlyDay(due, today: RelayDate.day(Date())).lowercased())"
            }
            return "Overdue"
        case .today: return "Due today"
        case .doing: return item.task.status ?? "In progress"
        }
    }
}

// MARK: - Rhythms

/// Habit tiles: tap to keep, tap again to undo.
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
                .font(.title3)
                .foregroundStyle(habit.done ? tint : Color.secondary)
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(habit.name)
                    .font(Theme.Typo.rowSubtitle.weight(.medium))
                    .foregroundStyle(habit.done ? .secondary : .primary)
                    .lineLimit(2)
                Text(caption)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(Theme.Space.m)
        .frame(minHeight: 56)
        .background(habit.done ? tint.opacity(0.1) : Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.m, style: .continuous).strokeBorder(habit.done ? tint.opacity(0.3) : Theme.hairline, lineWidth: 0.5))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(habit.done ? "Kept" : "Not yet")
    }

    /// Calm, never guilt: a streak when there is one, otherwise a plain state.
    private var caption: String {
        if habit.streak > 1 { return "\(habit.streak) days running" }
        if habit.done { return "Kept today" }
        return habit.due ? "Today" : "Optional today"
    }
}

// MARK: - Body

/// Nourish, Hydrate and Move as balance meters, measures as one line, and one-tap water.
struct TodayBodyCard: View {
    let today: Today
    let targets: [String: Double]

    @Environment(LifeStore.self) private var life
    @State private var adding = false

    private static let inset: CGFloat = 24 + Theme.Space.m

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            BalanceMeter(kind: .food, value: today.nutrition.soFar["calories"] ?? 0, target: targets["calories"], unit: "kcal")
            Divider().padding(.leading, Self.inset)
            BalanceMeter(kind: .water, value: today.waterMl, target: targets["water_ml"], unit: "ml") {
                Button {
                    adding = true
                    Task {
                        await life.addWater(250)
                        adding = false
                    }
                } label: {
                    if adding {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("+250")
                    }
                }
                .buttonStyle(.relaySecondary(LifeKind.water.tint))
                .disabled(adding)
                .accessibilityLabel("Add 250 millilitres of water")
            }
            Divider().padding(.leading, Self.inset)
            BalanceMeter(kind: .workout, value: today.workouts.minutes, target: dailyMinutesTarget, unit: "min")
            if !today.metricsToday.isEmpty {
                Divider().padding(.leading, Self.inset)
                measures
            }
        }
        .surfaceCard()
    }

    private var measures: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Image(systemName: LifeKind.metric.symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(LifeKind.metric.tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(LifeKind.metric.area)
                    .font(Theme.Typo.rowTitle)
                Text(today.metricsToday.prefix(3).map { reading in
                    "\(reading.name) \(Fmt.num(reading.value))\(reading.unit.map { " \($0)" } ?? "")"
                }.joined(separator: " · "))
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    /// The weekly minutes target spread over seven days.
    private var dailyMinutesTarget: Double? {
        targets["workout_minutes_per_week"].map { ($0 / 7).rounded() }
    }
}

// MARK: - Mind

/// Mood (one tap) and the journal: the words read in the serif voice.
struct TodayMindCard: View {
    let journal: Journal?
    let reflective: Bool
    let write: () -> Void

    @Environment(LifeStore.self) private var life

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            MoodPicker(selection: journal?.mood) { mood in
                let life = self.life
                Task { await life.setMood(mood) }
            }
            Divider()
            Button(action: write) {
                HStack(alignment: .top, spacing: Theme.Space.m) {
                    if let text = journal?.text, !text.isEmpty {
                        VStack(alignment: .leading, spacing: Theme.Space.xs) {
                            Text(text)
                                .font(Theme.Typo.reading)
                                .foregroundStyle(Theme.ink)
                                .lineLimit(5)
                                .multilineTextAlignment(.leading)
                            if let journal {
                                Text("Updated \(RelayDate.time(journal.updatedAt)) · Add more")
                                    .font(Theme.Typo.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Text(reflective ? "Write a few lines about today" : "What's on your mind?")
                            .font(Theme.Typo.reading)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: Theme.Space.s)
                    Image(systemName: "square.and.pencil")
                        .foregroundStyle(LifeKind.journal.tint)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(journal?.text.isEmpty == false ? "Journal" : "Write in your journal")
        }
        .surfaceCard()
    }
}

// MARK: - So far today

/// The latest entries, newest first, with who logged them.
struct TodayActivityCard: View {
    let entries: [LogEntry]
    let select: (LogEntry) -> Void

    var body: some View {
        if entries.isEmpty {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                Image(systemName: "sparkles")
                    .foregroundStyle(Theme.agent)
                    .accessibilityHidden(true)
                Text("Nothing logged yet. Tell an agent what you ate or how training went and it lands here, or tap + to log it yourself.")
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
