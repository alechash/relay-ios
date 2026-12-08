import SwiftUI

/// One saved item: log it (`POST /logs/saved`), see what's in it, rename / aliases / notes
/// (`PATCH /library/{id}`), archive.
struct InsightsLibraryDetail: View {
    let onChange: (LibraryItem) -> Void

    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var item: LibraryItem
    @State private var name: String
    @State private var aliasesText: String
    @State private var notes: String
    @State private var servings = 1.0
    @State private var meal = ""
    @State private var logging = false
    @State private var saving = false
    @State private var loggedCount = 0
    @State private var askDuplicate = false
    @State private var confirmArchive = false
    @State private var error: String?

    private static let meals = ["", "breakfast", "lunch", "dinner", "snack", "drink", "other"]

    init(item: LibraryItem, onChange: @escaping (LibraryItem) -> Void) {
        self.onChange = onChange
        _item = State(initialValue: item)
        _name = State(initialValue: item.name)
        _aliasesText = State(initialValue: item.aliases.joined(separator: ", "))
        _notes = State(initialValue: item.notes)
    }

    var body: some View {
        Form {
            logSection
            contentsSection
            detailsSection
            Section {
                Button(role: .destructive) {
                    confirmArchive = true
                } label: {
                    Label("Archive", systemImage: "archivebox")
                }
            } footer: {
                Text(usageText)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(item.name)
        .inlineTitle()
        .confirmationDialog("Archive \(item.name)?", isPresented: $confirmArchive, titleVisibility: .visible) {
            Button("Archive", role: .destructive) { archive() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It disappears from the library; past log entries stay.")
        }
        .alert("Logged recently", isPresented: $askDuplicate) {
            Button("Log again") { logIt(allowDuplicate: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("An identical entry was logged in the last few minutes. Log it again anyway?")
        }
        .errorAlert($error)
    }

    // MARK: - Sections

    private var logSection: some View {
        Section {
            if item.kind != "workout" {
                Stepper(value: $servings, in: 0.5...20, step: 0.5) {
                    Text("Servings: \(Fmt.num(servings))")
                }
                Picker("Meal", selection: $meal) {
                    ForEach(Self.meals, id: \.self) { m in
                        Text(m.isEmpty ? "As saved" : m.capitalized).tag(m)
                    }
                }
            }
            Button {
                logIt(allowDuplicate: false)
            } label: {
                HStack {
                    Label("Log it", systemImage: "plus.circle.fill")
                    Spacer()
                    if logging {
                        ProgressView()
                    } else if loggedCount > 0 {
                        Label("Logged", systemImage: "checkmark")
                            .foregroundStyle(.green)
                            .font(.subheadline)
                    }
                }
            }
            .disabled(logging)
        } header: {
            Text("Log")
        }
    }

    @ViewBuilder private var contentsSection: some View {
        if item.kind == "workout" {
            InsightsLibraryWorkoutContents(item: item)
        } else if item.kind == "meal" {
            InsightsLibraryMealContents(item: item)
        } else {
            InsightsLibraryFoodContents(item: item)
        }
    }

    private var detailsSection: some View {
        Section {
            TextField("Name", text: $name)
            TextField("Aliases, comma separated", text: $aliasesText)
            TextField("Notes", text: $notes, axis: .vertical)
                .lineLimit(1...6)
            Button {
                saveDetails()
            } label: {
                HStack {
                    Text("Save changes")
                    Spacer()
                    if saving { ProgressView() }
                }
            }
            .disabled(!detailsChanged || saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: {
            Text("Details")
        } footer: {
            Text("Aliases let you and your agents log it by other names, like “usual breakfast”.")
        }
    }

    private var usageText: String {
        var text = "Used \(item.useCount) time" + (item.useCount == 1 ? "" : "s")
        if let last = item.lastUsedAt {
            text += ", last " + RelayDate.relative(last)
        }
        return text + "."
    }

    private var aliases: [String] {
        aliasesText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    private var detailsChanged: Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines) != item.name || aliases != item.aliases || notes != item.notes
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
        Task {
            defer { logging = false }
            do {
                let _: Ignored = try await api.send("POST", "/logs/saved", body)
                loggedCount += 1
                var updated = item
                updated.useCount += 1
                updated.lastUsedAt = RelayDate.timestamp(Date())
                item = updated
                onChange(updated)
            } catch let e as RelayError where e.api?.isConflict == true && !allowDuplicate {
                askDuplicate = true
            } catch {
                if let message = InsightsErrors.message(error) { self.error = message }
            }
        }
    }

    private func saveDetails() {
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
                item = updated
                name = updated.name
                aliasesText = updated.aliases.joined(separator: ", ")
                notes = updated.notes
                onChange(updated)
            } catch {
                if let message = InsightsErrors.message(error) { self.error = message }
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
                if let message = InsightsErrors.message(error) { self.error = message }
            }
        }
    }
}

// MARK: - Contents per kind

struct InsightsLibraryFoodContents: View {
    let item: LibraryItem

    var body: some View {
        Section {
            if let serving = InsightsLibraryInfo.serving(item) {
                LabeledContent("Serving", value: serving)
            }
            ForEach(presentKeys, id: \.self) { key in
                LabeledContent(InsightsLibraryInfo.nutrientName(key), value: amount(key))
            }
            if presentKeys.isEmpty {
                Text("No nutrients saved.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Per serving")
        }
    }

    private var presentKeys: [String] {
        InsightsLibraryInfo.nutrientKeys.filter { InsightsLibraryInfo.nutrient(item, $0) != nil }
    }

    private func amount(_ key: String) -> String {
        guard let v = InsightsLibraryInfo.nutrient(item, key) else { return "" }
        return Fmt.amount(v, key: key)
    }
}

struct InsightsLibraryMealContents: View {
    let item: LibraryItem

    var body: some View {
        Section {
            ForEach(rows.indices, id: \.self) { i in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(rows[i].name)
                        if !rows[i].detail.isEmpty {
                            Text(rows[i].detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if let kcal = rows[i].calories {
                        Text("\(Int(kcal.rounded())) kcal")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let total = InsightsLibraryInfo.nutrient(item, "calories") {
                LabeledContent("Total", value: "\(Int(total.rounded())) kcal")
            }
            if let protein = InsightsLibraryInfo.nutrient(item, "protein_g") {
                LabeledContent("Protein", value: "\(Fmt.num(protein)) g")
            }
        } header: {
            Text(headerText)
        }
    }

    private var headerText: String {
        if let meal = item.data["meal"]?.string { return "Items · " + meal.capitalized }
        return "Items"
    }

    private var rows: [InsightsMealItemRow] {
        InsightsLibraryInfo.mealItems(item).map { (v: JSONValue) -> InsightsMealItemRow in
            var detail: [String] = []
            var quantity: [String] = []
            if let q = v["quantity"]?.double { quantity.append(Fmt.num(q)) }
            if let u = v["unit"]?.string { quantity.append(u) }
            if !quantity.isEmpty { detail.append(quantity.joined(separator: " ")) }
            if let p = v["protein_g"]?.double { detail.append("\(Fmt.num(p)) g protein") }
            return InsightsMealItemRow(name: v["name"]?.string ?? "Item", detail: detail.joined(separator: " · "), calories: v["calories"]?.double)
        }
    }
}

struct InsightsMealItemRow {
    var name: String
    var detail: String
    var calories: Double?
}

struct InsightsLibraryWorkoutContents: View {
    let item: LibraryItem

    var body: some View {
        Section {
            if let t = item.data["type"]?.string {
                LabeledContent("Type", value: t.capitalized)
            }
            if let d = item.data["duration_min"]?.double {
                LabeledContent("Duration", value: "\(Fmt.num(d)) min")
            }
            ForEach(rows.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 2) {
                    Text(rows[i].name)
                    if !rows[i].detail.isEmpty {
                        Text(rows[i].detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if rows.isEmpty {
                Text("No exercises saved.").foregroundStyle(.secondary)
            }
        } header: {
            Text("Exercises")
        }
    }

    private var rows: [InsightsMealItemRow] {
        InsightsLibraryInfo.exercises(item).map { (e: JSONValue) -> InsightsMealItemRow in
            let sets = e["sets"]?.array ?? []
            var parts: [String] = []
            if !sets.isEmpty { parts.append("\(sets.count) set\(sets.count == 1 ? "" : "s")") }
            let reps = sets.compactMap { s in s["reps"]?.int }
            if !reps.isEmpty {
                parts.append(reps.map { String($0) }.joined(separator: "/") + " reps")
            }
            return InsightsMealItemRow(name: e["name"]?.string ?? "Exercise", detail: parts.joined(separator: " · "), calories: nil)
        }
    }
}
