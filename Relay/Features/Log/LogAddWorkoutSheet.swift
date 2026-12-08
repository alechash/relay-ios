import SwiftUI

/// One set being written. The server takes `weight` plus a `unit` (kg or lb) and stores `weight_kg`.
struct LogSetDraft: Identifiable, Hashable {
    var id = UUID()
    var reps: Int?
    var weight: Double?
}

struct LogExerciseDraft: Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var sets: [LogSetDraft] = [LogSetDraft()]
}

/// Log a workout: type, duration, optional calories burned, and exercises with sets.
struct LogAddWorkoutSheet: View {
    let context: LogAddContext

    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var type = "strength"
    @State private var title = ""
    @State private var duration: Double?
    @State private var caloriesBurned: Double?
    @State private var weightUnit = "kg"
    @State private var exercises: [LogExerciseDraft] = []
    @State private var submitter = LogSubmitter()

    /// Workout types the server accepts.
    private static let types = ["strength", "cardio", "mobility", "sport", "other"]

    private var namedExercises: [LogExerciseDraft] { exercises.filter { !$0.name.logTrimmed.isEmpty } }

    private var canSave: Bool {
        duration != nil || caloriesBurned != nil || !namedExercises.isEmpty || !title.logTrimmed.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $type) {
                        ForEach(Self.types, id: \.self) { t in
                            Text(t.capitalized).tag(t)
                        }
                    }
                    TextField("Title (optional)", text: $title)
                    LogNumberField(title: "Duration", unit: "min", value: $duration)
                    LogNumberField(title: "Calories burned", unit: "kcal", value: $caloriesBurned)
                }
                if !exercises.isEmpty {
                    Section {
                        Picker("Weight unit", selection: $weightUnit) {
                            Text("kg").tag("kg")
                            Text("lb").tag("lb")
                        }
                        .pickerStyle(.segmented)
                    }
                }
                ForEach($exercises) { $exercise in
                    LogExerciseSection(exercise: $exercise, weightUnit: weightUnit) {
                        exercises.removeAll { $0.id == exercise.id }
                    }
                }
                Section {
                    Button {
                        exercises.append(LogExerciseDraft())
                    } label: {
                        Label("Add Exercise", systemImage: "plus")
                    }
                }
            }
            .navigationTitle("Log Workout")
            .inlineTitle()
            .logSheetToolbar(
                confirm: "Log",
                isSaving: submitter.isSaving,
                canSave: canSave,
                onCancel: { dismiss() },
                onConfirm: { submit() }
            )
        }
        .modifier(LogSubmitterAlerts(submitter: submitter))
    }

    private func exerciseJSON(_ exercise: LogExerciseDraft) -> JSONValue {
        let sets: [JSONValue] = exercise.sets.compactMap { draft -> JSONValue? in
            var o: [String: JSONValue] = [:]
            if let reps = draft.reps { o["reps"] = .number(Double(reps)) }
            if let weight = draft.weight {
                o["weight"] = .number(weight)
                o["unit"] = .string(weightUnit)
            }
            return o.isEmpty ? nil : .object(o)
        }
        return .object(["name": .string(exercise.name.logTrimmed), "sets": .array(sets)])
    }

    private func submit() {
        let t = title.logTrimmed
        var body: JSONBody = [
            "type": .string(type),
            "title": t.isEmpty ? .null : .string(t),
            "duration_min": JSONValue(duration),
            "calories_burned": JSONValue(caloriesBurned),
            "date": context.dateValue,
        ]
        let named = namedExercises
        if !named.isEmpty { body["exercises"] = .array(named.map { exerciseJSON($0) }) }
        submitter.post(session.api, "/logs/workout", body.compact) {
            context.onLogged()
            dismiss()
        }
    }
}

/// One exercise: its name and sets (reps × weight).
struct LogExerciseSection: View {
    @Binding var exercise: LogExerciseDraft
    let weightUnit: String
    let onRemove: () -> Void

    private func number(of draft: LogSetDraft) -> Int {
        (exercise.sets.firstIndex(where: { $0.id == draft.id }) ?? 0) + 1
    }

    var body: some View {
        Section {
            TextField("Exercise (e.g. Bench press)", text: $exercise.name)
            ForEach($exercise.sets) { $draft in
                HStack {
                    Text("Set \(number(of: draft))")
                        .foregroundStyle(.secondary)
                    Spacer()
                    TextField("Reps", value: $draft.reps, format: .number)
                        .multilineTextAlignment(.trailing)
                        .decimalKeyboard()
                        .frame(maxWidth: 70)
                    Text("×").foregroundStyle(.secondary)
                    TextField(weightUnit, value: $draft.weight, format: .number)
                        .multilineTextAlignment(.trailing)
                        .decimalKeyboard()
                        .frame(maxWidth: 80)
                    Text(weightUnit).foregroundStyle(.secondary)
                }
            }
            .onDelete { offsets in
                exercise.sets.remove(atOffsets: offsets)
            }
            HStack {
                Button {
                    // Start from the previous set's values: most sets repeat them.
                    var next = exercise.sets.last ?? LogSetDraft()
                    next.id = UUID()
                    exercise.sets.append(next)
                } label: {
                    Label("Add Set", systemImage: "plus.circle")
                }
                Spacer()
                Button(role: .destructive, action: onRemove) {
                    Label("Remove Exercise", systemImage: "trash")
                        .labelStyle(.iconOnly)
                }
                .accessibilityLabel("Remove exercise")
            }
            .buttonStyle(.borderless)
        }
    }
}
