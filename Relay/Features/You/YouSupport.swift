import Foundation
import SwiftUI

// Small helpers shared by the screens under the You tab (trends, habits, library, targets, agents).

enum YouErrors {
    /// The message to show for an error, or nil when the request was only cancelled
    /// (pull-to-refresh released, view went away).
    static func message(_ error: Error) -> String? {
        if LifeStore.isCancellation(error) { return nil }
        return error.localizedDescription
    }
}

enum YouNumber {
    /// Parses what the user typed ("1.5", "1,5", "1,200.5"). Nil when empty or not a number.
    static func parse(_ text: String) -> Double? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        if t.contains(".") {
            t = t.replacingOccurrences(of: ",", with: "")
        } else {
            t = t.replacingOccurrences(of: ",", with: ".")
        }
        return Double(t)
    }

    /// "8" for whole numbers, "2.5" otherwise (for prefilling text fields).
    static func plain(_ value: Double) -> String {
        if value == value.rounded() && abs(value) < 1_000_000_000 {
            return String(Int(value))
        }
        return String(value)
    }
}

enum YouDay {
    /// Today ("YYYY-MM-DD") in the Relay time zone.
    static func today(_ settings: LogSettings?) -> String {
        let name = settings?.effectiveTimezone ?? settings?.timezone ?? ""
        let zone = TimeZone(identifier: name) ?? .current
        return RelayDate.day(Date(), in: zone)
    }

    /// "8 Dec" for a "YYYY-MM-DD" day.
    static func short(_ s: String) -> String {
        guard let d = RelayDate.date(fromDay: s) else { return s }
        return d.formatted(.dateTime.day().month(.abbreviated))
    }
}

/// How a habit's schedule reads in the UI. Server weekday numbers: 0 = Sunday … 6 = Saturday.
enum HabitScheduleText {
    static let dayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    static let fullDayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    /// One-letter labels for the weekday picker (S M T W T F S).
    static let initials = ["S", "M", "T", "W", "T", "F", "S"]
    /// Codes the server accepts in `weekdays`.
    static let dayCodes = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
    /// Display order: Sunday first, matching the picker.
    static let weekOrder = [0, 1, 2, 3, 4, 5, 6]

    static func schedule(_ schedule: String, timesPerWeek: Int?, weekdays: [Int]) -> String {
        switch schedule {
        case "weekdays":
            let days = Set(weekdays)
            if days == [1, 2, 3, 4, 5] { return "Weekdays" }
            if days == [0, 6] { return "Weekends" }
            if days.count == 7 { return "Every day" }
            let names = weekOrder.filter { days.contains($0) }.map { dayNames[$0] }
            return names.isEmpty ? "Some days" : names.joined(separator: ", ")
        case "weekly":
            return "\(timesPerWeek ?? 1)× a week"
        default:
            return "Every day"
        }
    }

    static func describe(_ habit: HabitStatus) -> String {
        var text = schedule(habit.schedule, timesPerWeek: habit.timesPerWeek, weekdays: habit.weekdays)
        if let target = habit.targetValue {
            let unit = habit.unit ?? ""
            text += " · target \(Fmt.num(target))" + (unit.isEmpty ? "" : " \(unit)")
        }
        return text
    }
}
