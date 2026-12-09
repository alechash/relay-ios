import Foundation
import SwiftUI

/// Navigation values inside the Plans tab.
enum TasksRoute: Hashable {
    case card(String)
    case history(String)
}

/// Small helpers shared by the Tasks screens.
enum TasksFormat {
    /// Today as "YYYY-MM-DD" in the Relay time zone (falls back to the device's).
    static func today(_ store: SyncStore) -> String {
        let tz = store.logSettings?.effectiveTimezone.flatMap { TimeZone(identifier: $0) } ?? .current
        return RelayDate.day(Date(), in: tz)
    }

    static func isOverdue(_ card: Card, today: String) -> Bool {
        guard let due = card.dueOn, card.completedAt == nil else { return false }
        return due < today
    }

    /// "Urgent", "High"… or "No priority".
    static func priorityTitle(_ priority: String) -> String {
        priority == "none" ? "No priority" : priority.capitalized
    }

    static func trimmed(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Card writes shared by the board canvas and the card screen. Each one puts the server's card in
/// the local cache, then syncs in the background so ordering catches up.
enum TasksActions {
    static func move(_ cardId: String, to columnId: String, expectedVersion: Int? = nil, api: RelayAPI, store: SyncStore) async throws -> Card {
        var payload: JSONBody = ["column_id": .string(columnId)]
        if let expectedVersion { payload["expected_version"] = .number(Double(expectedVersion)) }
        let request = payload
        let updated: Card = try await api.send("POST", "/cards/\(cardId)/move", request)
        store.upsert(updated)
        Task { await store.sync(api) }
        return updated
    }

    static func setArchived(_ cardId: String, _ archived: Bool, expectedVersion: Int? = nil, api: RelayAPI, store: SyncStore) async throws -> Card {
        var payload: JSONBody = ["archived": .bool(archived)]
        if let expectedVersion { payload["expected_version"] = .number(Double(expectedVersion)) }
        let request = payload
        let updated: Card = try await api.send("PATCH", "/cards/\(cardId)", request)
        store.upsert(updated)
        Task { await store.sync(api) }
        return updated
    }
}

/// Plans tab root: the selected board's columns as sections of cards on one canvas. With several
/// boards a row of chips switches between them (the choice is remembered); one board shows none.
struct TasksView: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(LifeStore.self) private var life
    @Environment(AppRouter.self) private var router
    @AppStorage("tasks.board") private var selectedBoardId = ""
    @State private var path: [TasksRoute] = []
    @State private var showingNewCard = false
    @State private var showingNewBoard = false
    @State private var expandedDone: Set<String> = []
    @State private var errorMessage: String?
    @State private var createdCount = 0

    private var boards: [Board] { store.liveBoards }

    /// The remembered board, or the first one.
    private var board: Board? {
        boards.first { $0.id == selectedBoardId } ?? boards.first
    }

    private var isFirstLoad: Bool {
        store.isSyncing || (store.lastSynced == nil && store.syncError == nil)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScreenScroll {
                if boards.count > 1 {
                    boardChips
                }
                if let syncError = store.syncError {
                    RowView(symbol: "exclamationmark.icloud", tint: Theme.warning, title: "Couldn't sync", subtitle: syncError)
                        .surfaceCard()
                }
                if let board {
                    boardCanvas(board)
                } else if isFirstLoad {
                    LoadingCard()
                    LoadingCard()
                } else {
                    EmptyState(
                        symbol: LifeKind.task.symbol,
                        title: "No plans yet",
                        message: "Plans hold the bigger things you're working toward. Start a board and your agents can add and move cards on it too.",
                        tint: LifeKind.task.tint,
                        actionTitle: "New board",
                        action: { showingNewBoard = true }
                    )
                }
            }
            .navigationTitle("Plans")
            .onAppear(perform: takeRequestedCard)
            .onChange(of: router.openCard) { _, _ in takeRequestedCard() }
            .refreshable { await refresh() }
            .toolbar { toolbarContent }
            .sheet(isPresented: $showingNewCard) {
                TasksNewCardSheet(boardId: board?.id, onCreated: { card in cardCreated(card) })
            }
            .sheet(isPresented: $showingNewBoard) {
                TasksNewBoardSheet(onCreated: { id in selectedBoardId = id })
            }
            .navigationDestination(for: TasksRoute.self) { route in
                switch route {
                case .card(let id): TasksCardDetailView(cardId: id)
                case .history(let id): TasksHistoryView(cardId: id)
                }
            }
            .sensoryFeedback(.success, trigger: createdCount)
            .errorAlert($errorMessage)
        }
    }

