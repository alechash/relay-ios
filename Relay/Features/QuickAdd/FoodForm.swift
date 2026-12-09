import Foundation
import SwiftUI

/// Log food: a meal and one or more items. Only the name is needed ("banana" → Log); quantity and
/// macros are optional, with the macros tucked behind "Add calories & macros". The server sums the
/// items into the entry's totals. Pushed inside the quick-add sheet.
struct FoodForm: View {
    var date: String?
    var onDone: () -> Void

    @Environment(Session.self) private var session
    @Environment(LifeStore.self) private var life

    @State private var meal = LogMeal.suggested()
    @State private var items: [LogFoodItemDraft] = [LogFoodItemDraft()]
    @State private var showsNutrition = false
    @State private var submitter = LogSubmitter()
    @FocusState private var focusedItem: UUID?

    private var namedItems: [LogFoodItemDraft] { items.filter { !$0.isBlank } }

    private func total(_ value: (LogFoodItemDraft) -> Double?) -> Double {
        namedItems.compactMap(value).reduce(0, +)
    }

    private func number(of item: LogFoodItemDraft) -> Int {
        (items.firstIndex(where: { $0.id == item.id }) ?? 0) + 1
    }

    var body: some View {
        Form {
            Section("Meal") {
                ChoiceChips(
                    options: LogMeal.all,
                    selection: $meal,
                    tint: LifeKind.food.tint,
                    title: { $0.capitalized },
                    symbol: { LogMeal.symbol($0) }
                )
            }

            ForEach($items) { $item in
                Section {
                    FoodItemBasicFields(item: $item, focus: $focusedItem)
                    if items.count > 1 {
                        Button("Remove Item", role: .destructive) {
                            withAnimation(Theme.animation) { items.removeAll { $0.id == item.id } }
                        }
                    }
                } header: {
                    Text(items.count > 1 ? "Item \(number(of: item))" : "What did you eat?")
                }
                if showsNutrition {
                    Section {
                        FoodItemMacroFields(item: $item)
                    } header: {
                        Text(items.count > 1 ? "Nutrition · item \(number(of: item))" : "Nutrition")
                    }
                }
            }

            if showsNutrition, namedItems.count > 1 {
                Section {
                    LabeledContent("Calories", value: "\(Fmt.num(total { $0.calories })) kcal")
                    LabeledContent("Protein", value: "\(Fmt.num(total { $0.proteinG })) g")
                    LabeledContent("Carbs", value: "\(Fmt.num(total { $0.carbsG })) g")
                    LabeledContent("Fat", value: "\(Fmt.num(total { $0.fatG })) g")
                } header: {
                    Text("Total")
                } footer: {
                    Text("Relay saves the totals from the items.")
                }
            }

            Section {
                Button {
                    let next = LogFoodItemDraft()
                    withAnimation(Theme.animation) { items.append(next) }
                    focusedItem = next.id
                } label: {
                    Label("Add Another Item", systemImage: "plus")
                }
                if !showsNutrition {
                    Button {
                        withAnimation(Theme.animation) { showsNutrition = true }
                    } label: {
                        Label("Add Calories & Macros", systemImage: "chart.bar.doc.horizontal")
                    }
                }
            } footer: {
                AgentTip(text: "Tip: tell your agent what you ate — it can log the details for you.")
            }
        }
        .canvasList()
        .navigationTitle("Food")
        .inlineTitle()
        .formToolbar(
            confirm: "Log",
            isSaving: submitter.isSaving,
            canSave: !namedItems.isEmpty,
            onCancel: nil,
            onConfirm: { submit() }
        )
        .logSubmitterAlerts(submitter)
        .task {
            // Ready to type straight away: "banana", Log.
            try? await Task.sleep(nanoseconds: 400_000_000)
            if focusedItem == nil, namedItems.isEmpty { focusedItem = items.first?.id }
        }
    }

    private func submit() {
        let named = namedItems
        guard !named.isEmpty else { return }
        focusedItem = nil
        let body: JSONBody = [
            "meal": .string(meal),
            "items": .array(named.map { $0.json }),
            "date": life.logDateValue(date),
        ]
        let message = named.count == 1
            ? "Logged \(named[0].name.logTrimmed)"
            : "Logged \(meal) · \(named.count) items"
        submitter.post(session.api, "/logs/food", body.compact) {
            await life.didChange(date: date)
            life.show(Toast(message: message, symbol: LifeKind.food.symbol, tint: LifeKind.food.tint))
            onDone()
        }
    }
}
