import Foundation
import SwiftUI

/// Days: your life a day at a time. A week strip to move between days, the day's header and its
/// sentence, the journal as the day's story, then everything logged, grouped by time of day.
struct TimelineScreen: View {
    @Environment(LifeStore.self) private var life
    @Environment(AppRouter.self) private var router

    @State private var day: String?
    @State private var filter: TimelineFilter = .all
    @State private var selectedEntry: LogEntry?
    @State private var pendingDelete: LogEntry?

    private var shownDay: String { day ?? life.todayDate }
    private var loaded: Day? { life.days[shownDay] }

    var body: some View {
        NavigationStack {
            List {
                if let loaded {
                    Section {
                        TimelineDaySummary(day: loaded, today: life.todayDate)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                    if let journal = loaded.journal, TimelineJournalRow.hasContent(journal), filter.includes(.journal) {
                        Section {
                            TimelineJournalRow(journal: journal)
                                .listRowBackground(Theme.surface)
                        }
                    }
                    let groups = TimelineGroup.build(entries: filtered(loaded.entries), tasks: filter.includes(.task) ? loaded.tasks.completed : [])
                    if groups.isEmpty {
                        Section {
                            EmptyState(
                                symbol: filter == .all ? "calendar.badge.clock" : "line.3.horizontal.decrease.circle",
                                title: filter == .all ? "A blank page" : "Nothing matches",
                                message: filter == .all ? "What you and your agents log for this day lands here." : "Try another filter.",
                                actionTitle: filter == .all ? "Log something" : nil,
                                action: filter == .all ? { router.quickAdd(on: shownDay == life.todayDate ? nil : shownDay) } : nil
                            )
                            .listRowBackground(Color.clear)
                        }
                    }
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.items) { item in
                                row(item)
                                    .listRowBackground(Theme.surface)
                            }
                        } header: {
                            Text(group.title)
                                .font(Theme.Typo.eyebrow)
                        }
                    }
                } else {
                    Section {
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 160)
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .groupedList()
            .canvasList()
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: Theme.Space.s) {
                    TimelineWeekStrip(selected: shownDay, today: life.todayDate) { day = $0 }
                    TimelineFilterBar(filter: $filter)
                }
                .padding(.bottom, Theme.Space.s)
                .background(Theme.canvas)
            }
            .navigationTitle("Days")
            .inlineTitle()
            .toolbar {
                if shownDay != life.todayDate {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Today") { withAnimation(Theme.animation) { day = nil } }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        router.quickAdd(on: shownDay == life.todayDate ? nil : shownDay)
                    } label: {
                        Label("Log", systemImage: "plus")
                    }
                }
            }
            .task(id: shownDay) { await life.loadDay(shownDay) }
            .refreshable { await life.loadDay(shownDay, force: true) }
            .onAppear(perform: takeRequestedDay)
            .onChange(of: router.timelineDay) { _, _ in takeRequestedDay() }
            .sheet(item: $selectedEntry) { EntryDetailSheet(entry: $0) }
            .confirmationDialog(
                "Delete this entry?",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible,
                presenting: pendingDelete
            ) { entry in
                Button("Delete \(entry.title)", role: .destructive) {
                    Task { await life.delete(entry) }
                }
            } message: { _ in
                Text("It stays in Relay's history and can be restored from the web.")
            }
        }
    }

    @ViewBuilder
    private func row(_ item: TimelineItemModel) -> some View {
        switch item {
        case .entry(let entry):
            Button { selectedEntry = entry } label: { EntryRow(entry: entry) }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { pendingDelete = entry } label: { Label("Delete", systemImage: "trash") }
                }
                .contextMenu {
                    Button { selectedEntry = entry } label: { Label("Open", systemImage: "doc.text.magnifyingglass") }
                    Button(role: .destructive) { pendingDelete = entry } label: { Label("Delete", systemImage: "trash") }
                }
        case .task(let task):
            Button { router.open(card: task.id) } label: {
                RowView(symbol: "checkmark.circle.fill", tint: LifeKind.task.tint, title: task.title, subtitle: "Completed · \(task.ref) · \(task.board)")
            }
            .buttonStyle(.plain)
        }
    }

    private func filtered(_ entries: [LogEntry]) -> [LogEntry] {
        entries.filter { !$0.deleted && filter.matches($0) }
    }

    private func takeRequestedDay() {
        guard let requested = router.timelineDay else { return }
        router.timelineDay = nil
        day = requested == life.todayDate ? nil : requested
    }
}

