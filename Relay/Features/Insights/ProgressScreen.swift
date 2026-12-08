import Charts
import SwiftUI

/// Longer-range progress (`GET /progress`) with this week vs last (`GET /reports/weekly`) on top.
struct ProgressScreen: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store

    @State private var range = 90
    @State private var report: ProgressReport?
    @State private var weekly: WeeklyReport?
    @State private var loading = false
    @State private var error: String?

    init() {}

    var body: some View {
        List {
            Section {
                Picker("Range", selection: $range) {
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("1 year").tag(365)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if let weekly {
                InsightsThisWeekSection(report: weekly)
            }
            if let report {
                reportSections(report)
            } else if !loading {
                EmptyHint(title: "No progress yet", systemImage: "chart.xyaxis.line", message: "Log food, workouts and metrics to see trends here.")
            }
        }
        .overlay {
            if loading && report == nil { ProgressView() }
        }
        .navigationTitle("Progress")
        .task(id: range) { await load() }
        .refreshable { await load() }
        .errorAlert($error)
    }

    // MARK: - Sections

    @ViewBuilder private func reportSections(_ report: ProgressReport) -> some View {
        Section {
            if metrics(report).isEmpty {
                Text("No metrics logged in this range.").foregroundStyle(.secondary)
            }
            ForEach(metrics(report)) { metric in
                InsightsMetricChart(metric: metric)
            }
        } header: {
            Text("Metrics")
        }

        Section {
            InsightsWeeklyBars(
                title: "Average calories",
                points: InsightsChartMath.weekPoints(report.weekly) { $0.avgCalories },
                color: .orange,
                target: targets["calories"],
                format: { "\(Fmt.num($0)) kcal" }
            )
            InsightsWeeklyBars(
                title: "Average protein",
                points: InsightsChartMath.weekPoints(report.weekly) { $0.avgProteinG },
                color: .pink,
                target: targets["protein_g"],
                format: { "\(Fmt.num($0)) g" }
            )
        } header: {
            Text("Nutrition per week")
        } footer: {
            Text("Daily averages over the days with food logged.")
        }

        Section {
            InsightsWeeklyBars(
                title: "Workouts",
                points: InsightsChartMath.weekPoints(report.weekly) { row in row.workouts.map { Double($0) } },
                color: .blue,
                target: targets["workouts_per_week"],
                format: { Fmt.num($0) }
            )
        } header: {
            Text("Training per week")
        }

        Section {
            if report.habits.isEmpty {
                Text("No habits yet.").foregroundStyle(.secondary)
            }
            ForEach(report.habits) { rate in
                InsightsHabitRateRow(rate: rate)
            }
        } header: {
            Text("Habit completion")
        }

        Section {
            if report.personalRecords.isEmpty {
                Text("No weighted sets logged yet.").foregroundStyle(.secondary)
            }
            ForEach(report.personalRecords) { record in
                InsightsRecordRow(record: record)
            }
        } header: {
            Text("Personal records")
        } footer: {
            Text("All-time bests; “New” marks records set in this range. e1RM is the Epley estimate.")
        }
    }

    private func metrics(_ report: ProgressReport) -> [ProgressReport.Metric] {
        report.metrics.filter { !$0.series.isEmpty }
    }

    private var targets: [String: Double] {
        store.logSettings?.targets ?? weekly?.targets ?? [:]
    }

    // MARK: - Loading

    private func load() async {
        guard let api = session.api else { return }
        loading = true
        defer { loading = false }
        let today = InsightsDay.today(store.logSettings)
        let from = RelayDate.addDays(today, -(range - 1))
        do {
            let progress: ProgressReport = try await api.get("/progress", query: ["date_from": from, "date_to": today])
            report = progress
            let week: WeeklyReport = try await api.get("/reports/weekly")
            weekly = week
        } catch {
            if let message = InsightsErrors.message(error) { self.error = message }
        }
    }
}
