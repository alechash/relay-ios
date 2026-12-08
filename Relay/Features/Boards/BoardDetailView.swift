import SwiftUI

/// One board: its columns side by side in a horizontally paging scroll view.
struct BoardDetailView: View {
    let boardId: String
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @State private var errorMessage: String?

    init(boardId: String) {
        self.boardId = boardId
    }

    var body: some View {
        let columns = store.columns(in: boardId)
        Group {
            if columns.isEmpty {
                EmptyHint(
                    title: "No columns",
                    systemImage: "rectangle.split.3x1",
                    message: "This board has no columns yet, or it hasn't synced."
                )
            } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(columns) { column in
                            BoardColumnView(column: column, allColumns: columns, errorMessage: $errorMessage)
                                .containerRelativeFrame(.horizontal) { length, _ in
                                    min(length * 0.85, 380)
                                }
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, 16, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
            }
        }
        .navigationTitle(store.boards[boardId]?.name ?? "Board")
        .inlineTitle()
        .refreshable { await refresh() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if store.isSyncing {
                    ProgressView()
                } else {
                    Button {
                        Task { await refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Refresh board")
                }
            }
        }
        .errorAlert($errorMessage)
    }

    private func refresh() async {
        guard let api = session.api else { return }
        await store.sync(api)
    }
}

/// A column: header, its cards (tap to open, long-press for actions, drag to another column)
/// and a quick-add field.
struct BoardColumnView: View {
    let column: Column
    let allColumns: [Column]
    @Binding var errorMessage: String?
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @State private var newTitle = ""
    @State private var adding = false
    @State private var dropTargeted = false

    init(column: Column, allColumns: [Column], errorMessage: Binding<String?>) {
        self.column = column
        self.allColumns = allColumns
        self._errorMessage = errorMessage
    }

    private var trimmedTitle: String { newTitle.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let cards = store.cards(in: column.id)
        let today = BoardFormat.today(store)
        VStack(alignment: .leading, spacing: 8) {
            BoardColumnHeader(column: column, count: cards.count)
            ScrollView(.vertical) {
                LazyVStack(spacing: 8) {
                    ForEach(cards) { card in
                        NavigationLink(value: BoardRoute.card(card.id)) {
                            BoardCardRow(card: card, today: today)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { cardMenu(for: card) }
                        .draggable(card.id)
                    }
                    if cards.isEmpty {
                        Text("No cards")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                    }
                }
                .padding(.vertical, 2)
            }
            quickAdd
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            dropTargeted ? Color.accentColor.opacity(0.15) : Color.secondary.opacity(0.08),
            in: RoundedRectangle(cornerRadius: 14)
        )
        .dropDestination(
            for: String.self,
            action: { (ids: [String], _: CGPoint) -> Bool in
                handleDrop(ids)
            },
            isTargeted: { targeted in
                dropTargeted = targeted
            }
        )
    }

    private var quickAdd: some View {
        HStack(spacing: 8) {
            TextField("Add a card", text: $newTitle)
                .textFieldStyle(.roundedBorder)
                .onSubmit { addCard() }
                .disabled(adding)
            if adding {
                ProgressView()
            } else {
                Button {
                    addCard()
                } label: {
                    Image(systemName: "plus.circle.fill").font(.title3)
                }
                .buttonStyle(.borderless)
                .disabled(trimmedTitle.isEmpty)
                .accessibilityLabel("Add card to \(column.name)")
            }
        }
    }

    @ViewBuilder
    private func cardMenu(for card: Card) -> some View {
        let targets = allColumns.filter { $0.id != card.columnId }
        if !targets.isEmpty {
            Menu {
                ForEach(targets) { target in
                    Button(target.name) { moveCard(card, to: target.id) }
                }
            } label: {
                Label("Move to", systemImage: "arrow.right.square")
            }
        }
        Button(role: .destructive) {
            archiveCard(card)
        } label: {
            Label("Archive", systemImage: "archivebox")
        }
    }

    // MARK: - Writes

    private func handleDrop(_ ids: [String]) -> Bool {
        guard let id = ids.first, let card = store.cards[id], card.columnId != column.id else { return false }
        moveCard(card, to: column.id)
        return true
    }

    private func moveCard(_ card: Card, to columnId: String) {
        guard let api = session.api else { return }
        Task {
            do {
                let updated: Card = try await api.send("POST", "/cards/\(card.id)/move", ["column_id": .string(columnId)])
                store.upsert(updated)
                await store.sync(api)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func archiveCard(_ card: Card) {
        guard let api = session.api else { return }
        let payload: JSONBody = ["archived": true, "expected_version": .number(Double(card.version))]
        Task {
            do {
                let updated: Card = try await api.send("PATCH", "/cards/\(card.id)", payload)
                store.upsert(updated)
                await store.sync(api)
            } catch {
                if (error as? RelayError)?.api?.isConflict == true {
                    await store.sync(api)
                    errorMessage = "\(card.ref) changed elsewhere — reloaded. Try again."
                } else {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func addCard() {
        let title = trimmedTitle
        guard !title.isEmpty, !adding, let api = session.api else { return }
        let payload: JSONBody = [
            "board_id": .string(column.boardId),
            "column_id": .string(column.id),
            "title": .string(title),
        ]
        adding = true
        Task {
            defer { adding = false }
            do {
                let created: Card = try await api.send("POST", "/cards", payload)
                newTitle = ""
                store.upsert(created)
                await store.sync(api)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// Column name, card count and WIP limit.
struct BoardColumnHeader: View {
    let column: Column
    let count: Int

    init(column: Column, count: Int) {
        self.column = column
        self.count = count
    }

    private var overLimit: Bool {
        if let limit = column.wipLimit { return count > limit }
        return false
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(column.name).font(.headline).lineLimit(1)
            if column.isDone {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(.green)
                    .accessibilityLabel("Done column")
            }
            Spacer()
            if overLimit {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("Over WIP limit")
            }
            Text(countText)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(overLimit ? Color.red : Color.secondary)
        }
    }

    private var countText: String {
        if let limit = column.wipLimit { return "\(count)/\(limit)" }
        return "\(count)"
    }
}
