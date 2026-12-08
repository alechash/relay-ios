import Foundation
import SwiftUI

/// Save a food to the library (`POST /library` with kind "food"; nutrients are per serving).
struct LibraryNewFoodSheet: View {
    let onCreated: (LibraryItem) -> Void

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var calories = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var quantity = "1"
    @State private var unit = "serving"
    @State private var aliasesText = ""
    @State private var notes = ""
    @State private var saving = false
    @State private var error: String?

    init(onCreated: @escaping (LibraryItem) -> Void) {
        self.onCreated = onCreated
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Aliases, comma separated", text: $aliasesText)
                } footer: {
                    Text("Aliases let you and your agents log it by other names.")
                }
                .listRowBackground(Theme.surface)

                Section {
                    HStack(spacing: Theme.Space.m) {
                        TextField("Quantity", text: $quantity)
                            .decimalKeyboard()
                            .monospacedDigit()
                        TextField("Unit (g, cup, slice…)", text: $unit)
                    }
                } header: {
                    Text("Serving")
                }
                .listRowBackground(Theme.surface)

                Section {
                    numberField("Calories", "kcal", symbol: "flame.fill", $calories)
                    numberField("Protein", "g", symbol: "bolt.fill", $protein)
                    numberField("Carbs", "g", symbol: "leaf.fill", $carbs)
                    numberField("Fat", "g", symbol: "circle.hexagongrid.fill", $fat)
                } header: {
                    Text("Per serving")
                }
                .listRowBackground(Theme.surface)

                Section {
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(1...4)
                }
                .listRowBackground(Theme.surface)
            }
            .formStyle(.grouped)
            .canvasList()
            .navigationTitle("New food")
            .inlineTitle()
            .formToolbar(
                confirm: "Save",
                isSaving: saving,
                canSave: !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                onCancel: { dismiss() },
                onConfirm: save
            )
            .errorAlert($error)
        }
    }

    private func numberField(_ title: String, _ unitLabel: String, symbol: String, _ text: Binding<String>) -> some View {
        HStack(spacing: Theme.Space.m) {
            IconBadge(symbol, tint: LifeKind.food.tint, size: .small)
            Text(title)
            Spacer(minLength: Theme.Space.s)
            TextField("0", text: text)
                .decimalKeyboard()
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(maxWidth: 120)
            Text(unitLabel)
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .leading)
        }
    }

    private func save() {
        guard let api = session.api else { return }
        var data: [String: JSONValue] = [:]
        let fields: [(String, String, String)] = [
            ("calories", "Calories", calories),
            ("protein_g", "Protein", protein),
            ("carbs_g", "Carbs", carbs),
            ("fat_g", "Fat", fat),
            ("quantity", "Quantity", quantity),
        ]
        for (key, label, text) in fields {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            guard let value = YouNumber.parse(text), value >= 0 else {
                error = "\(label) must be a number."
                return
            }
            data[key] = JSONValue.number(value)
        }
        let trimmedUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedUnit.isEmpty { data["unit"] = JSONValue.string(trimmedUnit) }

        let aliases = aliasesText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var body: JSONBody = [
            "kind": "food",
            "name": .string(name.trimmingCharacters(in: .whitespacesAndNewlines)),
            "data": .object(data),
        ]
        if !aliases.isEmpty { body["aliases"] = JSONValue(aliases) }
        if !notes.isEmpty { body["notes"] = JSONValue.string(notes) }

        saving = true
        Task {
            defer { saving = false }
            do {
                let created: LibraryItem = try await api.send("POST", "/library", body)
                onCreated(created)
                dismiss()
            } catch {
                if let message = YouErrors.message(error) { self.error = message }
            }
        }
    }
}
