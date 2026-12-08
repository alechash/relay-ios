import Foundation
import SwiftUI

/// One saved item: log it (`POST /logs/saved`), see what's in it, edit name / aliases / notes
/// (`PATCH /library/{id}`), archive.
struct LibraryItemDetail: View {
    let onChange: (LibraryItem) -> Void

    @Environment(Session.self) private var session
    @Environment(LifeStore.self) private var life
    @Environment(\.dismiss) private var dismiss

    @State private var item: LibraryItem
    @State private var servings = 1.0
    @State private var meal = ""
    @State private var logging = false
    @State private var loggedCount = 0
    @State private var askDuplicate = false
    @State private var confirmArchive = false
    @State private var showEdit = false
    @State private var error: String?

    init(item: LibraryItem, onChange: @escaping (LibraryItem) -> Void) {
        self.onChange = onChange
        _item = State(initialValue: item)
    }

    var body: some View {
        ScreenScroll {
            header
            logCard
            ScreenSection(title: contentsTitle) {
                contents
            }
            if !item.notes.isEmpty {
                ScreenSection(title: "Notes") {
                    Text(item.notes)
                        .font(Theme.Typo.rowSubtitle)
                        .fixedSize(horizontal: false, vertical: true)
                        .surfaceCard()
                }
            }
            Button(role: .destructive) {
                confirmArchive = true
            } label: {
                Label("Archive", systemImage: "archivebox")
            }
            .buttonStyle(.relaySecondary(Theme.danger, fullWidth: true))
        }
        .navigationTitle(item.name)
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { showEdit = true }
            }
        }
        .sheet(isPresented: $showEdit) {
            LibraryItemEditSheet(item: item) { updated in
                item = updated
                onChange(updated)
            }
        }
        .confirmationDialog("Archive \(item.name)?", isPresented: $confirmArchive, titleVisibility: .visible) {
            Button("Archive", role: .destructive) { archive() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It disappears from the library and agents can no longer log it by name; past log entries stay.")
        }
        .alert("Logged recently", isPresented: $askDuplicate) {
            Button("Log anyway") { logIt(allowDuplicate: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("An identical entry was logged in the last few minutes. Log it again anyway?")
        }
        .sensoryFeedback(.success, trigger: loggedCount)
        .errorAlert($error)
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            LibraryItemInfo.badge(item.kind, size: .large)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Eyebrow(text: LibraryItemInfo.singular(item.kind), tint: LibraryItemInfo.lifeKind(item.kind).tint)
                Text(item.name)
                    .font(Theme.Typo.sectionTitle)
                    .fixedSize(horizontal: false, vertical: true)
                let summary = LibraryItemInfo.summary(item)
                if !summary.isEmpty {
                    Text(summary)
                        .font(Theme.Typo.rowSubtitle)
                        .foregroundStyle(.secondary)
                }
                if !item.aliases.isEmpty {
                    Text("Also logged as " + item.aliases.map { "“\($0)”" }.joined(separator: ", "))
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                }
                Text(usageText)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .surfaceCard()
    }

    private var usageText: String {
        var text = "Used \(item.useCount) time" + (item.useCount == 1 ? "" : "s")
        if let last = item.lastUsedAt {
            text += ", last " + RelayDate.relative(last)
        }
        return text
    }

    // MARK: - Log

    private var logCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if item.kind != "workout" {
                Stepper(value: $servings, in: 0.5...20, step: 0.5) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
                        Text("Servings")
                            .font(Theme.Typo.rowTitle)
                        Spacer(minLength: Theme.Space.s)
                        Text(Fmt.num(servings))
                            .font(Theme.Typo.metric)
                            .monospacedDigit()
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Space.s) {
                        Chip(title: "As saved", tint: LifeKind.food.tint, isSelected: meal.isEmpty) { meal = "" }
                        ForEach(LibraryItemInfo.meals, id: \.self) { m in
                            Chip(title: m.capitalized, tint: LifeKind.food.tint, isSelected: meal == m) { meal = m }
                        }
                    }
                }
            }
            Button {
                logIt(allowDuplicate: false)
            } label: {
                HStack(spacing: Theme.Space.s) {
                    if logging {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: loggedCount > 0 ? "checkmark" : "plus")
                    }
                    Text(loggedCount > 0 ? "Logged · log again" : "Log it")
                }
            }
            .buttonStyle(.relayPrimary(LibraryItemInfo.lifeKind(item.kind).tint))
            .disabled(logging)
        }
        .surfaceCard()
    }

    // MARK: - Contents

    private var contentsTitle: String {
        switch item.kind {
        case "workout": return "Exercises"
        case "meal": return item.data["meal"]?.string.map { "Items · " + $0.capitalized } ?? "Items"
        default: return "Per serving"
        }
    }

    @ViewBuilder private var contents: some View {
        if item.kind == "workout" {
            LibraryWorkoutContents(item: item)
        } else if item.kind == "meal" {
            LibraryMealContents(item: item)
        } else {
            LibraryFoodContents(item: item)
        }
    }

    // MARK: - Actions

    private func logIt(allowDuplicate: Bool) {
        guard let api = session.api else { return }
        var body: JSONBody = ["item_id": .string(item.id)]
        if item.kind != "workout" {
            if servings != 1 { body["servings"] = JSONValue.number(servings) }
            if !meal.isEmpty { body["meal"] = JSONValue.string(meal) }
        }
        if allowDuplicate { body["allow_duplicate"] = JSONValue.bool(true) }
        logging = true
        let lifeStore = life
        let kind = LibraryItemInfo.lifeKind(item.kind)
        Task {
            defer { logging = false }
            do {
                let entry: LogEntry = try await api.send("POST", "/logs/saved", body)
                loggedCount += 1
                var updated = item
                updated.useCount += 1
                updated.lastUsedAt = RelayDate.timestamp(Date())
                item = updated
                onChange(updated)
                lifeStore.show(Toast(message: "Logged \(entry.title)", symbol: kind.symbol, tint: kind.tint) {
                    await lifeStore.delete(entry, toast: false)
                })
                await lifeStore.didChange(date: entry.date)
            } catch let e as RelayError where e.api?.isConflict == true && !allowDuplicate {
                askDuplicate = true
            } catch {
                if let message = YouErrors.message(error) { self.error = message }
            }
        }
    }

    private func archive() {
        guard let api = session.api else { return }
        Task {
            do {
                let updated: LibraryItem = try await api.send("PATCH", "/library/\(item.id)", ["archived": true])
                dismiss()
                onChange(updated)
            } catch {
                if let message = YouErrors.message(error) { self.error = message }
            }
        }
    }
}

