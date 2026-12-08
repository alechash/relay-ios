import SwiftUI

/// Saved foods, meals and workout templates (`GET /library`), grouped by kind.
struct LibraryScreen: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store

    @State private var items: [LibraryItem] = []
    @State private var loaded = false
    @State private var kind = "all"
    @State private var query = ""
    @State private var showNew = false
    @State private var error: String?

    init() {}

    var body: some View {
        List {
            Section {
                Picker("Kind", selection: $kind) {
                    Text("All").tag("all")
                    Text("Foods").tag("food")
                    Text("Meals").tag("meal")
                    Text("Workouts").tag("workout")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if loaded && groups.isEmpty {
                EmptyHint(
                    title: query.isEmpty ? "Nothing saved yet" : "No matches",
                    systemImage: query.isEmpty ? "books.vertical" : "magnifyingglass",
                    message: query.isEmpty ? "Save foods, meals and workouts to log them in one tap." : nil
                )
            }
            ForEach(groups, id: \.kind) { group in
                Section(InsightsLibraryInfo.title(group.kind)) {
                    ForEach(group.items) { item in
                        NavigationLink {
                            InsightsLibraryDetail(item: item) { updated in apply(updated) }
                        } label: {
                            InsightsLibraryRow(item: item)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button {
                                archive(item)
                            } label: {
                                Label("Archive", systemImage: "archivebox")
                            }
                            .tint(.orange)
                        }
                    }
                }
            }
        }
        .overlay {
            if !loaded && items.isEmpty { ProgressView() }
        }
        .navigationTitle("Library")
        .searchable(text: $query, prompt: "Search names and aliases")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showNew = true
                } label: {
                    Label("New food", systemImage: "plus")
                }
                .accessibilityLabel("New food")
            }
        }
        .sheet(isPresented: $showNew) {
            InsightsLibraryNewFood { created in apply(created) }
        }
        .task {
            if items.isEmpty { items = store.liveLibrary }
            await load()
        }
        .refreshable { await load() }
        .errorAlert($error)
    }

    private var groups: [InsightsLibraryGroup] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = items.filter { item in
            if item.archived { return false }
            if kind != "all" && item.kind != kind { return false }
            return q.isEmpty || InsightsLibraryInfo.matches(item, q)
        }
        var out: [InsightsLibraryGroup] = []
        for k in InsightsLibraryInfo.kinds {
            let list = visible.filter { $0.kind == k }
            if !list.isEmpty { out.append(InsightsLibraryGroup(kind: k, items: list)) }
        }
        // Kinds a newer server might add.
        let others = visible.filter { !InsightsLibraryInfo.kinds.contains($0.kind) }
        if !others.isEmpty { out.append(InsightsLibraryGroup(kind: "other", items: others)) }
        return out
    }

    private func load() async {
        guard let api = session.api else { return }
        do {
            let list: LibraryList = try await api.get("/library")
            items = list.items
        } catch {
            if let message = InsightsErrors.message(error) { self.error = message }
        }
        loaded = true
    }

    private func apply(_ updated: LibraryItem) {
        store.upsert(updated)
        if updated.archived {
            items.removeAll { $0.id == updated.id }
        } else if let i = items.firstIndex(where: { $0.id == updated.id }) {
            items[i] = updated
        } else {
            items.insert(updated, at: 0)
        }
    }

    private func archive(_ item: LibraryItem) {
        guard let api = session.api else { return }
        Task {
            do {
                let updated: LibraryItem = try await api.send("PATCH", "/library/\(item.id)", ["archived": true])
                apply(updated)
            } catch {
                if let message = InsightsErrors.message(error) { self.error = message }
            }
        }
    }
}

struct InsightsLibraryGroup {
    var kind: String
    var items: [LibraryItem]
}

// MARK: - Row

struct InsightsLibraryRow: View {
    let item: LibraryItem

