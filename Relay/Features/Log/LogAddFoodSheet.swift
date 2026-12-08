import SwiftUI

/// Log food: a meal and one or more items with optional quantity and macros. The server sums the
/// items into the entry's totals.
struct LogAddFoodSheet: View {
    let context: LogAddContext

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var meal = LogMeal.suggested()
    @State private var items: [LogFoodItemDraft] = [LogFoodItemDraft()]
    @State private var submitter = LogSubmitter()

    private var namedItems: [LogFoodItemDraft] { items.filter { !$0.isBlank } }

    private func total(_ value: (LogFoodItemDraft) -> Double?) -> Double {
        namedItems.compactMap(value).reduce(0, +)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Meal", selection: $meal) {
                        ForEach(LogMeal.all, id: \.self) { m in
                            Text(m.capitalized).tag(m)
                        }
                    }
                }
                ForEach($items) { $item in
                    Section {
                        LogFoodItemFields(item: $item)
                        if items.count > 1 {
                            Button("Remove Item", role: .destructive) {
                                items.removeAll { $0.id == item.id }
                            }
                        }
                    }
                }
                Section {
                    Button {
                        items.append(LogFoodItemDraft())
                    } label: {
                        Label("Add Item", systemImage: "plus")
                    }
                }
                if namedItems.count > 1 {
                    Section {
                        LabeledContent("Calories", value: "\(Fmt.num(total({ $0.calories }))) kcal")
                        LabeledContent("Protein", value: "\(Fmt.num(total({ $0.proteinG }))) g")
                        LabeledContent("Carbs", value: "\(Fmt.num(total({ $0.carbsG }))) g")
                        LabeledContent("Fat", value: "\(Fmt.num(total({ $0.fatG }))) g")
                    } header: {
                        Text("Total")
                    } footer: {
                        Text("The server computes the saved totals from the items.")
                    }
                }
            }
            .navigationTitle("Log Food")
            .inlineTitle()
            .logSheetToolbar(
                confirm: "Log",
                isSaving: submitter.isSaving,
                canSave: !namedItems.isEmpty,
                onCancel: { dismiss() },
                onConfirm: { submit() }
            )
        }
        .modifier(LogSubmitterAlerts(submitter: submitter))
    }

    private func submit() {
        let body: JSONBody = [
            "meal": .string(meal),
            "items": .array(namedItems.map { $0.json }),
            "date": context.dateValue,
        ]
        submitter.post(session.api, "/logs/food", body.compact) {
            context.onLogged()
            dismiss()
        }
    }
}
