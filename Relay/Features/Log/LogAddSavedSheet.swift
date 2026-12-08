import SwiftUI

/// Log a saved food, meal or workout from the library. Shows the synced cache straight away and
/// refreshes it from `GET /library`.
struct LogAddSavedSheet: View {
    let context: LogAddContext

    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var fetched: [LibraryItem]?
    @State private var query = ""
    @State private var servings: Double = 1
    @State private var loadError: String?
    @State private var submitter = LogSubmitter()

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
        NavigationStack {
            List {
                Section {
                    Stepper(value: $servings, in: 0.5...20, step: 0.5) {
                        LabeledContent("Servings", value: Fmt.num(servings))
                    }
                } footer: {
                    Text("Servings scale every nutrient. Tap an item to log it.")
                }
                Section {
                    if filtered.isEmpty {
                        Text(all.isEmpty ? "Nothing saved yet. Save foods, meals and workouts from the Library." : "No matches.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(filtered) { item in
                        Button { log(item) } label: {
                            LogLibraryRow(item: item)
                        }
                        .buttonStyle(.plain)
                        .disabled(submitter.isSaving)
                    }
                } footer: {
                    if let loadError {
                        Text("Showing saved items from the last sync. \(loadError)")
                    }
                }
            }
            .searchable(text: $query, prompt: "Search saved items")
            .navigationTitle("Log Saved Item")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if submitter.isSaving { ProgressView() }
                }
            }
            .task { await load() }
        }
        .modifier(LogSubmitterAlerts(submitter: submitter))
    }

    private func load() async {
        guard let api = session.api else { return }
        do {
            let list: LibraryList = try await api.get("/library")
            fetched = list.items.filter { !$0.archived }
            loadError = nil
        } catch {
            if !Task.isCancelled { loadError = error.localizedDescription }
        }
    }

    private func log(_ item: LibraryItem) {
        let body: JSONBody = [
            "item_id": .string(item.id),
            "servings": servings == 1 ? .null : .number(servings),
            "date": context.dateValue,
        ]
        submitter.post(session.api, "/logs/saved", body.compact) {
            context.onLogged()
            dismiss()
        }
    }
}

/// One saved item: kind icon, name, and a short description of what it holds.
struct LogLibraryRow: View {
    let item: LibraryItem

    private var detail: String {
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
            return kcal > 0 ? "\(count) · \(Fmt.num(kcal)) kcal" : count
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

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.kind == "workout" ? LogKind.symbol("workout") : LogKind.symbol("food"))
                .foregroundStyle(.tint)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