    init(item: LibraryItem) {
        self.item = item
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: InsightsLibraryInfo.symbol(item.kind))
                .foregroundStyle(.secondary)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.body.weight(.medium))
                if !item.aliases.isEmpty {
                    Text(item.aliases.joined(separator: ", "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if !summary.isEmpty {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if item.useCount > 0 {
                Text("\(item.useCount)×")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Used \(item.useCount) times")
            }
        }
        .padding(.vertical, 2)
    }

    private var summary: String { InsightsLibraryInfo.summary(item) }
}

// MARK: - Reading a library item's free-form data

enum InsightsLibraryInfo {
    static let kinds = ["food", "meal", "workout"]
    /// Nutrients shown in detail views, in order.
    static let nutrientKeys = ["calories", "protein_g", "carbs_g", "fat_g", "fiber_g", "sugar_g", "saturated_fat_g", "sodium_mg", "cholesterol_mg", "potassium_mg"]

    static func title(_ kind: String) -> String {
        switch kind {
        case "food": return "Foods"
        case "meal": return "Meals"
        case "workout": return "Workouts"
        default: return "Other"
        }
    }

    static func symbol(_ kind: String) -> String {
        switch kind {
        case "food": return "carrot"
        case "meal": return "fork.knife"
        case "workout": return "figure.strengthtraining.traditional"
        default: return "square.stack"
        }
    }

    static func nutrientName(_ key: String) -> String {
        switch key {
        case "saturated_fat_g": return "Saturated fat"
        case "cholesterol_mg": return "Cholesterol"
        case "potassium_mg": return "Potassium"
        default: return Fmt.nutrient(key)
        }
    }

    static func matches(_ item: LibraryItem, _ q: String) -> Bool {
        if item.name.localizedCaseInsensitiveContains(q) { return true }
        return item.aliases.contains { $0.localizedCaseInsensitiveContains(q) }
    }

    /// A nutrient per serving: top-level (food), `totals`, or summed over `items` (meal).
    static func nutrient(_ item: LibraryItem, _ key: String) -> Double? {
        if let v = item.data[key]?.double { return v }
        if let totals = item.data["totals"], let v = totals[key]?.double { return v }
        let parts = item.data["items"]?.array ?? []
        let values = parts.compactMap { part in part[key]?.double }
        if values.isEmpty { return nil }
        return values.reduce(0, +)
    }

    static func exercises(_ item: LibraryItem) -> [JSONValue] {
        item.data["exercises"]?.array ?? []
    }

    static func mealItems(_ item: LibraryItem) -> [JSONValue] {
        item.data["items"]?.array ?? []
    }

    /// "1 cup", "100 g" — the serving a food's nutrients are for.
    static func serving(_ item: LibraryItem) -> String? {
        let quantity = item.data["quantity"]?.double
        let unit = item.data["unit"]?.string
        var parts: [String] = []
        if let quantity { parts.append(Fmt.num(quantity)) }
        if let unit { parts.append(unit) }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    static func summary(_ item: LibraryItem) -> String {
        var parts: [String] = []
        if item.kind == "workout" {
            let n = exercises(item).count
            if n > 0 { parts.append("\(n) exercise\(n == 1 ? "" : "s")") }
            if let d = item.data["duration_min"]?.double { parts.append("\(Fmt.num(d)) min") }
            if let t = item.data["type"]?.string { parts.append(t.capitalized) }
            return parts.joined(separator: " · ")
        }
        if let c = nutrient(item, "calories") { parts.append("\(Int(c.rounded())) kcal") }
        if let p = nutrient(item, "protein_g") { parts.append("\(Fmt.num(p)) g protein") }
        if item.kind == "meal" {
            let n = mealItems(item).count
            if n > 0 { parts.append("\(n) item\(n == 1 ? "" : "s")") }
        } else if let s = serving(item) {
            parts.append("per \(s)")
        }
        return parts.joined(separator: " · ")
    }
}
