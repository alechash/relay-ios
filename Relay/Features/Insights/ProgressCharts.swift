import Charts
import SwiftUI

/// One weekly value for a bar chart.
struct InsightsWeekPoint: Identifiable {
    var id: String
    var date: Date
    var value: Double
}

enum InsightsChartMath {
    static func day(_ s: String) -> Date {
        RelayDate.date(fromDay: s) ?? Date()
    }

    /// Weekly rows → bar points, skipping weeks without a value.
    static func weekPoints(_ rows: [WeekRow], _ value: (WeekRow) -> Double?) -> [InsightsWeekPoint] {
        var out: [InsightsWeekPoint] = []
        for row in rows {
            guard let week = row.week, let v = value(row), let date = RelayDate.date(fromDay: week) else { continue }
            out.append(InsightsWeekPoint(id: week, date: date, value: v))
        }
        return out
    }
}

/// A metric (weight, body fat…): daily readings as points, 7-day average as a line.
struct InsightsMetricChart: View {
    let metric: ProgressReport.Metric

    init(metric: ProgressReport.Metric) {
        self.metric = metric
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                if let latest = metric.latest {
                    Text(format(latest.avg7d))
                        .font(.subheadline.monospacedDigit())
                        .accessibilityLabel("Latest 7-day average \(format(latest.avg7d))")
                }
            }
            if let change = changeText {
                Text(change)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            chart
                .frame(height: 180)
        }
        .padding(.vertical, 4)
    }

    private var chart: some View {
        Chart {
            ForEach(metric.series, id: \.date) { p in
                PointMark(
                    x: .value("Day", InsightsChartMath.day(p.date)),
                    y: .value("Reading", p.value)
                )
                .foregroundStyle(Color.secondary.opacity(0.5))
                .symbolSize(16)
            }
            ForEach(metric.series, id: \.date) { p in
                LineMark(
                    x: .value("Day", InsightsChartMath.day(p.date)),
                    y: .value("7-day average", p.avg7d)
                )
                .foregroundStyle(Color.accentColor)
                .interpolationMethod(.monotone)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .accessibilityLabel("\(title) over time")
    }

    private var title: String {
        let first = String(metric.name.prefix(1)).uppercased()
        let rest = String(metric.name.dropFirst())
        return first + rest
    }

    private func format(_ v: Double) -> String {
        let unit = metric.unit ?? ""
        return unit.isEmpty ? Fmt.num(v) : "\(Fmt.num(v)) \(unit)"
    }

    private var changeText: String? {
        guard let change = metric.change else { return nil }
        let sign = change > 0 ? "+" : ""
        let count = metric.points
        return "\(sign)\(format(change)) over the range (7-day avg) · \(count) reading\(count == 1 ? "" : "s")"
    }
}

/// Weekly bars with an optional dashed target line.
struct InsightsWeeklyBars: View {
    let title: String
    let points: [InsightsWeekPoint]
    let color: Color
    let target: Double?
    let format: (Double) -> String

    init(title: String, points: [InsightsWeekPoint], color: Color, target: Double?, format: @escaping (Double) -> String) {
        self.title = title
        self.points = points
        self.color = color
        self.target = target
        self.format = format
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                if let last = points.last {
                    Text(format(last.value))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Latest week \(format(last.value))")
                }
            }
            if points.isEmpty {
                Text("Nothing logged in this range.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                chart
                    .frame(height: 160)
            }
            if let target {
                Text("Target \(format(target))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private var chart: some View {
        Chart {
            ForEach(points) { p in
                BarMark(
                    x: .value("Week", p.date, unit: .weekOfYear),
                    y: .value(title, p.value)
                )
                .foregroundStyle(color)
            }
            if let target {
                RuleMark(y: .value("Target", target))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .accessibilityLabel("\(title) per week")
    }
}
