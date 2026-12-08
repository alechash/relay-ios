import Foundation
import SwiftUI

/// Create (`POST /habits`) or edit (`PATCH /habits/{habit}`) a habit.
struct HabitEditorSheet: View {
    let original: HabitStatus?
    let onSaved: () async -> Void

    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(LifeStore.self) private var life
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

    private struct ScheduleOption: Identifiable {
        var id: String
        var title: String
    }

    private static let schedules = [
        ScheduleOption(id: "daily", title: "Daily"),
        ScheduleOption(id: "weekdays", title: "Some days"),
        ScheduleOption(id: "weekly", title: "Weekly"),
    ]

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
        _targetText = State(initialValue: original?.targetValue.map { YouNumber.plain($0) } ?? "")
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
                .listRowBackground(Theme.surface)

                Section {
                    HStack(spacing: Theme.Space.s) {
                        ForEach(Self.schedules) { option in
                            Chip(title: option.title, tint: LifeKind.habit.tint, isSelected: schedule == option.id) {
                                withAnimation(Theme.spring) { schedule = option.id }
                            }
                        }
                    }
                    .padding(.vertical, Theme.Space.xs)
                    if schedule == "weekdays" {
                        weekdayPicker
                    }
                    if schedule == "weekly" {
                        Stepper(value: $timesPerWeek, in: 1...7) {
                            Text("\(timesPerWeek)× a week")
                                .monospacedDigit()
                        }
                    }
                } header: {
                    Text("Schedule")
                } footer: {
                    Text(scheduleFooter)
                }
                .listRowBackground(Theme.surface)

                Section {
                    Toggle("Target per check-in", isOn: $hasTarget.animation(Theme.spring))
                        .tint(LifeKind.habit.tint)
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
                .listRowBackground(Theme.surface)
            }
            .formStyle(.grouped)
            .canvasList()
            .navigationTitle(original == nil ? "New habit" : "Edit habit")
            .inlineTitle()
            .formToolbar(confirm: "Save", isSaving: saving, canSave: canSave, onCancel: { dismiss() }, onConfirm: save)
            .errorAlert($error)
        }
    }

    private var canSave: Bool {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        if schedule == "weekdays" && weekdays.isEmpty { return false }
        return true
    }

    private var scheduleFooter: String {
        switch schedule {
        case "weekdays": return "Due on the days you pick: " + HabitScheduleText.schedule("weekdays", timesPerWeek: nil, weekdays: Array(weekdays)) + "."
        case "weekly": return "Any days, \(timesPerWeek) time\(timesPerWeek == 1 ? "" : "s") a week. Streaks count weeks."
        default: return "Due every day."
        }
    }

    /// S M T W T F S (0 = Sunday … 6 = Saturday).
    private var weekdayPicker: some View {
        HStack(spacing: Theme.Space.s) {
            ForEach(HabitScheduleText.weekOrder, id: \.self) { day in
                dayButton(day)
            }
        }
        .padding(.vertical, Theme.Space.xs)
    }

    private func dayButton(_ day: Int) -> some View {
        let on = weekdays.contains(day)
        let tint = LifeKind.habit.tint
        return Button {
            withAnimation(Theme.spring) {
                if weekdays.contains(day) {
                    weekdays.remove(day)
                } else {
                    weekdays.insert(day)
                }
            }
        } label: {
            Text(HabitScheduleText.initials[day])
                .font(Theme.Typo.metricSmall)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .foregroundStyle(on ? Color.white : Color.primary)
                .background(on ? tint : Theme.raised, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(HabitScheduleText.fullDayNames[day])
        .accessibilityAddTraits(on ? .isSelected : [])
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
            let codes = HabitScheduleText.weekOrder.filter { weekdays.contains($0) }.map { HabitScheduleText.dayCodes[$0] }
            body["weekdays"] = JSONValue(codes)
        }
        body["times_per_week"] = schedule == "weekly" ? JSONValue.number(Double(timesPerWeek)) : JSONValue.null
        if hasTarget {
            guard let target = YouNumber.parse(targetText), target > 0 else {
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
                await life.didChange()
                dismiss()
            } catch {
                if let message = YouErrors.message(error) { self.error = message }
            }
        }
    }
}
