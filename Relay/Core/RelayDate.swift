import Foundation

/// Relay sends timestamps as ISO 8601 (UTC) and calendar days as "YYYY-MM-DD" in the Relay time
/// zone (LogSettings.effectiveTimezone). These helpers convert between those and Date.
enum RelayDate {
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parse(_ s: String?) -> Date? {
        guard let s else { return nil }
        return isoFrac.date(from: s) ?? iso.date(from: s)
    }

    static func timestamp(_ d: Date) -> String { isoFrac.string(from: d) }

    /// "YYYY-MM-DD" for `date` in `timeZone` (defaults to the device's).
    static func day(_ date: Date, in timeZone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    /// Noon on a "YYYY-MM-DD" day, local time (safe for display and date pickers).
    static func date(fromDay s: String) -> Date? {
        let parts = s.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    static func addDays(_ day: String, _ n: Int) -> String {
        guard let d = date(fromDay: day), let next = Calendar.current.date(byAdding: .day, value: n, to: d) else { return day }
        return Self.day(next)
    }

    /// "Today", "Yesterday", "Tomorrow" or "Mon 8 Dec".
    static func friendlyDay(_ s: String, today: String) -> String {
        if s == today { return "Today" }
        if s == addDays(today, -1) { return "Yesterday" }
        if s == addDays(today, 1) { return "Tomorrow" }
        guard let d = date(fromDay: s) else { return s }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    /// "9:41 AM" for a timestamp, in the device's time zone.
    static func time(_ s: String) -> String {
        guard let d = parse(s) else { return "" }
        return d.formatted(date: .omitted, time: .shortened)
    }

    /// "5 min ago", "yesterday"…
    static func relative(_ s: String) -> String {
        guard let d = parse(s) else { return "" }
        return d.formatted(.relative(presentation: .named))
    }
}
