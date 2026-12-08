import Foundation
import SwiftUI

/// Log a saved food, meal or workout from the library: pick one (searchable, most used first),
/// then choose servings and meal and log it. Shows the synced cache straight away and refreshes it
/// from `GET /library`. Pushed inside the quick-add sheet.
struct SavedItemForm: View {
    var date: String?
    var onDone: () -> Void

    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store

    @State private var fetched: [LibraryItem]?
    @State private var query = ""
    @State private var loadError: String?
    @State private var picked: LibraryItem?

    private var all: [LibraryItem] { fetched ?? store.liveLibrary }

    private var filtered: [LibraryItem] {
        let q = query.logTrimmed
        guard !q.isEmpty else { return all }
        return all.filter { item in
            item.name.localizedCaseInsensitiveContains(q)
                || item.aliases.contains(where: { alias in alias.localizedCaseInsensitiveContains(q) })
        }
    }

    var body: some View {
        List {
            if filtered.isEmpty {
                Section {
                    if all.isEmpty {
                        EmptyState(
                            symbol: "bookmark",
                            title: "Nothing saved yet",
                            message: "Save foods, meals and workouts to your library — or ask your agent to — and log them here in two taps."
                        )
                    } else {
                        EmptyState(symbol: "magnifyingglass", title: "No matches", message: "Try another name.")
                    }
                }
                .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(filtered) { item in
                        Button { picked = item } label: {
                            SavedItemRow(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text(query.logTrimmed.isEmpty ? "Most used" : "Results")
                } footer: {
                    if let loadError {
                        Text("Showing saved items from the last sync. \(loadError)")
                    }
                }
            }
        }
        .canvasList()
        .searchable(text: $query, prompt: "Search saved items")
        .navigationTitle("Saved")
        .inlineTitle()
        .navigationDestination(item: $picked) { item in
            SavedItemLogStep(item: item, date: date, onDone: onDone)
        }
        .task { await load() }
    }

    private func load() async {
        guard let api = session.api else { return }
        do {
            let list: LibraryList = try await api.get("/library")
            fetched = list.items
                .filter { !$0.archived }
                .sorted { ($0.useCount, $1.name) > ($1.useCount, $0.name) }
            loadError = nil
        } catch {
            if !LifeStore.isCancellation(error) { loadError = error.localizedDescription }
        }
    }
}

/// Second step: servings and meal for the picked item, then Log.
private struct SavedItemLogStep: View {
    let item: LibraryItem
    let date: String?
    let onDone: () -> Void

    @Environment(Session.self) private var session
    @Environment(LifeStore.self) private var life

    @State private var servings: Double = 1
    @State private var meal = LogMeal.suggested()
    @State private var submitter = LogSubmitter()

    private var kind: LifeKind { SavedItemSummary.kind(item) }
    /// Meals only make sense for food and saved meals.
    private var takesMeal: Bool { item.kind != "workout" }

    var body: some View {
        Form {
            Section {
                RowView(symbol: kind.symbol, tint: kind.tint, title: item.name, subtitle: SavedItemSummary.detail(item))
            }

            Section {
                Stepper(value: $servings, in: 0.5...50, step: 0.5) {
                    LabeledContent("Servings") {
                        Text(Fmt.num(servings))
                            .font(Theme.Typo.metric)
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                }
            } header: {
                Text("How much?")
            } footer: {
                if let kcal = SavedItemSummary.calories(item) {
                    Text("About \(Fmt.num((kcal * servings).rounded())) kcal. Servings scale every nutrient.")
                } else if takesMeal {
                    Text("Servings scale every nutrient.")
                }
            }

            if takesMeal {
                Section("Meal") {
                    ChoiceChips(
                        options: LogMeal.all,
                        selection: $meal,
                        tint: LifeKind.food.tint,
                        title: { $0.capitalized },
                        symbol: { LogMeal.symbol($0) }
                    )
                }
            }
        }
        .canvasList()
        .navigationTitle(item.name)
        .inlineTitle()
        .formToolbar(
            confirm: "Log",
            isSaving: submitter.isSaving,
            canSave: true,
            onCancel: nil,
            onConfirm: { log() }
        )
        .logSubmitterAlerts(submitter)
    }

    private func log() {
        let body: JSONBody = [
            "item_id": .string(item.id),
            "servings": servings == 1 ? .null : .number(servings),
            "meal": takesMeal ? .string(meal) : .null,
            "date": life.logDateValue(date),
        ]
        let message = servings == 1 ? "Logged \(item.name)" : "Logged \(item.name) × \(Fmt.num(servings))"
        let kind = self.kind
        submitter.post(session.api, "/logs/saved", body.compact) {
            await life.didChange(date: date)
            life.show(Toast(message: message, symbol: kind.symbol, tint: kind.tint))
            onDone()
        }
    }
}

/// One saved item in the picker: kind badge, name, what it holds and how often it's been used.
struct SavedItemRow: View {
    let item: LibraryItem

    var body: some View {
        let kind = SavedItemSummary.kind(item)
        RowView(symbol: kind.symbol, tint: kind.tint, title: item.name, subtitle: SavedItemSummary.detail(item)) {
            HStack(spacing: Theme.Space.s) {
                if item.useCount > 0 {
                    Text("\(item.useCount)×")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .accessibilityLabel("used \(item.useCount) times")
                }
                Image(systemName: "chevron.right")
                    .font(Theme.Typo.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Short descriptions of a library item's contents.
enum SavedItemSummary {
    static func kind(_ item: LibraryItem) -> LifeKind {
        item.kind == "workout" ? .workout : .food
    }

    /// Calories for one serving of a food or meal, when known.
    static func calories(_ item: LibraryItem) -> Double? {
        switch item.kind {
        case "food":
            return item.data["calories"]?.double
        case "meal":
            let values = (item.data["items"]?.array ?? []).compactMap { $0["calories"]?.double }
            return values.isEmpty ? nil : values.reduce(0, +)
        default:
            return nil
        }
    }

    static func detail(_ item: LibraryItem) -> String {
        switch item.kind {
        case "food":
            var parts: [String] = []
            if let q = item.data["quantity"]?.double {
                parts.append([Fmt.num(q), item.data["unit"]?.string ?? ""].joined(separator: " ").logTrimmed)
            }
            if let kcal = item.data["calories"]?.double { parts.append("\(Fmt.num(kcal)) kcal") }
            return parts.isEmpty ? "Food" : parts.joined(separator: " · ")
        case "meal":
            let items = item.data["items"]?.array ?? []
            let kcal = items.compactMap { $0["calories"]?.double }.reduce(0, +)
            let count = "\(items.count) item\(items.count == 1 ? "" : "s")"
            return kcal > 0 ? "Meal · \(count) · \(Fmt.num(kcal)) kcal" : "Meal · \(count)"
        case "workout":
            var parts: [String] = []
            if let type = item.data["type"]?.string { parts.append(type.capitalized) }
            if let minutes = item.data["duration_min"]?.double { parts.append("\(Fmt.num(minutes)) min") }
            let exercises = item.data["exercises"]?.array?.count ?? 0
            if exercises > 0 { parts.append("\(exercises) exercise\(exercises == 1 ? "" : "s")") }
            return parts.isEmpty ? "Workout" : parts.joined(separator: " · ")
        default:
            return item.kind.capitalized
        }
    }
}
