import Foundation

/// Typed views over a log entry's free-form `data`, per kind. Reading only; to write, build a
/// JSONBody for the matching endpoint (POST /logs/food, /logs/water, /logs/workout, /logs).
extension LogEntry {
    struct FoodItem: Hashable, Identifiable {
        var id = UUID()
        var name: String
        var quantity: Double?
        var unit: String?
        var calories: Double?
        var proteinG: Double?
        var carbsG: Double?
        var fatG: Double?
    }

    struct WorkoutSet: Hashable {
        var reps: Double?
        var weightKg: Double?
        var durationS: Double?
        var distanceM: Double?
    }

    struct Exercise: Hashable, Identifiable {
        var id = UUID()
        var name: String
        var sets: [WorkoutSet]
    }

    var meal: String? { data["meal"]?.string }
    var foodItems: [FoodItem] {
        (data["items"]?.array ?? []).compactMap { v in
            guard let name = v["name"]?.string else { return nil }
            return FoodItem(name: name, quantity: v["quantity"]?.double, unit: v["unit"]?.string, calories: v["calories"]?.double,
                            proteinG: v["protein_g"]?.double, carbsG: v["carbs_g"]?.double, fatG: v["fat_g"]?.double)
        }
    }
    /// Nutrient totals for a food entry (calories, protein_g, …).
    var totals: [String: Double] { (data["totals"]?.object ?? [:]).compactMapValues { $0.double } }
    var calories: Double? { totals["calories"] }

    var waterMl: Double? { data["amount_ml"]?.double }

    var workoutType: String? { data["type"]?.string }
    var durationMin: Double? { data["duration_min"]?.double }
    var volumeKg: Double? { data["volume_kg"]?.double }
    var exercises: [Exercise] {
        (data["exercises"]?.array ?? []).compactMap { e in
            guard let name = e["name"]?.string else { return nil }
            let sets = (e["sets"]?.array ?? []).map { s in
                WorkoutSet(reps: s["reps"]?.double, weightKg: s["weight_kg"]?.double, durationS: s["duration_s"]?.double, distanceM: s["distance_m"]?.double)
            }
            return Exercise(name: name, sets: sets)
        }
    }

    /// metric: weight, body fat, resting HR…
    var metricName: String? { data["name"]?.string }
    var metricValue: Double? { data["value"]?.double }
    var metricUnit: String? { data["unit"]?.string }

    var habitName: String? { data["habit"]?.string }
    var habitDone: Bool { data["done"]?.bool ?? true }

    var journalText: String? { data["text"]?.string }
    var mood: Int? { data["mood"]?.int }

    /// One-line description for lists.
    var subtitle: String {
        switch kind {
        case "food":
            var parts: [String] = []
            if let c = calories { parts.append("\(Int(c.rounded())) kcal") }
            if let p = totals["protein_g"] { parts.append("\(Fmt.num(p)) g protein") }
            return parts.joined(separator: " · ")
        case "water": return waterMl.map { "\(Int($0)) ml" } ?? ""
        case "workout":
            var parts: [String] = []
            if let d = durationMin { parts.append("\(Fmt.num(d)) min") }
            if !exercises.isEmpty { parts.append("\(exercises.count) exercise\(exercises.count == 1 ? "" : "s")") }
            if let v = volumeKg, v > 0 { parts.append("\(Fmt.num(v)) kg volume") }
            return parts.joined(separator: " · ")
        case "metric": return [metricValue.map(Fmt.num), metricUnit].compactMap { $0 }.joined(separator: " ")
        case "habit": return habitDone ? "Done" : "Not done"
        case "journal": return journalText ?? ""
        default: return notes
        }
    }

    var symbol: String { LogKind.symbol(kind) }
}

enum LogKind {
    static func symbol(_ kind: String) -> String {
        switch kind {
        case "food": return "fork.knife"
        case "water": return "drop.fill"
        case "workout": return "figure.strengthtraining.traditional"
        case "metric": return "scalemass"
        case "habit": return "checkmark.circle"
        case "journal": return "book"
        default: return "square.and.pencil"
        }
    }
}

/// Number formatting shared by the views.
enum Fmt {
    /// 12, 12.5, 1,234 — at most one decimal.
    static func num(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(0...1)))
    }

    /// Human names for target / nutrient keys.
    static func nutrient(_ key: String) -> String {
        switch key {
        case "calories": return "Calories"
        case "protein_g": return "Protein"
        case "carbs_g": return "Carbs"
        case "fat_g": return "Fat"
        case "fiber_g": return "Fiber"
        case "sugar_g": return "Sugar"
        case "sodium_mg": return "Sodium"
        case "water_ml": return "Water"
        case "workouts_per_week": return "Workouts / week"
        case "workout_minutes_per_week": return "Workout min / week"
        default: return key.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func unit(_ key: String) -> String {
        if key.hasSuffix("_g") { return "g" }
        if key.hasSuffix("_mg") { return "mg" }
        if key.hasSuffix("_ml") { return "ml" }
        if key == "calories" { return "kcal" }
        if key.hasSuffix("minutes_per_week") { return "min" }
        return ""
    }

    static func amount(_ v: Double, key: String) -> String {
        let u = unit(key)
        return u.isEmpty ? num(v) : "\(num(v)) \(u)"
    }
}
