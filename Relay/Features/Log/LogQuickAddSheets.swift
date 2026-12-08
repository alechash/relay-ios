import SwiftUI

/// Log water: one tap for a common amount, or a custom amount in ml, l, oz or cups.
struct LogAddWaterSheet: View {
    let context: LogAddContext

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var amount: Double?
    @State private var unit = "ml"
    @State private var submitter = LogSubmitter()

    private static let quickAmounts = [250, 500, 750]
    private static let units = ["ml", "l", "oz", "cup"]

    private var canSave: Bool {
        guard let amount else { return false }
        return amount > 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Quick Add") {
                    HStack(spacing: 12) {
                        ForEach(Self.quickAmounts, id: \.self) { ml in
                            Button {
                                log(Double(ml), unit: "ml")
                            } label: {
                                Text("\(ml) ml").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(submitter.isSaving)
                        }
                    }
                }
                Section("Custom") {
                    LogNumberField(title: "Amount", unit: unit, value: $amount)
                    Picker("Unit", selection: $unit) {
                        ForEach(Self.units, id: \.self) { u in
                            Text(u).tag(u)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("Log Water")
            .inlineTitle()
            .logSheetToolbar(
                confirm: "Log",
                isSaving: submitter.isSaving,
                canSave: canSave,
                onCancel: { dismiss() },
                onConfirm: {
                    if let amount { log(amount, unit: unit) }
                }
            )
        }
        .presentationDetents([.medium, .large])
        .modifier(LogSubmitterAlerts(submitter: submitter))
    }

    private func log(_ amount: Double, unit: String) {
        let body: JSONBody = ["amount": .number(amount), "unit": .string(unit), "date": context.dateValue]
        submitter.post(session.api, "/logs/water", body.compact) {
            context.onLogged()
            dismiss()
        }
    }
}

/// A body metric preset (the server accepts any name).
struct LogMetricPreset: Identifiable, Hashable {
    let id: String
    let title: String
    let unit: String

    static let all = [
        LogMetricPreset(id: "weight", title: "Weight", unit: "kg"),
        LogMetricPreset(id: "body_fat", title: "Body Fat", unit: "%"),
        LogMetricPreset(id: "resting_hr", title: "Resting HR", unit: "bpm"),
    ]
    static let customId = "custom"
}

/// Log a metric (weight, body fat, resting heart rate, or any custom name) via `POST /logs`.
struct LogAddMetricSheet: View {
    let context: LogAddContext

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var presetId = LogMetricPreset.all[0].id
    @State private var customName = ""
    @State private var value: Double?
    @State private var unit = LogMetricPreset.all[0].unit
    @State private var submitter = LogSubmitter()

    private var name: String {
        presetId == LogMetricPreset.customId ? customName.logTrimmed : presetId
    }

    private var canSave: Bool { !name.isEmpty && value != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Metric", selection: $presetId) {
                        ForEach(LogMetricPreset.all) { preset in
                            Text(preset.title).tag(preset.id)
                        }
                        Text("Custom").tag(LogMetricPreset.customId)
                    }
                    if presetId == LogMetricPreset.customId {
                        TextField("Name (e.g. waist)", text: $customName)
                    }
                }
                Section {
                    LogNumberField(title: "Value", value: $value)
                    TextField("Unit (optional)", text: $unit)
                }
            }
            .navigationTitle("Log Metric")
            .inlineTitle()
            .logSheetToolbar(
                confirm: "Log",
                isSaving: submitter.isSaving,
                canSave: canSave,
                onCancel: { dismiss() },
                onConfirm: { submit() }
            )
            .onChange(of: presetId) { _, newId in
                unit = LogMetricPreset.all.first { $0.id == newId }?.unit ?? ""
            }
        }
        .presentationDetents([.medium, .large])
        .modifier(LogSubmitterAlerts(submitter: submitter))
    }

    private func submit() {
        guard let value else { return }
        let trimmedUnit = unit.logTrimmed
        let data: JSONBody = [
            "name": .string(name),
            "value": .number(value),
            "unit": trimmedUnit.isEmpty ? .null : .string(trimmedUnit),
        ]
        let body: JSONBody = ["kind": "metric", "data": .object(data.compact), "date": context.dateValue]
        submitter.post(session.api, "/logs", body.compact) {
            context.onLogged()
            dismiss()
        }
    }
}
