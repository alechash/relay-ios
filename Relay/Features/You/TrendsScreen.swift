import Foundation
import SwiftUI

/// The ranges Trends can show.
enum TrendsRange: Int, CaseIterable, Identifiable {
    case fourWeeks = 28
    case twelveWeeks = 84
    case sixMonths = 182
    case oneYear = 365

    var id: Int { rawValue }
    var days: Int { rawValue }

    var title: String {
        switch self {
        case .fourWeeks: return "4w"
        case .twelveWeeks: return "12w"
        case .sixMonths: return "6m"
        case .oneYear: return "1y"
        }
    }

    var spokenTitle: String {
        switch self {
        case .fourWeeks: return "4 weeks"
        case .twelveWeeks: return "12 weeks"
        case .sixMonths: return "6 months"
        case .oneYear: return "1 year"
        }
    }
}

/// Longer-range progress (`GET /progress`) with this week vs last (`GET /reports/weekly`) on top.
struct TrendsScreen: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store

    @State private var range: TrendsRange = .twelveWeeks
    @State private var report: ProgressReport?
    @State private var weekly: WeeklyReport?
    @State private var loading = false
    @State private var error: String?

    init() {}

    var body: some View {
        ScreenScroll {
            rangePicker
            if let weekly {
                ScreenSection(title: "This week vs last") {
                    TrendsWeekCard(report: weekly)
                }
            }
            if let report {
                reportSections(report)
            } else if loading {
                LoadingCard(height: 240)
            } else {
                EmptyState(
                    symbol: "chart.xyaxis.line",
                    title: "No trends yet",
                    message: "Log food, workouts and body metrics, or let your agents do it, and your trends show up here.",
                    tint: LifeKind.metric.tint
                )
            }
        }
        .navigationTitle("Trends")
        .inlineTitle()
        .task(id: range) { await load() }
        .refreshable { await load() }
        .errorAlert($error)
    }

    // MARK: - Range

    private var rangePicker: some View {
        HStack(spacing: Theme.Space.s) {
            ForEach(TrendsRange.allCases) { r in
                Chip(title: r.title, isSelected: range == r) {
                    range = r
                }
                .accessibilityLabel(r.spokenTitle)
            }
            Spacer(minLength: Theme.Space.s)
            if let report {
                Text("\(YouDay.short(report.dateFrom)) – \(YouDay.short(report.dateTo))")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } else if loading {
                ProgressView()
            }
        }
    }

    // MARK: - Sections

    @ViewBuilder private func reportSections(_ report: ProgressReport) -> some View {
        let metrics = report.metrics.filter { !$0.series.isEmpty }

        ScreenSection(title: "Body") {
            VStack(spacing: Theme.Space.m) {
                if metrics.isEmpty {
                    note("No body metrics logged in this range.")
                }
                ForEach(metrics) { metric in
                    TrendsMetricCard(metric: metric)
                }
            }
        }

        ScreenSection(title: "Nutrition", detail: "avg per logged day") {
            VStack(spacing: Theme.Space.m) {
                TrendsWeeklyBars(
                    title: "Calories",
                    points: TrendsChartMath.weekPoints(report.weekly) { $0.avgCalories },
                    tint: LifeKind.food.tint,
                    target: targets["calories"],
                    unit: "kcal"
                )
                TrendsWeeklyBars(
                    title: "Protein",
                    points: TrendsChartMath.weekPoints(report.weekly) { $0.avgProteinG },
                    tint: LifeKind.food.tint,
                    target: targets["protein_g"],
                    unit: "g"
                )
            }
        }

        ScreenSection(title: "Training", detail: "per week") {
            VStack(spacing: Theme.Space.m) {
                TrendsWeeklyBars(
                    title: "Workouts",
                    points: TrendsChartMath.weekPoints(report.weekly) { row in row.workouts.map { Double($0) } },
                    tint: LifeKind.workout.tint,
                    target: targets["workouts_per_week"],
                    unit: ""
                )
                TrendsWeeklyBars(
                    title: "Minutes",
                    points: TrendsChartMath.weekPoints(report.weekly) { $0.workoutMinutes },
                    tint: LifeKind.workout.tint,
                    target: targets["workout_minutes_per_week"],
                    unit: "min"
                )
            }
        }

        ScreenSection(title: "Habits", detail: "completion") {
            if report.habits.isEmpty {
                note("No habits yet.")
            } else {
                VStack(spacing: Theme.Space.m) {
                    ForEach(Array(report.habits.enumerated()), id: \.element.id) { i, rate in
                        if i > 0 { Divider() }
                        TrendsHabitRateRow(rate: rate)
                    }
                }
                .surfaceCard()
            }
        }

        ScreenSection(title: "Personal records") {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                if report.personalRecords.isEmpty {
                    note("No weighted sets logged yet.")
                } else {
                    VStack(spacing: Theme.Space.m) {
                        ForEach(Array(report.personalRecords.enumerated()), id: \.element.id) { i, record in
                            if i > 0 { Divider() }
                            TrendsRecordRow(record: record, today: report.dateTo)
                        }
                    }
                    .surfaceCard()
                }
                Text("All-time bests; “New” marks records set in this range. e1RM is the Epley estimate.")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Theme.Space.xs)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Theme.Typo.rowSubtitle)
            .foregroundStyle(.secondary)
            .surfaceCard()
    }

    private var targets: [String: Double] {
        store.logSettings?.targets ?? weekly?.targets ?? [:]
    }

    // MARK: - Loading

    private func load() async {
        guard let api = session.api else { return }
        loading = true
        defer { loading = false }
        let today = YouDay.today(store.logSettings)
        let from = RelayDate.addDays(today, -(range.days - 1))
        do {
            let progress: ProgressReport = try await api.get("/progress", query: ["date_from": from, "date_to": today])
            withAnimation(Theme.animation) { report = progress }
            let week: WeeklyReport = try await api.get("/reports/weekly")
            withAnimation(Theme.animation) { weekly = week }
        } catch {
            if let message = YouErrors.message(error) { self.error = message }
        }
    }
}
