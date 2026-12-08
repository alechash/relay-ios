import Foundation
import Observation
import SwiftUI

// Pieces shared by the quick-add forms (Food, Saved, Water, Workout, Metric, Journal) and the
// entry detail sheet: the submitter with the duplicate check, chips, number fields and food item
// drafts.

// MARK: - Values the server accepts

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

    static func symbol(_ meal: String) -> String {
        switch meal {
        case "breakfast": return "sunrise.fill"
        case "lunch": return "sun.max.fill"
        case "dinner": return "moon.stars.fill"
        case "snack": return "carrot.fill"
        case "drink": return "cup.and.saucer.fill"
        default: return "ellipsis"
        }
    }
}

extension String {
    /// Trimmed of surrounding whitespace and newlines.
    var logTrimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

extension LifeStore {
    /// The `date` input for a create: omitted (null, dropped by `.compact`) for today so the server
    /// stamps the entry with the current time; the chosen day otherwise.
    func logDateValue(_ date: String?) -> JSONValue {
        guard let date, date != todayDate else { return .null }
        return .string(date)
    }
}

// MARK: - Creating entries (with the duplicate check)

/// Posts new life-log entries for a form. When the server refuses a likely duplicate (409: same
/// kind and data within 10 minutes) it keeps the request so the user can choose "Log anyway",
/// which resends it with `allow_duplicate: true` under a fresh idempotency key.
@Observable
final class LogSubmitter {
    var isSaving = false
    var error: String?
    var duplicateMessage: String?
    /// Bumped after every successful write; drives the success haptic.
    var successCount = 0
    @ObservationIgnored private var retry: (() -> Void)?

    /// POSTs `body` to `path`, then runs `done` (refresh, toast, close) while still showing the
    /// spinner. Pass `duplicateCheck: false` for endpoints without the 409 duplicate rule.
    func post(_ api: RelayAPI?, _ path: String, _ body: JSONBody, duplicateCheck: Bool = true, done: @escaping () async -> Void) {
        guard let api, !isSaving else { return }
        isSaving = true
        Task {
            defer { self.isSaving = false }
            do {
                let _: Ignored = try await api.send("POST", path, body)
                self.successCount += 1
                await done()
            } catch let failure as RelayError where duplicateCheck && failure.api?.isConflict == true {
                var again = body
                again["allow_duplicate"] = true
                let retryBody = again
                self.retry = { [weak self] in self?.post(api, path, retryBody, duplicateCheck: false, done: done) }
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
    /// Error and duplicate alerts plus the success haptic for a form's submitter.
    func logSubmitterAlerts(_ submitter: LogSubmitter) -> some View {
        modifier(LogSubmitterAlerts(submitter: submitter))
            .sensoryFeedback(.success, trigger: submitter.successCount)
    }

    /// Number pad on iOS (whole numbers such as reps).
    @ViewBuilder func integerKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.numberPad)
        #else
        self
        #endif
    }
}

// MARK: - Chips

/// Lays chips out left to right, wrapping onto new rows, so every choice is visible at once.
/// Wrapping row layout for chips. `nonisolated` so the Layout conformance doesn't depend on
/// the target's default MainActor isolation; pass `Theme.Space.s` from call sites.
nonisolated struct ChipFlowLayout: Layout {
    var spacing: CGFloat = 8

    nonisolated private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !current.indices.isEmpty, current.width + spacing + size.width > width {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

/// A single choice from a few options, as a wrapping row of `Chip`s.
struct ChoiceChips<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    var tint: Color = Theme.accent
    let title: (Value) -> String
    var symbol: (Value) -> String? = { _ in nil }

    var body: some View {
        ChipFlowLayout(spacing: Theme.Space.s) {
            ForEach(options, id: \.self) { option in
                Chip(title: title(option), symbol: symbol(option), tint: tint, isSelected: selection == option) {
                    selection = option
                }
            }
        }
        .padding(.vertical, Theme.Space.xs)
    }
}

/// The agent-first nudge under the Food and Workout forms.
struct AgentTip: View {
    let text: String

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "sparkles").foregroundStyle(Theme.agent)
        }
        .font(Theme.Typo.caption)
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
            HStack(spacing: Theme.Space.xs) {
                TextField("0", value: $value, format: .number)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .decimalKeyboard()
                    .accessibilityLabel(title)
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

/// Name, amount and unit of one food item (rows inside a Form section).
struct FoodItemBasicFields: View {
    @Binding var item: LogFoodItemDraft
    var focus: FocusState<UUID?>.Binding

    var body: some View {
        TextField("What was it? (e.g. banana)", text: $item.name)
            .focused(focus, equals: item.id)
            .submitLabel(.done)
        HStack(spacing: Theme.Space.m) {
            TextField("Amount", value: $item.quantity, format: .number)
                .monospacedDigit()
                .decimalKeyboard()
            Divider()
            TextField("Unit (g, cup, slice…)", text: $item.unit)
        }
    }
}

/// Calories and macros of one food item (rows inside a Form section).
struct FoodItemMacroFields: View {
    @Binding var item: LogFoodItemDraft

    var body: some View {
        LogNumberField(title: "Calories", unit: "kcal", value: $item.calories)
        LogNumberField(title: "Protein", unit: "g", value: $item.proteinG)
        LogNumberField(title: "Carbs", unit: "g", value: $item.carbsG)
        LogNumberField(title: "Fat", unit: "g", value: $item.fatG)
    }
}
