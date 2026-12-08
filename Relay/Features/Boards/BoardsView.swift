import SwiftUI

/// Navigation values used inside the Boards tab.
enum BoardRoute: Hashable {
    case board(String)
    case card(String)
    case history(String)
}

/// Small formatting helpers shared by the Boards screens.
enum BoardFormat {
    /// Today as "YYYY-MM-DD" in the Relay time zone (falls back to the device's).
    static func today(_ store: SyncStore) -> String {
        let tz = store.logSettings?.effectiveTimezone.flatMap { TimeZone(identifier: $0) } ?? .current
        return RelayDate.day(Date(), in: tz)
    }

    static func isOverdue(_ card: Card, today: String) -> Bool {
        guard let due = card.dueOn, card.completedAt == nil else { return false }
        return due < today
    }
}

/// Boards tab root: the cached list of boards, with pull-to-refresh and "New board".
struct BoardsView: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @State private var path: [BoardRoute] = []
    @State private var showingNewBoard = false

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let syncError = store.syncError {
                    Label(syncError, systemImage: "exclamationmark.icloud")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(store.liveBoards) { board in
                    NavigationLink(value: BoardRoute.board(board.id)) {
                        BoardsListRow(board: board, openCount: openCount(board.id))
                    }
                }
            }
            .overlay {
                if store.liveBoards.isEmpty {
                    EmptyHint(
                        title: store.isSyncing ? "Loading boards…" : "No boards yet",
                        systemImage: "rectangle.split.3x1",
                        message: "Create a board to start tracking cards."
                    )
                }
            }
            .navigationTitle("Boards")
            .refreshable { await refresh() }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingNewBoard = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New board")
                }
            }
            .sheet(isPresented: $showingNewBoard) {
                BoardCreateSheet(onCreated: { id in path.append(.board(id)) })
            }
            .navigationDestination(for: BoardRoute.self) { route in
                switch route {
                case .board(let id): BoardDetailView(boardId: id)
                case .card(let id): CardDetailView(cardId: id)
                case .history(let id): CardHistoryView(cardId: id)
                }
            }
        }
    }

    /// Non-archived cards across the board's live columns.
    private func openCount(_ boardId: String) -> Int {
        store.columns(in: boardId).reduce(0) { total, column in total + store.cards(in: column.id).count }
    }

    private func refresh() async {
        guard let api = session.api else { return }
        await store.sync(api)
    }
}

/// One board in the list.
struct BoardsListRow: View {
    let board: Board
    let openCount: Int

    init(board: Board, openCount: Int) {
        self.board = board
        self.openCount = openCount
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(board.name).font(.headline)
                if !board.description.isEmpty {
                    Text(board.description)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer()
            Text("\(openCount) open")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// An editable column name in the "New board" sheet.
struct BoardDraftColumn: Identifiable {
    let id = UUID()
    var name: String
}

/// "New board": name, description and the starting columns.
struct BoardCreateSheet: View {
    let onCreated: (String) -> Void
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var details = ""
    @State private var draftColumns: [BoardDraftColumn] = ["To do", "Doing", "Done"].map { BoardDraftColumn(name: $0) }
    @State private var saving = false
    @State private var errorMessage: String?

    init(onCreated: @escaping (String) -> Void) {
        self.onCreated = onCreated
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Board") {
                    TextField("Name", text: $name)
                    TextField("Description", text: $details, axis: .vertical)
                        .lineLimit(2...5)
                }
                Section {
                    ForEach($draftColumns) { $column in
                        HStack {
                            TextField("Column name", text: $column.name)
                            Button {
                                removeColumn(column.id)
                            } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove column \(column.name)")
                        }
                    }
                    Button {
                        draftColumns.append(BoardDraftColumn(name: ""))
                    } label: {
                        Label("Add column", systemImage: "plus")
                    }
                } header: {
                    Text("Columns")
                } footer: {
                    Text("In order, left to right. Leave none to get Relay's defaults.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("New board")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Create") { Task { await create() } }
                            .disabled(trimmedName.isEmpty)
                    }
                }
            }
            .errorAlert($errorMessage)
        }
    }

    private func removeColumn(_ id: UUID) {
        draftColumns.removeAll { $0.id == id }
    }

    private func create() async {
        guard let api = session.api else { return }
        saving = true
        defer { saving = false }
        let names = draftColumns
            .map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var payload: JSONBody = ["name": .string(trimmedName)]
        let description = details.trimmingCharacters(in: .whitespacesAndNewlines)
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