// MARK: - Contents per kind

/// "Calories ········ 420 kcal" inside a contents card.
struct LibraryFactRow: View {
    let title: String
    let value: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(title)
                    .font(Theme.Typo.rowTitle)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: Theme.Space.s)
            Text(value)
                .font(Theme.Typo.rowSubtitle)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Rows separated by hairlines, in one card.
struct LibraryFactList: View {
    let rows: [LibraryFact]
    var empty: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if rows.isEmpty {
                Text(empty)
                    .font(Theme.Typo.rowSubtitle)
                    .foregroundStyle(.secondary)
            }
            ForEach(rows) { row in
                if row.id != rows.first?.id { Divider() }
                LibraryFactRow(title: row.title, value: row.value, detail: row.detail)
            }
        }
        .surfaceCard()
    }
}

struct LibraryFact: Identifiable {
    var id: Int
    var title: String
    var value: String
    var detail: String = ""
}

struct LibraryFoodContents: View {
    let item: LibraryItem

    var body: some View {
        LibraryFactList(rows: rows, empty: "No nutrients saved.")
    }

    private var rows: [LibraryFact] {
        var out: [LibraryFact] = []
        if let serving = LibraryItemInfo.serving(item) {
            out.append(LibraryFact(id: out.count, title: "Serving", value: serving))
        }
        for key in LibraryItemInfo.nutrientKeys {
            guard let v = LibraryItemInfo.nutrient(item, key) else { continue }
            out.append(LibraryFact(id: out.count, title: LibraryItemInfo.nutrientName(key), value: Fmt.amount(v, key: key)))
        }
        return out
    }
}

struct LibraryMealContents: View {
    let item: LibraryItem

    var body: some View {
        LibraryFactList(rows: rows, empty: "No items saved.")
    }