    /// Opens a card another tab asked for (Today's Focus).
    private func takeRequestedCard() {
        guard let id = router.openCard else { return }
        router.openCard = nil
        if let card = store.cards[id] {
            selectedBoardId = card.boardId
        }
        path = [.card(id)]
    }

    // MARK: - Pieces

    private var boardChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Space.s) {
                ForEach(boards) { item in
                    Chip(title: item.name, isSelected: item.id == board?.id) {
                        withAnimation(Theme.animation) { selectedBoardId = item.id }
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    @ViewBuilder
    private func boardCanvas(_ board: Board) -> some View {
        let columns = store.columns(in: board.id)
        let today = TasksFormat.today(store)
        if columns.isEmpty {
            EmptyState(
                symbol: "rectangle.split.3x1",
                title: "No columns",
                message: "\(board.name) has no columns yet, or it hasn't synced."
            )
        } else {
            boardSummary(board, columns: columns, today: today)
            ForEach(columns) { column in
                TasksColumnSection(
                    column: column,
                    allColumns: columns,
                    today: today,
                    showsDone: doneBinding(column.id),
                    errorMessage: $errorMessage
                )
            }
        }
    }

    /// The board's description and "12 open · 2 overdue · 1 to sign off".
    @ViewBuilder
    private func boardSummary(_ board: Board, columns: [Column], today: String) -> some View {
        let open = columns.filter { !$0.isDone }.flatMap { store.cards(in: $0.id) }
        let overdue = open.filter { TasksFormat.isOverdue($0, today: today) }.count
        let pending = columns.flatMap { store.cards(in: $0.id) }.reduce(0) { total, card in total + (life.pendingByCard[card.id] ?? 0) }
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if !board.description.isEmpty {
                Text(board.description)
                    .font(Theme.Typo.rowSubtitle)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            HStack(spacing: Theme.Space.s) {
                Pill(text: "\(open.count) open", tint: LifeKind.task.tint)
                if overdue > 0 {
                    Pill(text: "\(overdue) overdue", tint: Theme.danger, symbol: "exclamationmark.circle.fill")
                }
                if pending > 0 {
                    Pill(text: "\(pending) to sign off", tint: Theme.agent, symbol: "checkmark.seal")
                }
            }
        }
        .padding(.horizontal, Theme.Space.xs)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                showingNewCard = true
            } label: {
                Label("New card", systemImage: "plus")
            }
            .disabled(board == nil)
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button {
                    showingNewBoard = true
                } label: {
                    Label("New board", systemImage: "plus.rectangle.on.rectangle")
                }
                Button {
                    Task { await refresh() }
                } label: {
                    Label("Sync now", systemImage: "arrow.clockwise")
                }
                .disabled(store.isSyncing)
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
        }
    }

    // MARK: - Actions

    private func doneBinding(_ columnId: String) -> Binding<Bool> {
        Binding(
            get: { expandedDone.contains(columnId) },
            set: { show in
                withAnimation(Theme.animation) {
                    if show {
                        _ = expandedDone.insert(columnId)
                    } else {
                        _ = expandedDone.remove(columnId)
                    }
                }
            }
        )
    }

    private func cardCreated(_ card: Card) {
        selectedBoardId = card.boardId
        createdCount += 1
        life.show(Toast(message: "Added \(card.ref) · \(card.title)", symbol: LifeKind.task.symbol, tint: LifeKind.task.tint))
    }

    private func refresh() async {
        guard let api = session.api else { return }
        await store.sync(api)
    }
}
