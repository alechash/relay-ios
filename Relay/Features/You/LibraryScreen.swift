import Foundation
import SwiftUI

/// Saved foods, meals and workout templates (`GET /library`): search, filter by kind, open one to
/// log it or edit it. Agents log these by name or alias too.
struct LibraryScreen: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store

    @State private var items: [LibraryItem] = []
    @State private var loaded = false
    @State private var kind = "all"
    @State private var query = ""
    @State private var showNew = false
    @State private var error: String?

    private static let filters: [(kind: String, title: String)] = [
        ("all", "All"), ("food", "Foods"), ("meal", "Meals"), ("workout", "Workouts"),
    ]

    init() {}

    var body: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Space.s) {
                        ForEach(Self.filters.indices, id: \.self) { i in
                            let filter = Self.filters[i]
                            Chip(title: filter.title, isSelected: kind == filter.kind) {
                                withAnimation(Theme.animation) { kind = filter.kind }
                            }
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if loaded && groups.isEmpty {
                EmptyState(
                    symbol: query.isEmpty ? "books.vertical" : "magnifyingglass",
                    title: query.isEmpty ? "Nothing saved yet" : "No matches",
                    message: query.isEmpty ? "Save foods, meals and workouts to log them in one tap. Agents can save them for you too." : nil,
                    tint: query.isEmpty ? LifeKind.food.tint : .secondary
                )
                .listRowBackground(Color.clear)
            }
            ForEach(groups, id: \.kind) { group in
                Section {
                    ForEach(group.items) { item in
                        NavigationLink {
                            LibraryItemDetail(item: item) { updated in apply(updated) }
                        } label: {
                            LibraryListRow(item: item)
                        }
                        .listRowBackground(Theme.surface)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button {
                                archive(item)
                            } label: {
                                Label("Archive", systemImage: "archivebox")
                            }
                            .tint(Theme.slate)
                        }
                    }
                } header: {
                    Text(LibraryItemInfo.title(group.kind))
                }
            }
        }
        .groupedList()
        .canvasList()
        .overlay {
            if !loaded && items.isEmpty { ProgressView() }
        }
        .navigationTitle("Library")
        .inlineTitle()
        .searchable(text: $query, prompt: "Search names and aliases")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    showNew = true
                } label: {
                    Label("New food", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $showNew) {
            LibraryNewFoodSheet { created in apply(created) }
        }
        .task {
            if items.isEmpty { items = store.liveLibrary }
            await load()
        }
        .refreshable { await load() }
        .errorAlert($error)
    }

    private var groups: [LibraryKindGroup] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = items.filter { item in
            if item.archived { return false }
            if kind != "all" && item.kind != kind { return false }
            return q.isEmpty || LibraryItemInfo.matches(item, q)
        }
        var out: [LibraryKindGroup] = []
        for k in LibraryItemInfo.kinds {
            let list = visible.filter { $0.kind == k }
            if !list.isEmpty { out.append(LibraryKindGroup(kind: k, items: list)) }
        }
        // Kinds a newer server might add.
        let others = visible.filter { !LibraryItemInfo.kinds.contains($0.kind) }
        if !others.isEmpty { out.append(LibraryKindGroup(kind: "other", items: others)) }
        return out
    }

    private func load() async {
        guard let api = session.api else { return }
        do {
            let list: LibraryList = try await api.get("/library")
            items = list.items
        } catch {
            if let message = YouErrors.message(error) { self.error = message }
        }
        loaded = true
    }

    private func apply(_ updated: LibraryItem) {
        store.upsert(updated)
        withAnimation(Theme.animation) {
            if updated.archived {
                items.removeAll { $0.id == updated.id }
            } else if let i = items.firstIndex(where: { $0.id == updated.id }) {
                items[i] = updated
            } else {
                items.insert(updated, at: 0)
            }
        }
    }

    private func archive(_ item: LibraryItem) {
        guard let api = session.api else { return }
        Task {
            do {
                let updated: LibraryItem = try await api.send("PATCH", "/library/\(item.id)", ["archived": true])
                apply(updated)
            } catch {
                if let message = YouErrors.message(error) { self.error = message }
            }
        }
    }
}

struct LibraryKindGroup {
    var kind: String
    var items: [LibraryItem]
}

// MARK: - Row

/// A saved item: kind badge, name, aliases, macro summary and how often it's been used.
struct LibraryListRow: View {
    let item: LibraryItem

    init(item: LibraryItem) {
        self.item = item
    }

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            LibraryItemInfo.badge(item.kind)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(item.name)
                    .font(Theme.Typo.rowTitle)
                    .lineLimit(2)
                if !summary.isEmpty {
                    Text(summary)
                        .font(Theme.Typo.rowSubtitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if !item.aliases.isEmpty {
                    Text("aka " + item.aliases.joined(separator: ", "))
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: Theme.Space.s)
            if item.useCount > 0 {
                Text("\(item.useCount)×")
                    .font(Theme.Typo.metricSmall)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .accessibilityLabel("Used \(item.useCount) times")
            }
        }
        .padding(.vertical, Theme.Space.xs)
        .accessibilityElement(children: .combine)
    }

    private var summary: String { LibraryItemInfo.summary(item) }
}

// MARK: - Reading a library item's free-form data

enum LibraryItemInfo {
    static let kinds = ["food", "meal", "workout"]
    static let meals = ["breakfast", "lunch", "dinner", "snack", "drink", "other"]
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

    static func singular(_ kind: String) -> String {
        switch kind {
        case "food": return "Food"
        case "meal": return "Meal"
        case "workout": return "Workout"
        default: return "Saved item"
        }
    }

    static func lifeKind(_ kind: String) -> LifeKind {
        kind == "workout" ? .workout : .food
    }

    static func symbol(_ kind: String) -> String {
        switch kind {
        case "food": return "carrot.fill"
        case "meal": return LifeKind.food.symbol
        case "workout": return LifeKind.workout.symbol
        default: return "square.stack.fill"
        }
    }

    static func badge(_ kind: String, size: IconBadge.Size = .regular) -> IconBadge {
        IconBadge(symbol(kind), tint: lifeKind(kind).tint, size: size)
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

    /// "1 cup", "100 g": the serving a food's nutrients are for.
    static func serving(_ item: LibraryItem) -> String? {
        let quantity = item.data["quantity"]?.double
        let unit = item.data["unit"]?.string
        var parts: [String] = []
        if let quantity { parts.append(Fmt.num(quantity)) }
        if let unit { parts.append(unit) }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// "420 kcal · 32 g protein · per 1 bowl" / "5 exercises · 45 min · Strength".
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
