import Foundation
import SwiftUI

/// Life-log targets, time zone and the agent auto-approve switch (`GET` / `PATCH /logs/settings`).
struct SettingsLogView: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    static let targetKeys = ["calories", "protein_g", "carbs_g", "fat_g", "fiber_g", "water_ml", "workouts_per_week", "workout_minutes_per_week"]

    @State private var loaded: LogSettings?
    @State private var targetText: [String: String] = [:]
    @State private var timezone = ""
    @State private var autoApprove = false
    @State private var saving = false
    @State private var error: String?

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
            } else {
                Section {
                    ForEach(Self.targetKeys, id: \.self) { key in
                        HStack {
                            Text(Fmt.nutrient(key))
                            Spacer()
                            TextField("None", text: binding(for: key))
                                .multilineTextAlignment(.trailing)
                                .decimalKeyboard()
                                .frame(maxWidth: 110)
                            Text(Fmt.unit(key))
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 34, alignment: .leading)
                        }
                    }
                } header: {
                    Text("Targets")
                } footer: {
                    Text("Daily targets, except the two weekly workout ones. Leave a field empty to remove that target.")
                }

                Section {
                    NavigationLink {
                        SettingsTimeZonePicker(selection: $timezone)
                    } label: {
                        LabeledContent("Time zone", value: timezone.isEmpty ? "Not set (UTC)" : timezone)
                    }
                    Button("Use this device's (\(TimeZone.current.identifier))") {
                        timezone = TimeZone.current.identifier
                    }
                    .disabled(timezone == TimeZone.current.identifier)
                } header: {
                    Text("Time zone")
                } footer: {
                    Text("Entries are grouped into days in this time zone.")
                }

                Section {
                    Toggle("Agent log entries skip sign-off", isOn: $autoApprove)
                        .disabled(!isHuman)
                } footer: {
                    Text("When on, food, water, workouts and other log entries made by agents are approved automatically instead of waiting in Sign-off.")
                }
            }
        }
        .navigationTitle("Targets & time zone")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if saving {
                    ProgressView()
                } else {
                    Button("Save") { Task { await save() } }
                        .disabled(loaded == nil)
                }
            }
        }
        .task {
            if loaded == nil { await load() }
        }
        .errorAlert($error)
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
            if error is CancellationError { return }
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
struct SettingsTimeZonePicker: View {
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
                Button {
                    selection = TimeZone.current.identifier
                    dismiss()
                } label: {
                    row("This device: " + TimeZone.current.identifier, selected: false)
                }
            }
            ForEach(identifiers, id: \.self) { id in
                Button {
                    selection = id
                    dismiss()
                } label: {
                    row(id.replacingOccurrences(of: "_", with: " "), selected: id == selection)
                }
            }
        }
        .searchable(text: $query, prompt: "Search time zones")
        .navigationTitle("Time zone")
        .inlineTitle()
    }

    private func row(_ title: String, selected: Bool) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(Color.primary)
            Spacer()
            if selected {
                Image(systemName: "checkmark")
                    .foregroundStyle(.tint)
                    .accessibilityLabel("Selected")
            }
        }
        .contentShape(Rectangle())
    }
}
