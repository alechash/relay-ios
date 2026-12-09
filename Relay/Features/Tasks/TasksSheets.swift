import Foundation
import SwiftUI

/// "New card": title, notes, where it goes (board and column) and optional priority and due date.
struct TasksNewCardSheet: View {
    let onCreated: (Card) -> Void
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var details = ""
    @State private var boardId: String
    @State private var columnId = ""
    @State private var priority = "none"
    @State private var hasDue = false
    @State private var dueDate = Date()
    @State private var saving = false
    @State private var errorMessage: String?

    init(boardId: String?, onCreated: @escaping (Card) -> Void) {
        self.onCreated = onCreated
        self._boardId = State(initialValue: boardId ?? "")
    }

    private var trimmedTitle: String { TasksFormat.trimmed(title) }
    private var columns: [Column] { store.columns(in: boardId) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What needs doing?", text: $title, axis: .vertical)
                        .font(Theme.Typo.rowTitle)
                        .lineLimit(1...4)
                    TextField("Notes", text: $details, axis: .vertical)
                        .lineLimit(3...8)
                }
                .listRowBackground(Theme.surface)

                Section("Where") {
                    if store.liveBoards.count > 1 {
                        Picker("Board", selection: $boardId) {
                            ForEach(store.liveBoards) { board in
                                Text(board.name).tag(board.id)
                            }
                        }
                    }
                    Picker("Column", selection: $columnId) {
                        ForEach(columns) { column in
                            Text(column.name).tag(column.id)
                        }
                    }
                }
                .listRowBackground(Theme.surface)

                Section("Details") {
                    Picker("Priority", selection: $priority) {
                        ForEach(priorities, id: \.self) { p in
                            Text(TasksFormat.priorityTitle(p)).tag(p)
                        }
                    }
                    Toggle("Due date", isOn: $hasDue.animation(Theme.animation))
                    if hasDue {
                        DatePicker("Due", selection: $dueDate, displayedComponents: .date)
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .formStyle(.grouped)
            .canvasList()
            .navigationTitle("New card")
            .inlineTitle()
            .formToolbar(
                confirm: "Add",
                isSaving: saving,
                canSave: !trimmedTitle.isEmpty && !columnId.isEmpty,
                onCancel: { dismiss() },
                onConfirm: { Task { await create() } }
            )
            .onChange(of: boardId, initial: true) { pickColumn() }
            .errorAlert($errorMessage)
        }
    }

    /// Keeps the column inside the chosen board, defaulting to its first open column.
    private func pickColumn() {
        if boardId.isEmpty, let first = store.liveBoards.first { boardId = first.id }
        let available = columns
        if !available.contains(where: { $0.id == columnId }) {
            columnId = (available.first { !$0.isDone } ?? available.first)?.id ?? ""
        }
    }

    private func create() async {
        guard let api = session.api, !trimmedTitle.isEmpty, !columnId.isEmpty else { return }
        saving = true
        defer { saving = false }
        var payload: JSONBody = [
            "board_id": .string(boardId),
            "column_id": .string(columnId),
            "title": .string(trimmedTitle),
        ]
        let notes = TasksFormat.trimmed(details)
        if !notes.isEmpty { payload["description"] = .string(notes) }
        if priority != "none" { payload["priority"] = .string(priority) }
        if hasDue { payload["due_on"] = .string(RelayDate.day(dueDate)) }
        let request = payload
        do {
            let card: Card = try await api.send("POST", "/cards", request)
            store.upsert(card)
            Task { await store.sync(api) }
            dismiss()
            onCreated(card)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// An editable column name in the "New board" sheet.
struct TasksDraftColumn: Identifiable {
    let id = UUID()
    var name: String
}

/// "New board": name, description and the starting columns.
struct TasksNewBoardSheet: View {
    let onCreated: (String) -> Void
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var details = ""
    @State private var draftColumns: [TasksDraftColumn] = ["To do", "Doing", "Done"].map { TasksDraftColumn(name: $0) }
    @State private var saving = false
    @State private var errorMessage: String?

    init(onCreated: @escaping (String) -> Void) {
        self.onCreated = onCreated
    }

    private var trimmedName: String { TasksFormat.trimmed(name) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Board") {
                    TextField("Name", text: $name)
                    TextField("Description", text: $details, axis: .vertical)
                        .lineLimit(2...5)
                }
                .listRowBackground(Theme.surface)

                Section {
                    ForEach($draftColumns) { $column in
                        HStack(spacing: Theme.Space.m) {
                            TextField("Column name", text: $column.name)
                            Button {
                                removeColumn(column.id)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(Theme.danger)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove column \(column.name)")
                        }
                    }
                    Button {
                        withAnimation(Theme.animation) { draftColumns.append(TasksDraftColumn(name: "")) }
                    } label: {
                        Label("Add column", systemImage: "plus")
                    }
                } header: {
                    Text("Columns")
                } footer: {
                    Text("In order, left to right. Leave none to get Relay's defaults.")
                }
                .listRowBackground(Theme.surface)
            }
            .formStyle(.grouped)
            .canvasList()
            .navigationTitle("New board")
            .inlineTitle()
            .formToolbar(
                confirm: "Create",
                isSaving: saving,
                canSave: !trimmedName.isEmpty,
                onCancel: { dismiss() },
                onConfirm: { Task { await create() } }
            )
            .errorAlert($errorMessage)
        }
    }

    private func removeColumn(_ id: UUID) {
        withAnimation(Theme.animation) { draftColumns.removeAll { $0.id == id } }
    }

    private func create() async {
        guard let api = session.api, !trimmedName.isEmpty else { return }
        saving = true
        defer { saving = false }
        let names = draftColumns
            .map { TasksFormat.trimmed($0.name) }
            .filter { !$0.isEmpty }
        var payload: JSONBody = ["name": .string(trimmedName)]
        let description = TasksFormat.trimmed(details)
        if !description.isEmpty { payload["description"] = .string(description) }
        if !names.isEmpty { payload["columns"] = .array(names.map { JSONValue.string($0) }) }
        let request = payload
        do {
            let board: Board = try await api.send("POST", "/boards", request)
            store.upsert(board)
            await store.sync(api)
            dismiss()
            onCreated(board.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
