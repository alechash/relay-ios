import Foundation
import SwiftUI

/// Life-log targets, time zone and the agent auto-approve switch (`GET` / `PATCH /logs/settings`).
struct TargetsScreen: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(LifeStore.self) private var life
    @Environment(\.dismiss) private var dismiss

    /// One editable target: its key, icon and tint.
    struct Target: Identifiable {
        var key: String
        var symbol: String
        var tint: Color
        var id: String { key }
    }

    static let nutrition: [Target] = [
        Target(key: "calories", symbol: "flame.fill", tint: LifeKind.food.tint),
        Target(key: "protein_g", symbol: "bolt.fill", tint: LifeKind.food.tint),
        Target(key: "carbs_g", symbol: "leaf.fill", tint: LifeKind.food.tint),
        Target(key: "fat_g", symbol: "circle.hexagongrid.fill", tint: LifeKind.food.tint),
        Target(key: "fiber_g", symbol: "carrot.fill", tint: LifeKind.food.tint),
        Target(key: "sugar_g", symbol: "cube.fill", tint: LifeKind.food.tint),
        Target(key: "sodium_mg", symbol: "aqi.low", tint: LifeKind.food.tint),
    ]
    static let hydration: [Target] = [
        Target(key: "water_ml", symbol: LifeKind.water.symbol, tint: LifeKind.water.tint),
    ]
    static let training: [Target] = [
        Target(key: "workouts_per_week", symbol: LifeKind.workout.symbol, tint: LifeKind.workout.tint),
        Target(key: "workout_minutes_per_week", symbol: "timer", tint: LifeKind.workout.tint),
    ]
    static var targetKeys: [String] { (nutrition + hydration + training).map(\.key) }

    @State private var loaded: LogSettings?
    @State private var targetText: [String: String] = [:]
    @State private var timezone = ""
    @State private var autoApprove = false
    @State private var saving = false
    @State private var error: String?

    init() {}

    private var isHuman: Bool { session.me?.actor.kind != "agent" }

    var body: some View {
        Form {
            if loaded == nil {
                Section {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                }
                .listRowBackground(Theme.surface)
            } else {
                targetSection("Nutrition", Self.nutrition, footer: "Daily targets. Leave a field empty to remove that target.")
                targetSection("Hydration", Self.hydration, footer: nil)
                targetSection("Training", Self.training, footer: "Weekly targets.")

                Section {
                    NavigationLink {
                        TargetsTimeZonePicker(selection: $timezone)
                    } label: {
                        HStack(spacing: Theme.Space.m) {
                            IconBadge("globe", tint: Theme.accent, size: .small)
                            Text("Time zone")
                            Spacer(minLength: Theme.Space.s)
                            Text(timezone.isEmpty ? "Not set (UTC)" : timezone.replacingOccurrences(of: "_", with: " "))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    if timezone != TimeZone.current.identifier {
                        Button("Use this device's (\(TimeZone.current.identifier.replacingOccurrences(of: "_", with: " ")))") {
                            timezone = TimeZone.current.identifier
                        }
                    }
                } header: {
                    Text("Time zone")
                } footer: {
                    Text("Entries are grouped into days in this time zone.")
                }
                .listRowBackground(Theme.surface)

                Section {
                    Toggle(isOn: $autoApprove) {
                        HStack(spacing: Theme.Space.m) {
                            IconBadge("sparkles", tint: Theme.agent, size: .small)
                            Text("Auto-approve agent log entries")
                        }
                    }
                    .tint(Theme.agent)
                    .disabled(!isHuman)
                } header: {
                    Text("Agents")
                } footer: {
                    Text("When off, the food, water, workouts and other entries your agents log wait in your Inbox for your sign-off. When on, they're approved automatically.")
                }
                .listRowBackground(Theme.surface)
            }
        }
        .formStyle(.grouped)
        .canvasList()
        .navigationTitle("Targets & time zone")
        .inlineTitle()
        .formToolbar(confirm: "Save", isSaving: saving, canSave: loaded != nil, onCancel: nil) {
            Task { await save() }
        }
        .task {
            if loaded == nil { await load() }
        }
        .errorAlert($error)
    }

    private func targetSection(_ title: String, _ targets: [Target], footer: String?) -> some View {
        Section {
            ForEach(targets) { target in
                HStack(spacing: Theme.Space.m) {
                    IconBadge(target.symbol, tint: target.tint, size: .small)
                    Text(Fmt.nutrient(target.key))
                    Spacer(minLength: Theme.Space.s)
                    TextField("None", text: binding(for: target.key))
                        .multilineTextAlignment(.trailing)
                        .decimalKeyboard()
                        .monospacedDigit()
                        .frame(maxWidth: 110)
                    Text(Fmt.unit(target.key))
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 34, alignment: .leading)
                }
            }
        } header: {
            Text(title)
        } footer: {
            if let footer { Text(footer) }
        }
        .listRowBackground(Theme.surface)
    }

    private func binding(for key: String) -> Binding<String> {
        Binding(get: { targetText[key] ?? "" }, set: { targetText[key] = $0 })
    }

    // MARK: - Loading

    private func apply(_ s: LogSettings) {
        loaded = s
        var text: [String: String] = [:]
        for key in Self.targetKeys {
            if let v = s.targets[key] { text[key] = Self.format(v) }
        }
        targetText = text
        timezone = s.timezone ?? ""
        autoApprove = s.agentAutoApprove
    }

    private func load() async {
        guard let api = session.api else { return }
        do {
            let s: LogSettings = try await api.get("/logs/settings")
            apply(s)
        } catch {
            if LifeStore.isCancellation(error) { return }
            if let cached = store.logSettings { apply(cached) }
            self.error = error.localizedDescription
        }
    }

    // MARK: - Saving

    private func save() async {
        guard let api = session.api, let loaded else { return }
        var targets: [String: JSONValue] = [:]
        for key in Self.targetKeys {
            let raw = (targetText[key] ?? "").trimmingCharacters(in: .whitespaces)
            if raw.isEmpty {
                targets[key] = JSONValue.null
                continue
            }
            guard let v = Self.parse(raw), v >= 0 else {
                error = "\(Fmt.nutrient(key)) must be a number (0 or more), or empty for no target."
                return
            }
            targets[key] = JSONValue.number(v)
        }

        var body: JSONBody = ["targets": JSONValue.object(targets)]
        let newTimezone = timezone.trimmingCharacters(in: .whitespaces)
        if newTimezone != (loaded.timezone ?? "") {
            body["timezone"] = newTimezone.isEmpty ? JSONValue.null : JSONValue.string(newTimezone)
        }
        if autoApprove != loaded.agentAutoApprove {
            body["agent_auto_approve"] = JSONValue.bool(autoApprove)
        }

        saving = true
        defer { saving = false }
        do {
            let updated: LogSettings = try await api.send("PATCH", "/logs/settings", body)
            store.setLogSettings(updated)
            apply(updated)
            life.show(Toast(message: "Targets saved", symbol: "checkmark.circle.fill", tint: Theme.positive))
            await life.didChange()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: - Number text

    private static func format(_ v: Double) -> String {
        v.formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
    }

    /// Accepts the device locale's decimal separator ("1,5") as well as "1.5".
    private static func parse(_ s: String) -> Double? {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale.current
        if let n = formatter.number(from: s) { return n.doubleValue }
        return Double(s.replacingOccurrences(of: ",", with: "."))
    }
}

/// Searchable list of IANA time zones.
struct TargetsTimeZonePicker: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var identifiers: [String] {
        let all = TimeZone.knownTimeZoneIdentifiers
        if query.isEmpty { return all }
        return all.filter { $0.localizedCaseInsensitiveContains(query) || $0.replacingOccurrences(of: "_", with: " ").localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        List {
            if query.isEmpty {
                Section {
                    Button {
                        selection = TimeZone.current.identifier
                        dismiss()
                    } label: {
                        row("This device: " + TimeZone.current.identifier.replacingOccurrences(of: "_", with: " "), symbol: "location.fill", selected: false)
                    }
                }
                .listRowBackground(Theme.surface)
            }
            Section {
                ForEach(identifiers, id: \.self) { id in
                    Button {
                        selection = id
                        dismiss()
                    } label: {
                        row(id.replacingOccurrences(of: "_", with: " "), symbol: nil, selected: id == selection)
                    }
                }
            }
            .listRowBackground(Theme.surface)
        }
        .groupedList()
        .canvasList()
        .searchable(text: $query, prompt: "Search time zones")
        .navigationTitle("Time zone")
        .inlineTitle()
    }

    private func row(_ title: String, symbol: String?, selected: Bool) -> some View {
        HStack(spacing: Theme.Space.m) {
            if let symbol {
                Image(systemName: symbol)
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            }
            Text(title)
                .foregroundStyle(Color.primary)
            Spacer(minLength: Theme.Space.s)
            if selected {
                Image(systemName: "checkmark")
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel("Selected")
            }
        }
        .contentShape(Rectangle())
    }
}
