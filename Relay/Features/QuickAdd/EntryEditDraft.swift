import Foundation

/// The editable fields of a life-log entry: title, notes and time for every kind, plus the meal and
/// items of a food entry, a water amount or a metric value. Builds a PATCH body with only what
/// changed and the entry's `expected_version`.
struct EntryEditDraft {
    var title = ""
    var notes = ""
    var occurred = Date()
    var meal = ""
    var items: [LogFoodItemDraft] = []
    var waterMl: Double?
    var metricValue: Double?

    private var originalTime: Date?
    private var originalItems: [LogFoodItemDraft] = []

    /// Nutrient keys a food entry may carry at the top level (explicit totals that override item sums).
    private static let nutrientKeys = [
        "calories", "protein_g", "carbs_g", "fat_g", "fiber_g", "sugar_g",
        "saturated_fat_g", "sodium_mg", "cholesterol_mg", "potassium_mg",
    ]

    init() {}

    init(entry: LogEntry) {
        let time = RelayDate.parse(entry.occurredAt)
        let drafts = (entry.data["items"]?.array ?? []).compactMap { $0.object }.map { LogFoodItemDraft(raw: $0) }
        originalTime = time
        originalItems = drafts
        title = entry.title
        notes = entry.notes
        occurred = time ?? Date()
        meal = entry.meal ?? ""
        items = drafts
        waterMl = entry.waterMl
        metricValue = entry.metricValue
    }

    private var namedItems: [LogFoodItemDraft] { items.filter { !$0.isBlank } }

    /// The new `data`, or nil when the kind-specific fields are unchanged (or invalid).
    private func changedData(for entry: LogEntry) -> JSONValue? {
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

    /// `expected_version` plus every changed field; a count of 1 means nothing changed.
    func patchBody(for entry: LogEntry) -> JSONBody {
        var body: JSONBody = ["expected_version": .number(Double(entry.version))]
        let t = title.logTrimmed
        if !t.isEmpty, t != entry.title { body["title"] = .string(t) }
        if notes != entry.notes { body["notes"] = .string(notes) }
        if let originalTime, abs(occurred.timeIntervalSince(originalTime)) >= 1 {
            body["occurred_at"] = .string(RelayDate.timestamp(occurred))
        }
        if let data = changedData(for: entry) { body["data"] = data }
        return body
    }
}
