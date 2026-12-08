import Observation
import SwiftUI

// Small pieces shared by the Log tab's screens and sheets.

/// The sheets behind the Log tab's Add menu.
enum LogAddKind: String, Identifiable, CaseIterable {
    case food, saved, water, workout, metric

    var id: String { rawValue }

    var title: String {
        switch self {
        case .food: return "Food"
        case .saved: return "Saved Item"
        case .water: return "Water"
        case .workout: return "Workout"
        case .metric: return "Metric"
        }
    }

    var symbol: String {
        switch self {
        case .food: return LogKind.symbol("food")
        case .saved: return "bookmark"
        case .water: return LogKind.symbol("water")
        case .workout: return LogKind.symbol("workout")
        case .metric: return LogKind.symbol("metric")
        }
    }
}

/// Screens pushed from the Log tab's toolbar (defined in Features/Insights).
enum LogDestination: Hashable {
    case progress, habits, library
}

/// What an add sheet needs to know about the day it logs to.
struct LogAddContext {
    let day: String
    let isToday: Bool
    let onLogged: () -> Void

    /// The `date` input for a create: omitted (null, dropped by `.compact`) for today so the server
    /// stamps the entry with the current time; the chosen day otherwise.
    var dateValue: JSONValue { isToday ? .null : .string(day) }
}

/// Meal names the server accepts (log_nutrition / log_saved `meal`).
enum LogMeal {
    static let all = ["breakfast", "lunch", "dinner", "snack", "drink", "other"]

    /// A sensible default for the current time of day.
    static func suggested(for date: Date = Date()) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 4..<11: return "breakfast"
        case 11..<16: return "lunch"
        case 16..<22: return "dinner"
        default: return "snack"
        }
    }
}

extension String {
    /// Trimmed of surrounding whitespace and newlines.
    var logTrimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

// MARK: - Creating entries (with the duplicate check)

/// Posts new life-log entries for an add sheet. When the server refuses a likely duplicate
/// (409: same kind and data within 10 minutes) it keeps the request so the user can choose
/// "Log anyway", which resends it with `allow_duplicate: true` under a fresh idempotency key.
@Observable
final class LogSubmitter {
    var isSaving = false
    var error: String?
    var duplicateMessage: String?
    private var retry: (() -> Void)?

    /// POSTs `body` to `path`; calls `done` once the entry is logged.
    func post(_ api: RelayAPI?, _ path: String, _ body: JSONBody, done: @escaping () -> Void) {
        guard let api, !isSaving else { return }
        isSaving = true
        Task {
            defer { self.isSaving = false }
            do {
                let _: Ignored = try await api.send("POST", path, body)
                done()
            } catch let failure as RelayError where failure.api?.isConflict == true {
                var again = body
                again["allow_duplicate"] = true
                let retryBody = again
                self.retry = { [weak self] in self?.post(api, path, retryBody, done: done) }
                self.duplicateMessage = failure.api?.message ?? "This looks like something you already logged."
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    func logAnyway() {
        let pending = retry
        retry = nil
        pending?()
    }

    func cancelRetry() { retry = nil }
}

/// The error and "Log anyway?" alerts for a `LogSubmitter`.
struct LogSubmitterAlerts: ViewModifier {
    @Bindable var submitter: LogSubmitter

    func body(content: Content) -> some View {
        content
            .errorAlert($submitter.error)
            .alert(
                "Already logged?",
                isPresented: Binding(
                    get: { submitter.duplicateMessage != nil },
                    set: { if !$0 { submitter.duplicateMessage = nil } }
                )
            ) {
                Button("Log Anyway") { submitter.logAnyway() }
                Button("Cancel", role: .cancel) { submitter.cancelRetry() }
            } message: {
                Text(submitter.duplicateMessage ?? "")
            }
    }
}

extension View {
    /// Cancel / confirm buttons for a sheet, with a spinner while saving.
    func logSheetToolbar(confirm: String, isSaving: Bool, canSave: Bool, onCancel: @escaping () -> Void, onConfirm: @escaping () -> Void) -> some View {
        toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", action: onCancel)
            }
            ToolbarItem(placement: .confirmationAction) {
                if isSaving {
                    ProgressView()
                } else {
                    Button(confirm, action: onConfirm).disabled(!canSave)
                }
            }
        }
    }
}

// MARK: - Form fields

/// "Calories ……… 420 kcal": a labelled, optional decimal field.
struct LogNumberField: View {
    let title: String
    var unit: String = ""
    @Binding var value: Double?

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(title, value: $value, format: .number)
                    .multilineTextAlignment(.trailing)
                    .decimalKeyboard()
                if !unit.isEmpty {
                    Text(unit).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// One food item being written: a new one, or one of an entry's items being edited.
struct LogFoodItemDraft: Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var quantity: Double?
    var unit = ""
    var calories: Double?
    var proteinG: Double?
    var carbsG: Double?
    var fatG: Double?
    /// The item as the server stored it, so fields this form doesn't edit (fiber, micros…) survive.
    var raw: [String: JSONValue] = [:]

    init() {}

    init(raw: [String: JSONValue]) {
        self.raw = raw
        name = raw["name"]?.string ?? ""
        quantity = raw["quantity"]?.double
        unit = raw["unit"]?.string ?? ""
        calories = raw["calories"]?.double
        proteinG = raw["protein_g"]?.double
        carbsG = raw["carbs_g"]?.double
        fatG = raw["fat_g"]?.double
    }

    var isBlank: Bool { name.logTrimmed.isEmpty }

    /// The item as the server's food item schema expects it.
    var json: JSONValue {
        var o = raw
        o["name"] = .string(name.logTrimmed)
        let u = unit.logTrimmed
        if u.isEmpty { o.removeValue(forKey: "unit") } else { o["unit"] = .string(u) }
        Self.put(&o, "quantity", quantity)
        Self.put(&o, "calories", calories)
        Self.put(&o, "protein_g", proteinG)
        Self.put(&o, "carbs_g", carbsG)
        Self.put(&o, "fat_g", fatG)
        return .object(o)
    }

    private static func put(_ o: inout [String: JSONValue], _ key: String, _ value: Double?) {
        if let value { o[key] = .number(value) } else { o.removeValue(forKey: key) }
    }
}

/// The fields for one food item (used inside a Form section).
struct LogFoodItemFields: View {
    @Binding var item: LogFoodItemDraft

    var body: some View {
        TextField("Name", text: $item.name)
        HStack {
            TextField("Quantity", value: $item.quantity, format: .number)
                .decimalKeyboard()
            Divider()
            TextField("Unit (g, cup, slice…)", text: $item.unit)
        }
        LogNumberField(title: "Calories", unit: "kcal", value: $item.calories)
        LogNumberField(title: "Protein", unit: "g", value: $item.proteinG)
        LogNumberField(title: "Carbs", unit: "g", value: $item.carbsG)
        LogNumberField(title: "Fat", unit: "g", value: $item.fatG)
    }
}
