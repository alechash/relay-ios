import SwiftUI

/// The Log tab: one day of the life log (targets, habits, entries, journal) with a day navigator,
/// an Add menu for new entries, and links to progress, habits and the library.
struct LogView: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store

    /// nil = follow "today" (so the screen rolls over at midnight).
    @State private var selectedDay: String?
    @State private var day: Day?
    @State private var loadError: String?
    @State private var error: String?
    @State private var showingDayPicker = false
    @State private var adding: LogAddKind?
    @State private var editing: LogEntry?
    @State private var togglingHabit: String?
    @State private var path: [LogDestination] = []

    // MARK: Days

    /// Today in the Relay time zone.
    private var today: String {
        let name = store.logSettings?.effectiveTimezone ?? store.logSettings?.timezone ?? ""
        return RelayDate.day(Date(), in: TimeZone(identifier: name) ?? .current)
    }

    private var currentDay: String { selectedDay ?? today }
    private var isToday: Bool { currentDay == today }

    /// The loaded day, only once it matches the day being shown.
    private var shownDay: Day? {
        guard let day, day.date == currentDay else { return nil }
        return day
    }

    private func go(by offset: Int) {
        show(RelayDate.addDays(currentDay, offset))
    }

    private func show(_ newDay: String) {
        selectedDay = newDay == today ? nil : newDay
    }

    private var pickerDate: Binding<Date> {
        Binding(
            get: { RelayDate.date(fromDay: currentDay) ?? Date() },
            set: { show(RelayDate.day($0)) }
        )
    }

    // MARK: Body

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let shown = shownDay {
                    dayContent(shown)
                } else if let loadError {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Couldn't load this day").font(.headline)
                            Text(loadError).font(.subheadline).foregroundStyle(.secondary)
                            Button("Try Again") { reload() }
                        }
                        .padding(.vertical, 4)
                    }
                } else {
                    Section {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    }
                }
            }
            .refreshable { await load() }
            .safeAreaInset(edge: .top, spacing: 0) { navigator }
            .navigationTitle("Log")
            .inlineTitle()
            .toolbar { toolbarContent }
            .navigationDestination(for: LogDestination.self) { destination in
                switch destination {
                case .progress: ProgressScreen()
                case .habits: HabitsScreen()
                case .library: LibraryScreen()
                }
            }
            .task(id: currentDay) { await load() }
            .sheet(isPresented: $showingDayPicker) { dayPicker }
            .sheet(item: $adding) { kind in
                addSheet(kind, context: LogAddContext(day: currentDay, isToday: isToday, onLogged: { reload() }))
            }
            .sheet(item: $editing) { entry in
                LogEntryEditor(entry: entry, onChanged: { reload() })
            }
            .errorAlert($error)
        }
    }

    @ViewBuilder
    private func dayContent(_ shown: Day) -> some View {
        LogTargetsSection(progress: shown.progress)
        LogActivitySection(totals: shown.totals)
        if !shown.habits.isEmpty {
            Section("Habits") {
                LogHabitStrip(habits: shown.habits, busyId: togglingHabit, toggle: { toggle($0) })
            }
        }
        LogEntriesSection(
            entries: shown.entries.filter { $0.kind != "journal" },
            onEdit: { editing = $0 },
            onDelete: { delete($0) }
        )
        LogJournalSection(date: shown.date, journal: shown.journal, error: $error, onSaved: { reload() })
            .id("\(shown.date)|\(shown.journal?.updatedAt ?? "")")
    }

    // MARK: Navigator and toolbar

    private var navigator: some View {
        HStack {
            Button { go(by: -1) } label: {
                Image(systemName: "chevron.left").padding(8)
            }
            .accessibilityLabel("Previous day")

            Spacer()

            Button { showingDayPicker = true } label: {
                Label(RelayDate.friendlyDay(currentDay, today: today), systemImage: "calendar")
                    .font(.headline)
            }
            .accessibilityHint("Choose a day")

            if !isToday {
                Button("Today") { selectedDay = nil }
                    .font(.subheadline)
            }

            Spacer()

            Button { go(by: 1) } label: {
                Image(systemName: "chevron.right").padding(8)
            }
            .disabled(currentDay >= today)
            .accessibilityLabel("Next day")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.bar)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Button { path.append(.progress) } label: {
                    Label("Progress", systemImage: "chart.line.uptrend.xyaxis")
                }
                Button { path.append(.habits) } label: {
                    Label("Habits", systemImage: "checkmark.circle")
                }
                Button { path.append(.library) } label: {
                    Label("Library", systemImage: "books.vertical")
                }
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }

            Menu {
                ForEach(LogAddKind.allCases) { kind in
                    Button { adding = kind } label: {
                        Label(kind.title, systemImage: kind.symbol)
                    }
                }
            } label: {
                Label("Add", systemImage: "plus")
            }
        }
    }

    private var dayPicker: some View {
        NavigationStack {
            DatePicker("Day", selection: pickerDate, in: ...(RelayDate.date(fromDay: today) ?? Date()), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding()
                .navigationTitle("Go to Day")
                .inlineTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Today") {
                            selectedDay = nil
                            showingDayPicker = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showingDayPicker = false }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private func addSheet(_ kind: LogAddKind, context: LogAddContext) -> some View {
        switch kind {
        case .food: LogAddFoodSheet(context: context)
        case .saved: LogAddSavedSheet(context: context)
        case .water: LogAddWaterSheet(context: context)
        case .workout: LogAddWorkoutSheet(context: context)
        case .metric: LogAddMetricSheet(context: context)
        }
    }

    // MARK: Loading and writes

    private func load() async {
        guard let api = session.api else { return }
        let requested = currentDay
        if shownDay == nil { loadError = nil }
        do {
            let fetched: Day = try await api.get("/days/\(requested)")
            guard requested == currentDay else { return }
            day = fetched
            loadError = nil
        } catch {
            guard !Task.isCancelled, requested == currentDay else { return }
            // Keep showing what's already on screen; only an empty screen gets the inline error.
            if shownDay != nil {
                self.error = error.localizedDescription
            } else {
                loadError = error.localizedDescription
            }
        }
    }

    private func reload() {
        Task { await load() }
    }

    private func toggle(_ habit: DayHabit) {
        guard let api = session.api, togglingHabit == nil else { return }
        togglingHabit = habit.id
        // Unticking removes the check-in (undo) rather than recording a skip.
        let body: JSONBody = ["habit": .string(habit.id), "date": .string(currentDay), (habit.done ? "undo" : "done"): true]
        Task {
            defer { togglingHabit = nil }
            do {
                let _: HabitCheck = try await api.send("POST", "/habits/check", body)
                await load()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func delete(_ entry: LogEntry) {
        guard let api = session.api else { return }
        day?.entries.removeAll { $0.id == entry.id }
        Task {
            do {
                let _: LogEntry = try await api.send("DELETE", "/logs/\(entry.id)")
            } catch {
                self.error = error.localizedDescription
            }
            await load()
        }
    }
}
