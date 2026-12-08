import Foundation
import SwiftUI

/// One life-log entry, presented as a sheet: a header (kind, title, time, who logged it), the
/// kind's details (food items and macros, workout exercises and sets, metric value, journal text),
/// notes and tags. Edit changes the title, notes, time and simple kind fields (`PATCH /logs/{id}`
/// with `expected_version`); Delete soft-deletes it (`DELETE /logs/{id}`). Dismisses itself after
/// either.
struct EntryDetailSheet: View {
    let entry: LogEntry

    @Environment(Session.self) private var session
    @Environment(LifeStore.self) private var life
    @Environment(\.dismiss) private var dismiss

    @State private var isEditing = false
    @State private var draft = EntryEditDraft()
    @State private var isSaving = false
    @State private var error: String?
    @State private var conflictMessage: String?
    @State private var confirmingDelete = false
    @State private var successCount = 0
    @FocusState private var focusedItem: UUID?

    private var kind: LifeKind { entry.lifeKind }

    var body: some View {
        NavigationStack {
            Group {
                if isEditing {
                    editForm
                } else {
                    details
                }
            }
            .navigationTitle(isEditing ? "Edit \(kind.title)" : kind.title)
            .inlineTitle()
        }
        .interactiveDismissDisabled(isEditing)
        .errorAlert($error)
        .alert(
            "Changed elsewhere",
            isPresented: Binding(get: { conflictMessage != nil }, set: { if !$0 { conflictMessage = nil } })
        ) {
            Button("OK") {
                Task {
                    await life.didChange(date: entry.date)
                    dismiss()
                }
            }
        } message: {
            Text(conflictMessage ?? "")
        }
        .sensoryFeedback(.success, trigger: successCount)
    }

    // MARK: - Details

