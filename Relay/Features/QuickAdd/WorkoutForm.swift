import Foundation
import SwiftUI

/// One set being written. Strength-style sets send `weight` plus a `unit` (kg or lb; the server
/// stores `weight_kg`) and whole-number `reps`; cardio sets send `duration_s` and `distance_m`.
struct LogSetDraft: Identifiable, Hashable {
    var id = UUID()
    var reps: Int?
    var weight: Double?
    var minutes: Double?
    var distanceKm: Double?
}

struct LogExerciseDraft: Identifiable, Hashable {
    var id = UUID()
    var name = ""
    var sets: [LogSetDraft] = [LogSetDraft()]
}

/// Workout types the server accepts.
enum LogWorkoutType {
    static let all = ["strength", "cardio", "mobility", "sport", "other"]

    static func symbol(_ type: String) -> String {
        switch type {
        case "strength": return "dumbbell.fill"
        case "cardio": return "figure.run"
        case "mobility": return "figure.cooldown"
        case "sport": return "sportscourt.fill"
        default: return "ellipsis"
        }
    }
}

/// Log a workout: type, title, duration, optional calories burned, and exercises with sets.
/// Pushed inside the quick-add sheet.
struct WorkoutForm: View {
    var date: String?
    var onDone: () -> Void

    @Environment(Session.self) private var session
    @Environment(LifeStore.self) private var life

    @State private var type = "strength"
    @State private var title = ""
    @State private var duration: Double?
    @State private var caloriesBurned: Double?
    @State private var weightUnit = "kg"
    @State private var exercises: [LogExerciseDraft] = []
    @State private var submitter = LogSubmitter()

    private var isCardio: Bool { type == "cardio" }

    private var namedExercises: [LogExerciseDraft] { exercises.filter { !$0.name.logTrimmed.isEmpty } }

    private var canSave: Bool {
        duration != nil || caloriesBurned != nil || !namedExercises.isEmpty || !title.logTrimmed.isEmpty
    }

    private func number(of exercise: LogExerciseDraft) -> Int {
        (exercises.firstIndex(where: { $0.id == exercise.id }) ?? 0) + 1
    }

    var body: some View {
        Form {
            Section("Type") {
                ChoiceChips(
                    options: LogWorkoutType.all,
                    selection: $type,
                    tint: LifeKind.workout.tint,
                    title: { $0.capitalized },
                    symbol: { LogWorkoutType.symbol($0) }
                )
            }

            Section("Details") {
                TextField("Title (e.g. Push day)", text: $title)
                LogNumberField(title: "Duration", unit: "min", value: $duration)
                LogNumberField(title: "Calories burned", unit: "kcal", value: $caloriesBurned)
            }

            if !exercises.isEmpty, !isCardio {
                Section("Weights in") {
                    ChoiceChips(options: ["kg", "lb"], selection: $weightUnit, tint: LifeKind.workout.tint, title: { $0 })
                }
            }

            ForEach($exercises) { $exercise in
                WorkoutExerciseSection(
                    exercise: $exercise,
                    number: number(of: exercise),
                    isCardio: isCardio,
                    weightUnit: weightUnit,
                    onRemove: {
                        withAnimation(Theme.animation) { exercises.removeAll { $0.id == exercise.id } }
                    }
                )
            }

            Section {
                Button {
                    withAnimation(Theme.animation) { exercises.append(LogExerciseDraft()) }
                } label: {
                    Label(isCardio ? "Add Activity" : "Add Exercise", systemImage: "plus")
                }
            } footer: {
                AgentTip(text: "Tip: tell your agent about your workout — it can log the details for you.")
            }
        }
        .canvasList()
        .navigationTitle("Workout")
        .inlineTitle()
        .formToolbar(
            confirm: "Log",
            isSaving: submitter.isSaving,
            canSave: canSave,
            onCancel: nil,
            onConfirm: { submit() }
        )
        .logSubmitterAlerts(submitter)
    }

