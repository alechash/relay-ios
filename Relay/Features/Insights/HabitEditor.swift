import SwiftUI

/// Create (`POST /habits`) or edit (`PATCH /habits/{habit}`) a habit.
struct InsightsHabitEditor: View {
    let original: HabitStatus?
    let onSaved: () async -> Void

    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var details: String
    @State private var schedule: String
    @State private var weekdays: Set<Int>
    @State private var timesPerWeek: Int
    @State private var hasTarget: Bool
    @State private var targetText: String
    @State private var unit: String
    @State private var saving = false
    @State private var error: String?

    init(original: HabitStatus?, onSaved: @escaping () async -> Void) {
        self.original = original
        self.onSaved = onSaved
        _name = State(initialValue: original?.name ?? "")
        _details = State(initialValue: original?.description ?? "")
        _schedule = State(initialValue: original?.schedule ?? "daily")
        let savedDays = original?.weekdays ?? []
        _weekdays = State(initialValue: Set(savedDays.isEmpty ? [1, 2, 3, 4, 5] : savedDays))
        _timesPerWeek = State(initialValue: original?.timesPerWeek ?? 3)
        _hasTarget = State(initialValue: original?.targetValue != nil)
        _targetText = State(initialValue: original?.targetValue.map { InsightsNumber.plain($0) } ?? "")
        _unit = State(initialValue: original?.unit ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Description (optional)", text: $details, axis: .vertical)
                        .lineLimit(1...4)
                }
                Section {
                    Picker("Schedule", selection: $schedule) {
                        Text("Every day").tag("daily")
                        Text("Some days of the week").tag("weekdays")
                        Text("Times per week").tag("weekly")
                    }
                    if schedule == "weekdays" {
                        weekdayPicker
                    }
                    if schedule == "weekly" {
                        Stepper(value: $timesPerWeek, in: 1...7) {
                            Text("\(timesPerWeek)× per week")
                        }
                    }
                } header: {
                    Text("Schedule")
                }
                Section {
                    Toggle("Target per check-in", isOn: $hasTarget)
                    if hasTarget {
                        TextField("Target (e.g. 8)", text: $targetText)
                            .decimalKeyboard()
                        TextField("Unit (e.g. glasses)", text: $unit)
                    }
                } header: {
                    Text("Target")
                } footer: {
                    Text("With a target, checking in asks for a value; reaching the target counts as done.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(original == nil ? "New habit" : "Edit habit")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Save") { save() }
                            .disabled(!canSave)
                    }
                }
            }
            .errorAlert($error)
        }
    }

    private var canSave: Bool {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        if schedule == "weekdays" && weekdays.isEmpty { return false }
        return true
    }

    private var weekdayPicker: some View {
        HStack(spacing: 6) {
            ForEach(InsightsHabitText.weekOrder, id: \.self) { day in
                dayButton(day)
            }
        }
        .padding(.vertical, 2)
    }

    private func dayButton(_ day: Int) -> some View {
        let on = weekdays.contains(day)
        return Button {
            if weekdays.contains(day) {
                weekdays.remove(day)
            } else {
                weekdays.insert(day)
            }
        } label: {
            Text(String(InsightsHabitText.dayNames[day].prefix(2)))
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(on ? Color.accentColor : Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(on ? Color.white : Color.primary)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(InsightsHabitText.fullDayNames[day])
        .accessibilityValue(on ? "Selected" : "Not selected")
    }

    private func save() {
        guard let api = session.api else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var body: JSONBody = [
            "name": .string(trimmed),
            "description": .string(details),
            "schedule": .string(schedule),
        ]
        if schedule == "weekdays" {
            let codes = InsightsHabitText.weekOrder.filter { weekdays.contains($0) }.map { InsightsHabitText.dayCodes[$0] }
            body["weekdays"] = JSONValue(codes)
        }
        body["times_per_week"] = schedule == "weekly" ? JSONValue.number(Double(timesPerWeek)) : JSONValue.null
        if hasTarget {
            guard let target = InsightsNumber.parse(targetText), target > 0 else {
                error = "The target must be a number above zero."
                return
            }
            body["target_value"] = JSONValue.number(target)
            let u = unit.trimmingCharacters(in: .whitespacesAndNewlines)
            body["unit"] = u.isEmpty ? JSONValue.null : JSONValue.string(u)
        } else {
            body["target_value"] = JSONValue.null
            body["unit"] = JSONValue.null
        }

        saving = true
        Task {
            defer { saving = false }
            do {
                let habit: Habit
                if let original {
                    habit = try await api.send("PATCH", "/habits/\(original.id)", body)
                } else {
                    habit = try await api.send("POST", "/habits", body)
                }
                store.upsert(habit)
                await onSaved()
                dismiss()
            } catch {
                if let message = InsightsErrors.message(error) { self.error = message }
            }
        }
    }
}