    private var details: some View {
        ScreenScroll(spacing: Theme.Space.l) {
            header
            kindDetails
            if !entry.notes.logTrimmed.isEmpty, entry.notes != entry.journalText {
                ScreenSection(title: "Notes") {
                    Text(entry.notes)
                        .font(.body)
                        .textSelection(.enabled)
                        .surfaceCard()
                }
            }
            if !entry.tags.isEmpty {
                ChipFlowLayout(spacing: Theme.Space.xs) {
                    ForEach(entry.tags, id: \.self) { tag in
                        Pill(text: "#\(tag)")
                    }
                }
                .padding(.horizontal, Theme.Space.xs)
            }
            Button(role: .destructive) {
                confirmingDelete = true
            } label: {
                if isSaving {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Label("Delete Entry", systemImage: "trash")
                }
            }
            .buttonStyle(.relaySecondary(Theme.danger, fullWidth: true))
            .disabled(isSaving)
            .padding(.top, Theme.Space.s)
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { dismiss() }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { startEditing() }
                    .disabled(isSaving)
            }
        }
        .confirmationDialog("Delete this entry?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete() }
        } message: {
            Text(entry.title)
        }
    }

    private var eyebrow: String {
        var parts = [kind.title]
        if let meal = entry.meal, !meal.isEmpty, entry.kind == "food" { parts.append(meal.capitalized) }
        if let type = entry.workoutType, entry.kind == "workout" { parts.append(type.capitalized) }
        return parts.joined(separator: " · ")
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            IconBadge(kind, size: .large)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Eyebrow(text: eyebrow, tint: kind.tint)
                Text(entry.title)
                    .font(Theme.Typo.sectionTitle)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(RelayDate.time(entry.occurredAt)) · \(RelayDate.friendlyDay(entry.date, today: life.todayDate))")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                HStack(spacing: Theme.Space.xs) {
                    Text("Logged by")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                    ActorTag(entry.createdBy)
                    if entry.updatedBy.id != entry.createdBy.id {
                        Text("· edited by")
                            .font(Theme.Typo.caption)
                            .foregroundStyle(.secondary)
                        ActorTag(entry.updatedBy)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
        }
        .surfaceCard()
    }

    @ViewBuilder
    private var kindDetails: some View {
        switch entry.kind {
        case "food": foodDetails
        case "water": waterDetails
        case "workout": workoutDetails
        case "metric": metricDetails
        case "journal": journalDetails
        case "habit": habitDetails
        default:
            if !entry.subtitle.isEmpty, entry.subtitle != entry.notes {
                Text(entry.subtitle)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .surfaceCard()
            }
        }
    }

    private static func columns(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Theme.Space.s), count: max(1, min(count, 3)))
    }

    private static func stat(_ value: Double?) -> String {
        value.map { Fmt.num($0) } ?? "–"
    }

    // MARK: Food

    /// A food entry's total for `key`: the server's totals, an explicit top-level value, or the item sum.
    private func nutrient(_ key: String) -> Double? {
        if let v = entry.totals[key] { return v }
        if let v = entry.data[key]?.double { return v }
        let values = (entry.data["items"]?.array ?? []).compactMap { $0[key]?.double }
        return values.isEmpty ? nil : values.reduce(0, +)
    }

    private var foodDetails: some View {
        let items = entry.foodItems
        return ScreenSection(title: "Nutrition") {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                LazyVGrid(columns: Self.columns(2), spacing: Theme.Space.s) {
                    StatTile(title: "Calories", value: Self.stat(nutrient("calories")), unit: "kcal", symbol: "flame.fill", tint: kind.tint)
                    StatTile(title: "Protein", value: Self.stat(nutrient("protein_g")), unit: "g", tint: kind.tint)
                    StatTile(title: "Carbs", value: Self.stat(nutrient("carbs_g")), unit: "g", tint: kind.tint)
                    StatTile(title: "Fat", value: Self.stat(nutrient("fat_g")), unit: "g", tint: kind.tint)
                }
                if !items.isEmpty {
                    Divider()
                    ForEach(items) { item in
                        EntryFoodItemLine(item: item)
                    }
                }
            }
            .surfaceCard()
        }
    }

    // MARK: Water

    private var waterDetails: some View {
        StatTile(title: "Water", value: Self.stat(entry.waterMl), unit: "ml", symbol: kind.symbol, tint: kind.tint)
            .surfaceCard()
    }

    // MARK: Workout

    private var workoutStats: [EntryStat] {
        var stats: [EntryStat] = []
        if let minutes = entry.durationMin { stats.append(EntryStat(title: "Duration", value: Fmt.num(minutes), unit: "min", symbol: "clock.fill")) }
        if let volume = entry.volumeKg, volume > 0 { stats.append(EntryStat(title: "Volume", value: Fmt.num(volume), unit: "kg", symbol: "scalemass.fill")) }
        if let burned = entry.data["calories_burned"]?.double { stats.append(EntryStat(title: "Burned", value: Fmt.num(burned), unit: "kcal", symbol: "flame.fill")) }
        return stats
    }

    private var workoutDetails: some View {
        let stats = workoutStats
        let exercises = entry.exercises
        return Group {
            if !stats.isEmpty || !exercises.isEmpty {
                ScreenSection(title: "Workout", detail: exercises.isEmpty ? nil : "\(exercises.count) exercise\(exercises.count == 1 ? "" : "s")") {
                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        if !stats.isEmpty {
                            LazyVGrid(columns: Self.columns(stats.count), spacing: Theme.Space.s) {
                                ForEach(stats) { stat in
                                    StatTile(title: stat.title, value: stat.value, unit: stat.unit, symbol: stat.symbol, tint: kind.tint)
                                }
                            }
                        }
                        if !stats.isEmpty, !exercises.isEmpty { Divider() }
                        ForEach(exercises) { exercise in
                            VStack(alignment: .leading, spacing: Theme.Space.s) {
                                Text(exercise.name).font(Theme.Typo.rowTitle)
                                if !exercise.sets.isEmpty {
                                    ChipFlowLayout(spacing: Theme.Space.xs) {
                                        ForEach(Array(exercise.sets.enumerated()), id: \.offset) { _, workoutSet in
                                            Pill(text: Self.setText(workoutSet), tint: kind.tint)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .surfaceCard()
                }
            }
        }
    }

    /// "8 × 60 kg", "12 reps", "25:00 · 5 km".
    private static func setText(_ s: LogEntry.WorkoutSet) -> String {
        var parts: [String] = []
        if let reps = s.reps, let kg = s.weightKg, kg > 0 {
            parts.append("\(Fmt.num(reps)) × \(Fmt.num(kg)) kg")
        } else if let reps = s.reps {
            parts.append("\(Fmt.num(reps)) reps")
        } else if let kg = s.weightKg {
            parts.append("\(Fmt.num(kg)) kg")
        }
        if let seconds = s.durationS {
            let total = Int(seconds.rounded())
            parts.append(total >= 60 ? "\(total / 60):\(String(format: "%02d", total % 60))" : "\(total) s")
        }
        if let meters = s.distanceM {
            parts.append(meters >= 1000 ? "\(Fmt.num(meters / 1000)) km" : "\(Fmt.num(meters)) m")
        }
        return parts.isEmpty ? "–" : parts.joined(separator: " · ")
    }

    // MARK: Metric, journal, habit

    private var metricDetails: some View {
        StatTile(
            title: Fmt.nutrient(entry.metricName ?? "value"),
            value: Self.stat(entry.metricValue),
            unit: entry.metricUnit,
            symbol: kind.symbol,
            tint: kind.tint
        )
        .surfaceCard()
    }

    private var journalDetails: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if let mood = entry.mood, (1...5).contains(mood) {
                HStack(spacing: Theme.Space.s) {
                    Text(JournalMoodPicker.faces[mood - 1]).font(.title2)
                    Text("Mood: \(JournalMoodPicker.names[mood - 1])")
                        .font(Theme.Typo.rowSubtitle.weight(.medium))
                        .foregroundStyle(kind.tint)
                }
                .accessibilityElement(children: .combine)
            }
            Text(entry.journalText ?? entry.notes)
                .font(.body)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .surfaceCard()
    }

    private var habitDetails: some View {
        RowView(
            symbol: entry.habitDone ? "checkmark.circle.fill" : "circle",
            tint: entry.habitDone ? Theme.positive : Color.secondary,
            title: entry.habitName ?? entry.title,
            subtitle: entry.habitDone ? "Done" : "Not done"
        )
        .surfaceCard()
    }

    // MARK: - Editing

    private var editForm: some View {
        Form {
            Section {
                TextField("Title", text: $draft.title)
                DatePicker("Time", selection: $draft.occurred, displayedComponents: [.date, .hourAndMinute])
            }
            editKindFields
            Section("Notes") {
                TextEditor(text: $draft.notes)
                    .frame(minHeight: 100)
                    .accessibilityLabel("Notes")
            }
        }
        .canvasList()
        .formToolbar(
            confirm: "Save",
            isSaving: isSaving,
            canSave: !isSaving && draft.patchBody(for: entry).count > 1,
            onCancel: { cancelEditing() },
            onConfirm: { save() }
        )
    }

    private func itemNumber(_ item: LogFoodItemDraft) -> Int {
        (draft.items.firstIndex(where: { $0.id == item.id }) ?? 0) + 1
    }

    @ViewBuilder
    private var editKindFields: some View {
        switch entry.kind {
        case "food":
            Section("Meal") {
                ChoiceChips(
                    options: [""] + LogMeal.all,
                    selection: $draft.meal,
                    tint: LifeKind.food.tint,
                    title: { $0.isEmpty ? "None" : $0.capitalized },
                    symbol: { $0.isEmpty ? nil : LogMeal.symbol($0) }
                )
            }
            ForEach($draft.items) { $item in
                Section {
                    FoodItemBasicFields(item: $item, focus: $focusedItem)
                    FoodItemMacroFields(item: $item)
                    Button("Remove Item", role: .destructive) {
                        withAnimation(Theme.spring) { draft.items.removeAll { $0.id == item.id } }
                    }
                } header: {
                    Text("Item \(itemNumber(item))")
                }
            }
            Section {
                Button {
                    let next = LogFoodItemDraft()
                    withAnimation(Theme.spring) { draft.items.append(next) }
                    focusedItem = next.id
                } label: {
                    Label("Add Item", systemImage: "plus")
                }
            } footer: {
                Text("Totals are recalculated from the items.")
            }
        case "water":
            Section {
                LogNumberField(title: "Amount", unit: "ml", value: $draft.waterMl)
            }
        case "metric":
            Section {
                LabeledContent("Metric", value: Fmt.nutrient(entry.metricName ?? "metric"))
                LogNumberField(title: "Value", unit: entry.metricUnit ?? "", value: $draft.metricValue)
            }
        case "workout":
            Section {
                Text(entry.subtitle.isEmpty ? "Workout" : entry.subtitle)
                    .foregroundStyle(.secondary)
            } footer: {
                Text("Exercises and sets can't be changed here — ask your agent, or delete and log it again.")
            }
        default:
            if !entry.subtitle.isEmpty, entry.subtitle != entry.notes {
                Section {
                    Text(entry.subtitle).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func startEditing() {
        draft = EntryEditDraft(entry: entry)
        withAnimation(Theme.spring) { isEditing = true }
    }

    private func cancelEditing() {
        focusedItem = nil
        withAnimation(Theme.spring) { isEditing = false }
    }

    // MARK: - Writes

    private func save() {
        guard let api = session.api, !isSaving else { return }
        let body = draft.patchBody(for: entry)
        guard body.count > 1 else { cancelEditing(); return }
        let newDay = RelayDate.day(draft.occurred)
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let _: LogEntry = try await api.send("PATCH", "/logs/\(entry.id)", body)
                successCount += 1
                // A new time can move the entry to another day; refresh that one too if it's loaded.
                if newDay != entry.date, life.days[newDay] != nil {
                    await life.loadDay(newDay, force: true)
                }
                await life.didChange(date: entry.date)
                dismiss()
            } catch let failure as RelayError where failure.api?.isConflict == true {
                let reason = failure.api?.message ?? ""
                conflictMessage = "This entry was changed somewhere else, so your edit wasn't saved. It will reload with the latest version.\n\n\(reason)"
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func delete() {
        guard let api = session.api, !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let _: LogEntry = try await api.send("DELETE", "/logs/\(entry.id)")
                successCount += 1
                life.show(Toast(message: "Deleted \(entry.title)", symbol: "trash", tint: .secondary))
                await life.didChange(date: entry.date)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

/// A stat tile's content (workout totals).
private struct EntryStat: Identifiable {
    var id: String { title }
    let title: String
    let value: String
    let unit: String
    let symbol: String
}

/// One food item in an entry: name, amount and macros, calories on the right.
private struct EntryFoodItemLine: View {
    let item: LogEntry.FoodItem

    private var detail: String {
        var parts: [String] = []
        if let q = item.quantity {
            parts.append([Fmt.num(q), item.unit ?? ""].joined(separator: " ").logTrimmed)
        } else if let unit = item.unit, !unit.isEmpty {
            parts.append(unit)
        }
        if let p = item.proteinG { parts.append("P \(Fmt.num(p)) g") }
        if let c = item.carbsG { parts.append("C \(Fmt.num(c)) g") }
        if let f = item.fatG { parts.append("F \(Fmt.num(f)) g") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(item.name).font(Theme.Typo.rowTitle)
                if !detail.isEmpty {
                    Text(detail)
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: Theme.Space.s)
            if let kcal = item.calories {
                Text("\(Fmt.num(kcal)) kcal")
                    .font(Theme.Typo.metricSmall)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }
}
