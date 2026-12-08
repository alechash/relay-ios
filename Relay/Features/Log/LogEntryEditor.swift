import SwiftUI

/// Edits one life-log entry: title, notes and time for every kind, plus the meal and items of a
/// food entry, a water amount, or a metric value. Sends only what changed, with
/// `expected_version`; a 409 means it changed elsewhere, so the day is reloaded.
struct LogEntryEditor: View {
    let entry: LogEntry
    let onChanged: () -> Void

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var notes: String
    @State private var occurred: Date
    @State private var meal: String
    @State private var items: [LogFoodItemDraft]
    @State private var waterMl: Double?
    @State private var metricValue: Double?

    @State private var isSaving = false
    @State private var error: String?
    @State private var conflictMessage: String?
    @State private var confirmingDelete = false

    private let originalTime: Date?
    private let originalItems: [LogFoodItemDraft]

    /// Nutrient keys a food entry may carry at the top level (explicit totals that override item sums).
    private static let nutrientKeys = [
        "calories", "protein_g", "carbs_g", "fat_g", "fiber_g", "sugar_g",
        "saturated_fat_g", "sodium_mg", "cholesterol_mg", "potassium_mg",
    ]

    init(entry: LogEntry, onChanged: @escaping () -> Void) {
        self.entry = entry
        self.onChanged = onChanged
        let time = RelayDate.parse(entry.occurredAt)
        let drafts = (entry.data["items"]?.array ?? []).compactMap { $0.object }.map { LogFoodItemDraft(raw: $0) }
        originalTime = time
        originalItems = drafts
        _title = State(initialValue: entry.title)
        _notes = State(initialValue: entry.notes)
        _occurred = State(initialValue: time ?? Date())
        _meal = State(initialValue: entry.meal ?? "")
        _items = State(initialValue: drafts)
        _waterMl = State(initialValue: entry.waterMl)
        _metricValue = State(initialValue: entry.metricValue)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $title)
                    DatePicker("Time", selection: $occurred, displayedComponents: [.date, .hourAndMinute])
                }
                kindFields
                Section("Notes") {
                    TextEditor(text: $notes)
                        .frame(minHeight: 80)
                        .accessibilityLabel("Notes")
                }
                Section {
                    Button("Delete Entry", role: .destructive) { confirmingDelete = true }
                }
            }
            .navigationTitle("Edit \(entry.kind.capitalized)")
            .inlineTitle()
            .logSheetToolbar(
                confirm: "Save",
                isSaving: isSaving,
                canSave: canSave,
                onCancel: { dismiss() },
                onConfirm: { save() }
            )
            .errorAlert($error)
            .alert(
                "Changed Elsewhere",
                isPresented: Binding(get: { conflictMessage != nil }, set: { if !$0 { conflictMessage = nil } })
            ) {
                Button("OK") {
                    onChanged()
                    dismiss()
                }
            } message: {
                Text(conflictMessage ?? "")
            }
            .confirmationDialog("Delete this entry?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { delete() }
            }
        }
    }

    @ViewBuilder
    private var kindFields: some View {
        switch entry.kind {
        case "food":
            Section {
                Picker("Meal", selection: $meal) {
                    Text("None").tag("")
                    ForEach(LogMeal.all, id: \.self) { m in
                        Text(m.capitalized).tag(m)
                    }
                }
            }
            ForEach($items) { $item in
                Section {
                    LogFoodItemFields(item: $item)
                    Button("Remove Item", role: .destructive) {
                        items.removeAll { $0.id == item.id }
                    }
                }
            }
            Section {
                Button {
                    items.append(LogFoodItemDraft())
                } label: {
                    Label("Add Item", systemImage: "plus")
                }
            } footer: {
                Text("Totals are recalculated by the server from the items.")
            }
        case "water":
            Section {
                LogNumberField(title: "Amount", unit: "ml", value: $waterMl)
            }
        case "metric":
            Section {
                LabeledContent("Metric", value: Fmt.nutrient(entry.metricName ?? "metric"))
                LogNumberField(title: "Value", unit: entry.metricUnit ?? "", value: $metricValue)
            }
        default:
            if !entry.subtitle.isEmpty {
                Section {
                    Text(entry.subtitle).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Building the PATCH

    private var namedItems: [LogFoodItemDraft] { items.filter { !$0.isBlank } }

    /// The new `data`, or nil when the kind-specific fields are unchanged (or invalid).
    private func changedData() -> JSONValue? {
        switch entry.kind {
        case "food":
            guard items != originalItems || meal != (entry.meal ?? "") else { return nil }
            let kept = namedItems
            guard !kept.isEmpty else { return nil }
            var data = entry.data
            data.removeValue(forKey: "totals")
            let itemJSON = kept.map { $0.json }
            data["items"] = .array(itemJSON)
            // An explicit top-level nutrient overrides the item sum; drop it where items now carry it.
            for key in Self.nutrientKeys where itemJSON.contains(where: { $0.object?.keys.contains(key) == true }) {
                data.removeValue(forKey: key)
            }
            if meal.isEmpty { data.removeValue(forKey: "meal") } else { data["meal"] = .string(meal) }
            return .object(data)
        case "water":
            guard let waterMl, waterMl > 0, waterMl != entry.waterMl else { return nil }
            return .object(["amount_ml": .number(waterMl)])
        case "metric":
            guard let metricValue, metricValue != entry.metricValue else { return nil }
            var data = entry.data
            data["value"] = .number(metricValue)
            return .object(data)
        default:
            return nil
        }
    }

    private func patchBody() -> JSONBody {
        var body: JSONBody = ["expected_version": .number(Double(entry.version))]
        let t = title.logTrimmed
        if !t.isEmpty, t != entry.title { body["title"] = .string(t) }
        if notes != entry.notes { body["notes"] = .string(notes) }
        if let originalTime, abs(occurred.timeIntervalSince(originalTime)) >= 1 {
            body["occurred_at"] = .string(RelayDate.timestamp(occurred))
        }
        if let data = changedData() { body["data"] = data }
        return body
    }

    private var canSave: Bool { !isSaving && patchBody().count > 1 }

    // MARK: Writes

    private func save() {
        guard let api = session.api else { return }
        let body = patchBody()
        guard body.count > 1 else { dismiss(); return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let _: LogEntry = try await api.send("PATCH", "/logs/\(entry.id)", body)
                onChanged()
                dismiss()
            } catch let failure as RelayError where failure.api?.isConflict == true {
                let reason = failure.api?.message ?? ""
                conflictMessage = "This entry was changed somewhere else, so your edit wasn't saved. The day will reload with the latest version.\n\n\(reason)"
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func delete() {
        guard let api = session.api else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let _: LogEntry = try await api.send("DELETE", "/logs/\(entry.id)")
                onChanged()
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