// MARK: - Filters

enum TimelineFilter: Hashable, CaseIterable, Identifiable {
    case all, agents, food, water, workout, body, habits, journal, tasks

    var id: Self { self }

    var title: String {
        switch self {
        case .all: return "All"
        case .agents: return "By agents"
        case .food: return "Food"
        case .water: return "Water"
        case .workout: return "Workouts"
        case .body: return "Body"
        case .habits: return "Habits"
        case .journal: return "Journal"
        case .tasks: return "Tasks"
        }
    }

    var symbol: String? {
        switch self {
        case .all: return nil
        case .agents: return "sparkles"
        case .food: return LifeKind.food.symbol
        case .water: return LifeKind.water.symbol
        case .workout: return LifeKind.workout.symbol
        case .body: return LifeKind.metric.symbol
        case .habits: return LifeKind.habit.symbol
        case .journal: return LifeKind.journal.symbol
        case .tasks: return LifeKind.task.symbol
        }
    }

    var tint: Color {
        switch self {
        case .all: return Theme.accent
        case .agents: return Theme.agent
        case .food: return LifeKind.food.tint
        case .water: return LifeKind.water.tint
        case .workout: return LifeKind.workout.tint
        case .body: return LifeKind.metric.tint
        case .habits: return LifeKind.habit.tint
        case .journal: return LifeKind.journal.tint
        case .tasks: return LifeKind.task.tint
        }
    }

    private var kind: LifeKind? {
        switch self {
        case .food: return .food
        case .water: return .water
        case .workout: return .workout
        case .body: return .metric
        case .habits: return .habit
        case .journal: return .journal
        case .tasks: return .task
        case .all, .agents: return nil
        }
    }

    /// Whether items of `kind` show at all under this filter.
    func includes(_ kind: LifeKind) -> Bool {
        switch self {
        case .all: return true
        case .agents: return kind != .task
        default: return self.kind == kind
        }
    }

    func matches(_ entry: LogEntry) -> Bool {
        switch self {
        case .all: return true
        case .agents: return entry.createdBy.isAgent
        default: return entry.lifeKind == kind
        }
    }
}

struct TimelineFilterBar: View {
    @Binding var filter: TimelineFilter

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Space.s) {
                ForEach(TimelineFilter.allCases) { f in
                    Chip(title: f.title, symbol: f.symbol, tint: f.tint, isSelected: filter == f) {
                        withAnimation(Theme.animation) { filter = f }
                    }
                }
            }
            .padding(.horizontal, Theme.Space.page)
        }
    }
}

// MARK: - Grouping

enum TimelineItemModel: Identifiable {
    case entry(LogEntry)
    case task(TaskRef)

    var id: String {
        switch self {
        case .entry(let e): return "e:" + e.id
        case .task(let t): return "t:" + t.id
        }
    }
}

/// Morning / afternoon / evening / night buckets, newest first.
struct TimelineGroup: Identifiable {
    var id: Int
    var title: String
    var items: [TimelineItemModel]

    static func build(entries: [LogEntry], tasks: [TaskRef]) -> [TimelineGroup] {
        var buckets: [Int: [(Date, TimelineItemModel)]] = [:]
        for e in entries {
            let d = RelayDate.parse(e.occurredAt) ?? .distantPast
            buckets[bucket(d), default: []].append((d, .entry(e)))
        }
        // Completed tasks have no time in the day aggregate; they sit at the end of the day.
        for t in tasks {
            buckets[3, default: []].append((.distantFuture, .task(t)))
        }
        return buckets.keys.sorted(by: >).map { key in
            let items = (buckets[key] ?? []).sorted { $0.0 > $1.0 }.map { $0.1 }
            return TimelineGroup(id: key, title: titles[key], items: items)
        }
    }

    private static let titles = ["Night", "Morning", "Afternoon", "Evening"]

    /// 0 night (before 5), 1 morning, 2 afternoon, 3 evening (after 17:00).
    private static func bucket(_ d: Date) -> Int {
        let h = Calendar.current.component(.hour, from: d)
        switch h {
        case 5..<12: return 1
        case 12..<17: return 2
        case 17...: return 3
        default: return 0
        }
    }
}
