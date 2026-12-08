import SwiftUI

/// The day's journal text and mood. Saving replaces the day's journal (`append: false`), since the
/// editor always holds the whole text. The parent re-creates this view (via `.id`) when the day or
/// the saved journal changes, which resets the fields.
struct LogJournalSection: View {
    let date: String
    let journal: Journal?
    @Binding var error: String?
    let onSaved: () -> Void

    @Environment(Session.self) private var session
    @State private var text: String
    @State private var mood: Int?
    @State private var isSaving = false

    init(date: String, journal: Journal?, error: Binding<String?>, onSaved: @escaping () -> Void) {
        self.date = date
        self.journal = journal
        self._error = error
        self.onSaved = onSaved
        _text = State(initialValue: journal?.text ?? "")
        _mood = State(initialValue: journal?.mood)
    }

    private var hasChanges: Bool { text != (journal?.text ?? "") || mood != journal?.mood }
    /// The server requires some text; a journal can't be emptied from here.
    private var canSave: Bool { hasChanges && !text.logTrimmed.isEmpty && !isSaving }

    var body: some View {
        Section {
            TextEditor(text: $text)
                .frame(minHeight: 120)
                .accessibilityLabel("Journal")
            LabeledContent("Mood") {
                Picker("Mood", selection: $mood) {
                    Text("–").tag(Int?.none)
                    ForEach(1...5, id: \.self) { n in
                        Text("\(n)").tag(Int?.some(n))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            Button {
                save()
            } label: {
                if isSaving {
                    ProgressView()
                } else {
                    Text("Save Journal")
                }
            }
            .disabled(!canSave)
        } header: {
            Text("Journal")
        } footer: {
            if journal != nil {
                Text("Mood: 1 = low, 5 = great. Saving replaces this day's journal.")
            } else {
                Text("Mood: 1 = low, 5 = great.")
            }
        }
    }

    private func save() {
        guard let api = session.api else { return }
        var body: JSONBody = ["date": .string(date), "text": .string(text.logTrimmed), "append": false]
        if let mood { body["mood"] = .number(Double(mood)) }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let _: Ignored = try await api.send("POST", "/journal", body)
                onSaved()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
