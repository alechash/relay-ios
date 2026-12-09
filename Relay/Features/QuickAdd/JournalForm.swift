import Foundation
import SwiftUI

/// Write in the day's journal (`POST /journal`) with an optional mood. When the day already has a
/// journal, "Add to today's entry" (append, the default) adds the new words after it and shows the
/// existing text above for context; turning it off edits the whole text, prefilled, and replaces
/// it. Pushed inside the quick-add sheet.
struct JournalForm: View {
    var date: String?
    var onDone: () -> Void

    @Environment(Session.self) private var session
    @Environment(LifeStore.self) private var life

    @State private var text = ""
    @State private var mood: Int?
    @State private var append = true
    @State private var didPrefill = false
    @State private var submitter = LogSubmitter()
    @FocusState private var editorFocused: Bool

    private var day: String { date ?? life.todayDate }
    private var isToday: Bool { day == life.todayDate }

    /// The journal already written for the day, if loaded.
    private var existing: Journal? {
        if let loaded = life.days[day]?.journal { return loaded }
        return isToday ? life.today?.journal : nil
    }

    private var canSave: Bool { !text.logTrimmed.isEmpty }

    var body: some View {
        Form {
            if let existing, append {
                Section {
                    Text(existing.text)
                        .font(Theme.Typo.rowSubtitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(8)
                } header: {
                    Text(isToday ? "Today so far" : "So far")
                }
            }

            Section {
                TextEditor(text: $text)
                    .focused($editorFocused)
                    .frame(minHeight: 180)
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text(existing != nil && append ? "Add a thought…" : "How's the day going?")
                                .foregroundStyle(.tertiary)
                                .padding(.top, Theme.Space.s)
                                .padding(.leading, Theme.Space.xs)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                    .accessibilityLabel("Journal")
            } header: {
                Text(existing != nil && append ? "Add" : "Journal")
            }

            Section {
                JournalMoodPicker(mood: $mood)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            } header: {
                Text("Mood")
            } footer: {
                Text("Optional. Tap again to clear.")
            }

            if existing != nil {
                Section {
                    Toggle(isToday ? "Add to today's entry" : "Add to this day's entry", isOn: $append)
                } footer: {
                    Text(append
                        ? "Your words are added after what's already there."
                        : "Saving replaces this day's journal with the text above.")
                }
            }
        }
        .canvasList()
        .navigationTitle("Journal")
        .inlineTitle()
        .formToolbar(
            confirm: "Save",
            isSaving: submitter.isSaving,
            canSave: canSave,
            onCancel: nil,
            onConfirm: { submit() }
        )
        .logSubmitterAlerts(submitter)
        .onChange(of: append) { _, appending in
            guard let existing else { return }
            if appending {
                if text == existing.text { text = "" }
            } else if text.logTrimmed.isEmpty {
                text = existing.text
            }
        }
        .task {
            await life.loadDay(day)
            if !didPrefill {
                didPrefill = true
                if mood == nil { mood = existing?.mood }
            }
            editorFocused = true
        }
    }

    private func submit() {
        let trimmed = text.logTrimmed
        guard !trimmed.isEmpty else { return }
        editorFocused = false
        var body: JSONBody = [
            "text": .string(trimmed),
            "append": .bool(existing == nil || append),
            "date": life.logDateValue(date),
        ]
        if let mood { body["mood"] = .number(Double(mood)) }
        submitter.post(session.api, "/journal", body.compact, duplicateCheck: false) {
            await life.didChange(date: date)
            life.show(Toast(message: "Journal saved", symbol: LifeKind.journal.symbol, tint: LifeKind.journal.tint))
            onDone()
        }
    }
}

/// The journal form's mood row: the shared `MoodPicker` bound to the form's state.
struct JournalMoodPicker: View {
    @Binding var mood: Int?

    var body: some View {
        MoodPicker(selection: mood) { mood = $0 }
            .padding(.vertical, Theme.Space.xs)
    }
}
