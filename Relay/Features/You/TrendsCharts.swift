import Charts
import Foundation
import SwiftUI

// Chart cards for Trends. One look everywhere: the measure's LifeKind tint, no heavy gridlines,
// rounded curves with a soft gradient underneath, raw readings faint behind the trend.

/// One weekly value for a bar chart.
struct TrendsWeekPoint: Identifiable, Hashable {
    var id: String
    var date: Date
    var value: Double
}

enum TrendsChartMath {
    /// Corner radius of a bar (a chart mark size, like a symbol size).
    static let barRadius: CGFloat = 4

    static func day(_ s: String) -> Date {
        RelayDate.date(fromDay: s) ?? Date()
    }

    /// Weekly rows → bar points, skipping weeks without a value.
    static func weekPoints(_ rows: [WeekRow], _ value: (WeekRow) -> Double?) -> [TrendsWeekPoint] {
        var out: [TrendsWeekPoint] = []
        for row in rows {
            guard let week = row.week, let v = value(row), let date = RelayDate.date(fromDay: week) else { continue }
            out.append(TrendsWeekPoint(id: week, date: date, value: v))
        }
        return out
    }

    static func format(_ v: Double, unit: String) -> String {
        unit.isEmpty ? Fmt.num(v) : "\(Fmt.num(v)) \(unit)"
    }
}

// MARK: - Metric (weight, body fat…)

/// A body metric: the 7-day average as the main line over a soft area, daily readings as faint dots.
struct TrendsMetricCard: View {
    let metric: ProgressReport.Metric

    init(metric: ProgressReport.Metric) {
        self.metric = metric
    }

    private let tint = LifeKind.metric.tint

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Eyebrow(text: title, tint: tint)
                    if let latest = metric.latest {
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
                            Text(Fmt.num(latest.avg7d))
                                .font(Theme.Typo.metricLarge)
                                .monospacedDigit()
                            if !unit.isEmpty {
                                Text(unit)
                                    .font(Theme.Typo.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Latest 7-day average \(TrendsChartMath.format(latest.avg7d, unit: unit))")
                    }
                }
                Spacer(minLength: Theme.Space.s)
                if let change = metric.change {
                    VStack(alignment: .trailing, spacing: Theme.Space.xs) {
                        DeltaLabel(delta: change, unit: unit, upIsGood: nil)
                        Text("over this range")
                            .font(Theme.Typo.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            chart
                .frame(height: 180)
            Text(footnote)
                .font(Theme.Typo.caption)
                .foregroundStyle(.secondary)
        }
        .surfaceCard()
    }

    private var chart: some View {
        let domain = yDomain
        return Chart {
            ForEach(metric.series, id: \.date) { p in
                AreaMark(
                    x: .value("Day", TrendsChartMath.day(p.date)),
                    yStart: .value("Baseline", domain.lowerBound),
                    yEnd: .value("7-day average", p.avg7d)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            }
            ForEach(metric.series, id: \.date) { p in
                PointMark(
                    x: .value("Day", TrendsChartMath.day(p.date)),
                    y: .value("Reading", p.value)
                )
                .foregroundStyle(tint.opacity(0.3))
                .symbolSize(14)
            }
            ForEach(metric.series, id: \.date) { p in
                LineMark(
                    x: .value("Day", TrendsChartMath.day(p.date)),
                    y: .value("7-day average", p.avg7d)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(tint)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
        }
        .chartYScale(domain: domain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                    .foregroundStyle(Theme.hairline)
                AxisValueLabel()
            }
        }
        .accessibilityLabel("\(title) over time")
    }

    /// Fits the readings with a little headroom, so the trend isn't squashed against zero.
    private var yDomain: ClosedRange<Double> {
        let values = metric.series.flatMap { [$0.value, $0.avg7d] }
        guard let lo = values.min(), let hi = values.max() else { return 0...1 }
        let pad = max((hi - lo) * 0.15, max(abs(hi) * 0.01, 0.5))
        return (lo - pad)...(hi + pad)
    }

    private var unit: String { metric.unit ?? "" }

    private var title: String {
        let name = metric.name.replacingOccurrences(of: "_", with: " ")
        return String(name.prefix(1)).uppercased() + String(name.dropFirst())
    }

    private var footnote: String {
        let count = metric.points
        return "Line: 7-day average · dots: \(count) reading\(count == 1 ? "" : "s")"
    }
}

// MARK: - Weekly bars

/// Weekly bars (latest week solid, earlier weeks lighter) with an optional dashed target line.
struct TrendsWeeklyBars: View {
    let title: String
    let points: [TrendsWeekPoint]
    let tint: Color
    let target: Double?
    let unit: String

    init(title: String, points: [TrendsWeekPoint], tint: Color, target: Double?, unit: String) {
        self.title = title
        self.points = points
        self.tint = tint
        self.target = target
        self.unit = unit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Eyebrow(text: title, tint: tint)
                    if let last = points.last {
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
                            Text(Fmt.num(last.value))
                                .font(Theme.Typo.metricLarge)
                                .monospacedDigit()
                            Text(unit.isEmpty ? "latest week" : "\(unit) · latest week")
                                .font(Theme.Typo.caption)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Spacer(minLength: Theme.Space.s)
                if let target {
                    Pill(text: "Target \(TrendsChartMath.format(target, unit: unit))", tint: .secondary, symbol: "scope")
                }
            }
            if points.isEmpty {
                Text("Nothing logged in this range.")
                    .font(Theme.Typo.rowSubtitle)
                    .foregroundStyle(.secondary)
            } else {
                chart
                    .frame(height: 150)
            }
        }
        .surfaceCard()
    }

    private var chart: some View {
        let lastId = points.last?.id
        return Chart {
            ForEach(points) { p in
                BarMark(
                    x: .value("Week", p.date, unit: .weekOfYear),
                    y: .value(title, p.value)
                )
                .cornerRadius(TrendsChartMath.barRadius)
                .foregroundStyle(p.id == lastId ? tint : tint.opacity(0.45))
            }
            if let target {
                RuleMark(y: .value("Target", target))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel(format: .dateTime.day().month(.abbreviated))
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                    .foregroundStyle(Theme.hairline)
                AxisValueLabel()
            }
        }
        .accessibilityLabel("\(title) per week")
    }
}