    private func setJSON(_ draft: LogSetDraft) -> JSONValue? {
        var o: [String: JSONValue] = [:]
        if isCardio {
            if let minutes = draft.minutes { o["duration_s"] = .number((minutes * 60).rounded()) }
            if let km = draft.distanceKm { o["distance_m"] = .number((km * 1000).rounded()) }
        } else {
            if let reps = draft.reps { o["reps"] = .number(Double(reps)) }
            if let weight = draft.weight {
                o["weight"] = .number(weight)
                o["unit"] = .string(weightUnit)
            }
        }
        return o.isEmpty ? nil : .object(o)
    }

    private func exerciseJSON(_ exercise: LogExerciseDraft) -> JSONValue {
        .object(["name": .string(exercise.name.logTrimmed), "sets": .array(exercise.sets.compactMap { setJSON($0) })])
    }

    private func submit() {
        let t = title.logTrimmed
        var body: JSONBody = [
            "type": .string(type),
            "title": t.isEmpty ? .null : .string(t),
            "duration_min": JSONValue(duration),
            "calories_burned": JSONValue(caloriesBurned),
            "date": life.logDateValue(date),
        ]
        let named = namedExercises
        if !named.isEmpty { body["exercises"] = .array(named.map { exerciseJSON($0) }) }
        let message = t.isEmpty ? "Logged \(type) workout" : "Logged \(t)"
        submitter.post(session.api, "/logs/workout", body.compact) {
            await life.didChange(date: date)
            life.show(Toast(message: message, symbol: LifeKind.workout.symbol, tint: LifeKind.workout.tint))
            onDone()
        }
    }
}

/// One exercise: its name and compact set rows (reps × weight, or time and distance for cardio).
struct WorkoutExerciseSection: View {
    @Binding var exercise: LogExerciseDraft
    let number: Int
    let isCardio: Bool
    let weightUnit: String
    let onRemove: () -> Void

    private func setNumber(of draft: LogSetDraft) -> Int {
        (exercise.sets.firstIndex(where: { $0.id == draft.id }) ?? 0) + 1
    }

    var body: some View {
        Section {
            TextField(isCardio ? "Activity (e.g. Run)" : "Exercise (e.g. Bench press)", text: $exercise.name)
            ForEach($exercise.sets) { $draft in
                HStack(spacing: Theme.Space.s) {
                    Text("\(setNumber(of: draft))")
                        .font(Theme.Typo.metricSmall)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .accessibilityLabel("Set \(setNumber(of: draft))")
                    if isCardio {
                        WorkoutSetWell(unit: "min") {
                            TextField("0", value: $draft.minutes, format: .number).decimalKeyboard()
                        }
                        WorkoutSetWell(unit: "km") {
                            TextField("0", value: $draft.distanceKm, format: .number).decimalKeyboard()
                        }
                    } else {
                        WorkoutSetWell(unit: "reps") {
                            TextField("0", value: $draft.reps, format: .number).integerKeyboard()
                        }
                        Text("×").foregroundStyle(.secondary).accessibilityHidden(true)
                        WorkoutSetWell(unit: weightUnit) {
                            TextField("0", value: $draft.weight, format: .number).decimalKeyboard()
                        }
                    }
                }
            }
            .onDelete { offsets in
                exercise.sets.remove(atOffsets: offsets)
            }
            HStack {
                Button {
                    // Start from the previous set's numbers: most sets repeat them.
                    var next = exercise.sets.last ?? LogSetDraft()
                    next.id = UUID()
                    withAnimation(Theme.animation) { exercise.sets.append(next) }
                } label: {
                    Label("Add Set", systemImage: "plus.circle")
                }
                Spacer()
                Button(role: .destructive, action: onRemove) {
                    Label(isCardio ? "Remove Activity" : "Remove Exercise", systemImage: "trash")
                        .labelStyle(.iconOnly)
                }
            }
            .buttonStyle(.borderless)
        } header: {
            Text(isCardio ? "Activity \(number)" : "Exercise \(number)")
        } footer: {
            if exercise.sets.count > 1 {
                Text("Swipe a set to remove it.")
            }
        }
    }
}

/// A small inset field for one number in a set row, with its unit.
private struct WorkoutSetWell<Field: View>: View {
    let unit: String
    @ViewBuilder var field: () -> Field

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            field()
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .accessibilityLabel(unit)
            Text(unit)
                .font(Theme.Typo.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .raisedWell(padding: Theme.Space.s)
    }
}
