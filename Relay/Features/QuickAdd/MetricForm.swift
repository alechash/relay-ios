import Foundation
import SwiftUI

/// A body metric preset (the server accepts any name).
struct LogMetricPreset: Identifiable, Hashable {
    let id: String
    let title: String
    let unit: String
    let symbol: String

    static let all = [
        LogMetricPreset(id: "weight", title: "Weight", unit: "kg", symbol: "scalemass.fill"),
        LogMetricPreset(id: "body_fat", title: "Body Fat", unit: "%", symbol: "percent"),
        LogMetricPreset(id: "resting_hr", title: "Resting HR", unit: "bpm", symbol: "heart.fill"),
        LogMetricPreset(id: "sleep", title: "Sleep", unit: "h", symbol: "bed.double.fill"),
    ]
    static let customId = "custom"
}

/// Log a metric (weight, body fat, resting heart rate, sleep, or any custom name) via `POST /logs`.
/// Pushed inside the quick-add sheet.
struct MetricForm: View {
    var date: String?
    var onDone: () -> Void

    @Environment(Session.self) private var session
    @Environment(LifeStore.self) private var life

    @State private var presetId = LogMetricPreset.all[0].id
    @State private var customName = ""
    @State private var value: Double?
    @State private var unit = LogMetricPreset.all[0].unit
    @State private var submitter = LogSubmitter()

    private var preset: LogMetricPreset? { LogMetricPreset.all.first { $0.id == presetId } }

    /// The server-side metric name.
    private var name: String {
        presetId == LogMetricPreset.customId ? customName.logTrimmed : presetId
    }

    private var displayName: String { preset?.title ?? Fmt.nutrient(name) }

    private var canSave: Bool { !name.isEmpty && value != nil }

    /// The most recent reading of this metric among the days already loaded.
    private var lastReading: (value: Double, unit: String?, day: String)? {
        let name = self.name
        guard !name.isEmpty else { return nil }
        for day in life.days.values.sorted(by: { $0.date > $1.date }) {
            if let m = day.totals.metrics.last(where: { $0.name == name }) {
                return (m.value, m.unit, day.date)
            }
        }
        if let m = life.today?.metricsToday.last(where: { $0.name == name }) {
            return (m.value, m.unit, life.todayDate)
        }
        return nil
    }

    var body: some View {
        Form {
            Section("Metric") {
                ChoiceChips(
                    options: LogMetricPreset.all.map(\.id) + [LogMetricPreset.customId],
                    selection: $presetId,
                    tint: LifeKind.metric.tint,
                    title: { id in LogMetricPreset.all.first { $0.id == id }?.title ?? "Other" },
                    symbol: { id in LogMetricPreset.all.first { $0.id == id }?.symbol ?? "plus" }
                )
                if presetId == LogMetricPreset.customId {
                    TextField("Name (e.g. waist)", text: $customName)
                }
            }

            Section {
                LogNumberField(title: displayName.isEmpty ? "Value" : displayName, unit: unit.logTrimmed, value: $value)
                LabeledContent("Unit") {
                    TextField("Optional", text: $unit)
                        .multilineTextAlignment(.trailing)
                }
            } header: {
                Text("Value")
            } footer: {
                if let last = lastReading {
                    Text("Last: \(Fmt.num(last.value)) \(last.unit ?? "") · \(RelayDate.friendlyDay(last.day, today: life.todayDate))")
                }
            }
        }
        .canvasList()
        .navigationTitle("Body")
        .inlineTitle()
        .formToolbar(
            confirm: "Log",
            isSaving: submitter.isSaving,
            canSave: canSave,
            onCancel: nil,
            onConfirm: { submit() }
        )
        .logSubmitterAlerts(submitter)
        .onChange(of: presetId) { _, newId in
            unit = LogMetricPreset.all.first { $0.id == newId }?.unit ?? ""
        }
    }

    private func submit() {
        guard let value, !name.isEmpty else { return }
        let trimmedUnit = unit.logTrimmed
        let data: JSONBody = [
            "name": .string(name),
            "value": .number(value),
            "unit": trimmedUnit.isEmpty ? .null : .string(trimmedUnit),
        ]
        let body: JSONBody = ["kind": "metric", "data": .object(data.compact), "date": life.logDateValue(date)]
        let message = "Logged \(displayName.lowercased()) · \([Fmt.num(value), trimmedUnit].joined(separator: " ").logTrimmed)"
        submitter.post(session.api, "/logs", body.compact) {
            await life.didChange(date: date)
            life.show(Toast(message: message, symbol: LifeKind.metric.symbol, tint: LifeKind.metric.tint))
            onDone()
        }
    }
}