    private var rows: [LibraryFact] {
        var out: [LibraryFact] = LibraryItemInfo.mealItems(item).enumerated().map { pair -> LibraryFact in
            let i = pair.offset
            let v = pair.element
            var detail: [String] = []
            var quantity: [String] = []
            if let q = v["quantity"]?.double { quantity.append(Fmt.num(q)) }
            if let u = v["unit"]?.string { quantity.append(u) }
            if !quantity.isEmpty { detail.append(quantity.joined(separator: " ")) }
            if let p = v["protein_g"]?.double { detail.append("\(Fmt.num(p)) g protein") }
            let kcal = v["calories"]?.double.map { "\(Int($0.rounded())) kcal" } ?? ""
            return LibraryFact(id: i, title: v["name"]?.string ?? "Item", value: kcal, detail: detail.joined(separator: " · "))
        }
        if let total = LibraryItemInfo.nutrient(item, "calories") {
            out.append(LibraryFact(id: out.count, title: "Total", value: "\(Int(total.rounded())) kcal"))
        }
        if let protein = LibraryItemInfo.nutrient(item, "protein_g") {
            out.append(LibraryFact(id: out.count, title: "Protein", value: "\(Fmt.num(protein)) g"))
        }
        return out
    }
}

struct LibraryWorkoutContents: View {
    let item: LibraryItem

    var body: some View {
        LibraryFactList(rows: rows, empty: "No exercises saved.")
    }

    private var rows: [LibraryFact] {
        var out: [LibraryFact] = []
        if let t = item.data["type"]?.string {
            out.append(LibraryFact(id: out.count, title: "Type", value: t.capitalized))
        }
        if let d = item.data["duration_min"]?.double {
            out.append(LibraryFact(id: out.count, title: "Duration", value: "\(Fmt.num(d)) min"))
        }
        for e in LibraryItemInfo.exercises(item) {
            let sets = e["sets"]?.array ?? []
            var parts: [String] = []
            let reps = sets.compactMap { s in s["reps"]?.int }
            if !reps.isEmpty {
                parts.append(reps.map { String($0) }.joined(separator: "/") + " reps")
            }
            let setsText = sets.isEmpty ? "" : "\(sets.count) set\(sets.count == 1 ? "" : "s")"
            out.append(LibraryFact(id: out.count, title: e["name"]?.string ?? "Exercise", value: setsText, detail: parts.joined(separator: " · ")))
        }
        return out
    }
}

// MARK: - Edit

/// Rename, aliases and notes (`PATCH /library/{id}`).
struct LibraryItemEditSheet: View {
    let item: LibraryItem
    let onSaved: (LibraryItem) -> Void

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var aliasesText: String
    @State private var notes: String
    @State private var saving = false
    @State private var error: String?

    init(item: LibraryItem, onSaved: @escaping (LibraryItem) -> Void) {
        self.item = item
        self.onSaved = onSaved
        _name = State(initialValue: item.name)
        _aliasesText = State(initialValue: item.aliases.joined(separator: ", "))
        _notes = State(initialValue: item.notes)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Aliases, comma separated", text: $aliasesText)
                } footer: {
                    Text("Aliases let you and your agents log it by other names, like “usual breakfast”.")
                }
                .listRowBackground(Theme.surface)
                Section("Notes") {
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(1...6)
                }
                .listRowBackground(Theme.surface)
            }
            .formStyle(.grouped)
            .canvasList()
            .navigationTitle("Edit \(LibraryItemInfo.singular(item.kind).lowercased())")
            .inlineTitle()
            .formToolbar(confirm: "Save", isSaving: saving, canSave: canSave, onCancel: { dismiss() }, onConfirm: save)
            .errorAlert($error)
        }
    }

    private var aliases: [String] {
        aliasesText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    private var canSave: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return false }
        return trimmed != item.name || aliases != item.aliases || notes != item.notes
    }

    private func save() {
        guard let api = session.api else { return }
        let body: JSONBody = [
            "name": .string(name.trimmingCharacters(in: .whitespacesAndNewlines)),
            "aliases": JSONValue(aliases),
            "notes": .string(notes),
        ]
        saving = true
        Task {
            defer { saving = false }
            do {
                let updated: LibraryItem = try await api.send("PATCH", "/library/\(item.id)", body)
                onSaved(updated)
                dismiss()
            } catch {
                if let message = YouErrors.message(error) { self.error = message }
            }
        }
    }
}
