import Foundation
import SwiftUI

/// Log water: one tap on a common amount logs it straight away, or enter a custom amount in ml, l,
/// oz or cups. Pushed inside the quick-add sheet.
struct WaterForm: View {
    var date: String?
    var onDone: () -> Void

    @Environment(Session.self) private var session
    @Environment(LifeStore.self) private var life

    @State private var amount: Double?
    @State private var unit = "ml"
    @State private var submitter = LogSubmitter()

    private static let presets: [Double] = [250, 500, 750]
    private static let units = ["ml", "l", "oz", "cup"]

    private var canSave: Bool {
        guard let amount else { return false }
        return amount > 0
    }

    /// Water already logged on the day this form logs to, when loaded.
    private var soFarMl: Double? {
        let day = date ?? life.todayDate
        if let loaded = life.days[day] { return loaded.totals.waterMl }
        if day == life.todayDate { return life.today?.waterMl }
        return nil
    }

    var body: some View {
        Form {
            Section {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.m), count: Self.presets.count),
                    spacing: Theme.Space.m
                ) {
                    ForEach(Self.presets, id: \.self) { ml in
                        Button {
                            log(ml, unit: "ml")
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
                                Text(Fmt.num(ml))
                                    .font(Theme.Typo.metricLarge)
                                    .monospacedDigit()
                                Text("ml")
                                    .font(Theme.Typo.caption)
                            }
                            .padding(.vertical, Theme.Space.s)
                        }
                        .buttonStyle(.relaySecondary(LifeKind.water.tint, fullWidth: true))
                        .disabled(submitter.isSaving)
                        .accessibilityLabel("Log \(Fmt.num(ml)) millilitres")
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } header: {
                Text("Quick add")
            } footer: {
                if let soFarMl, soFarMl > 0 {
                    Text("\(Fmt.num(soFarMl)) ml so far \(date == nil || date == life.todayDate ? "today" : "that day"). One tap logs it.")
                } else {
                    Text("One tap logs it.")
                }
            }

            Section("Custom amount") {
                LogNumberField(title: "Amount", unit: unit, value: $amount)
                ChoiceChips(options: Self.units, selection: $unit, tint: LifeKind.water.tint, title: { $0 })
            }
        }
        .canvasList()
        .navigationTitle("Water")
        .inlineTitle()
        .formToolbar(
            confirm: "Log",
            isSaving: submitter.isSaving,
            canSave: canSave,
            onCancel: nil,
            onConfirm: {
                if let amount, amount > 0 { log(amount, unit: unit) }
            }
        )
        .logSubmitterAlerts(submitter)
    }

    private func log(_ amount: Double, unit: String) {
        let body: JSONBody = ["amount": .number(amount), "unit": .string(unit), "date": life.logDateValue(date)]
        let message = "Logged \(Fmt.num(amount)) \(unit) water"
        submitter.post(session.api, "/logs/water", body.compact) {
            await life.didChange(date: date)
            life.show(Toast(message: message, symbol: LifeKind.water.symbol, tint: LifeKind.water.tint))
            onDone()
        }
    }
}
