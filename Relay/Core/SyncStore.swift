import Foundation
import Observation

/// Local mirror of boards, columns, cards, comments, habits and the library, kept current with
/// `GET /sync` and saved to disk so the app opens instantly and works offline for reading.
/// Life-log days and reports are aggregates computed by the server and are fetched live instead.
@Observable
final class SyncStore {
    private(set) var boards: [String: Board] = [:]
    private(set) var columns: [String: Column] = [:]
    private(set) var cards: [String: Card] = [:]
    private(set) var comments: [String: Comment] = [:]
    private(set) var habits: [String: Habit] = [:]
    private(set) var library: [String: LibraryItem] = [:]
    private(set) var labels: [RelayLabel] = []
    private(set) var logSettings: LogSettings?
    private(set) var lastSynced: Date?
    private(set) var isSyncing = false
    var syncError: String?

    private var cursor: String?
    private var boardOrder: [String] = []
    private var habitOrder: [String] = []
    private var columnOrder: [String: [String]] = [:]
    private var cardOrder: [String: [String]] = [:]
    private var cacheURL: URL?

    // MARK: - Reading

    var liveBoards: [Board] {
        ordered(boards.values.filter { !$0.archived }, by: boardOrder)
    }

    func columns(in boardId: String) -> [Column] {
        ordered(columns.values.filter { $0.boardId == boardId && !$0.archived }, by: columnOrder[boardId] ?? [])
    }

    func cards(in columnId: String) -> [Card] {
        ordered(cards.values.filter { $0.columnId == columnId && !$0.archived }, by: cardOrder[columnId] ?? [])
    }

    func comments(on cardId: String) -> [Comment] {
        comments.values.filter { $0.cardId == cardId && !$0.deleted }.sorted { $0.createdAt < $1.createdAt }
    }

    var liveHabits: [Habit] { ordered(habits.values.filter { !$0.archived }, by: habitOrder) }

    var liveLibrary: [LibraryItem] {
        library.values.filter { !$0.archived }.sorted { ($0.useCount, $1.name) > ($1.useCount, $0.name) }
    }

    func label(_ name: String) -> RelayLabel? { labels.first { $0.name.lowercased() == name.lowercased() } }

    /// Server order first; anything the order doesn't mention (e.g. just created locally) by position.
    private func ordered<T: Identifiable>(_ items: [T], by order: [String]) -> [T] where T.ID == String {
        let rank = Dictionary(order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { a, _ in a })
        return items.sorted { a, b in
            switch (rank[a.id], rank[b.id]) {
            case let (x?, y?): return x < y
            case (.some, .none): return true
            case (.none, .some): return false
            case (.none, .none): return position(a) < position(b)
            }
        }
    }

    private func position<T>(_ x: T) -> Double {
        switch x {
        case let b as Board: return b.position
        case let c as Column: return c.position
        case let c as Card: return c.position
        case let h as Habit: return h.position
        default: return 0
        }
    }

    // MARK: - Local updates after a write (the next sync confirms them)

    func upsert(_ card: Card) {
        var c = card
        c.comments = nil
        cards[c.id] = c
        if let list = card.comments { for m in list { comments[m.id] = m } }
        save()
    }

    func upsert(_ comment: Comment) { comments[comment.id] = comment; save() }
    func upsert(_ habit: Habit) { habits[habit.id] = habit; save() }
    func upsert(_ item: LibraryItem) { library[item.id] = item; save() }
    func upsert(_ board: Board) { boards[board.id] = board; save() }
    func upsert(_ column: Column) { columns[column.id] = column; save() }
    func setLogSettings(_ s: LogSettings) { logSettings = s; save() }

    // MARK: - Sync

    /// Loads the on-disk cache for this server (call once after sign-in).
    func open(server: URL) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = server.host ?? "relay"
        cacheURL = dir.appendingPathComponent("relay-cache-\(name).json")
        load()
    }

    /// Pulls everything that changed since the last sync (or a full snapshot the first time).
    func sync(_ api: RelayAPI) async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            var startedFull = cursor == nil
            var seen: [String: Set<String>] = [:]
            var pages = 0
            repeat {
                var query: [String: String?] = ["limit": "500"]
                query["cursor"] = cursor
                let page: SyncPage = try await api.get("/sync", query: query)
                if page.full { startedFull = true }
                apply(page, seen: &seen)
                cursor = page.cursor
                pages += 1
                if !page.hasMore { break }
            } while pages < 200
            if startedFull { dropUnseen(seen) }
            lastSynced = Date()
            syncError = nil
            save()
        } catch {
            syncError = error.localizedDescription
        }
    }

    /// Forget the cursor and re-download everything.
    func resync(_ api: RelayAPI) async {
        cursor = nil
        await sync(api)
    }

    func clear() {
        boards = [:]; columns = [:]; cards = [:]; comments = [:]; habits = [:]; library = [:]
        labels = []; logSettings = nil; cursor = nil; lastSynced = nil
        boardOrder = []; habitOrder = []; columnOrder = [:]; cardOrder = [:]
        if let cacheURL { try? FileManager.default.removeItem(at: cacheURL) }
    }

    private func apply(_ p: SyncPage, seen: inout [String: Set<String>]) {
        for b in p.boards { boards[b.id] = b; seen["board", default: []].insert(b.id) }
        for c in p.columns { columns[c.id] = c; seen["column", default: []].insert(c.id) }
        for c in p.cards { cards[c.id] = c; seen["card", default: []].insert(c.id) }
        for c in p.comments { comments[c.id] = c; seen["comment", default: []].insert(c.id) }
        for h in p.habits { habits[h.id] = h; seen["habit", default: []].insert(h.id) }
        for l in p.library { library[l.id] = l; seen["library", default: []].insert(l.id) }
        for r in p.removed {
            switch r.type {
            case "board": boards[r.id] = nil
            case "column": columns[r.id] = nil
            case "card": cards[r.id] = nil
            case "comment": comments[r.id] = nil
            case "habit": habits[r.id] = nil
            case "library": library[r.id] = nil
            default: break
            }
        }
        if let o = p.order.boards { boardOrder = o }
        if let o = p.order.habits { habitOrder = o }
        for (board, ids) in p.order.columns { columnOrder[board] = ids }
        for (column, ids) in p.order.cards { cardOrder[column] = ids }
        labels = p.settings.labels
        logSettings = p.settings.log
    }

    private func dropUnseen(_ seen: [String: Set<String>]) {
        boards = boards.filter { seen["board"]?.contains($0.key) ?? false }
        columns = columns.filter { seen["column"]?.contains($0.key) ?? false }
        cards = cards.filter { seen["card"]?.contains($0.key) ?? false }
        comments = comments.filter { seen["comment"]?.contains($0.key) ?? false }
        habits = habits.filter { seen["habit"]?.contains($0.key) ?? false }
        library = library.filter { seen["library"]?.contains($0.key) ?? false }
    }

    // MARK: - Persistence

    private struct Snapshot: Codable {
        var cursor: String?
        var boards: [Board]
        var columns: [Column]
        var cards: [Card]
        var comments: [Comment]
        var habits: [Habit]
        var library: [LibraryItem]
        var labels: [RelayLabel]
        var logSettings: LogSettings?
        var boardOrder: [String]
        var habitOrder: [String]
        var columnOrder: [String: [String]]
        var cardOrder: [String: [String]]
        var lastSynced: Date?
    }

    private func save() {
        guard let cacheURL else { return }
        let snap = Snapshot(
            cursor: cursor, boards: Array(boards.values), columns: Array(columns.values), cards: Array(cards.values),
            comments: Array(comments.values), habits: Array(habits.values), library: Array(library.values), labels: labels,
            logSettings: logSettings, boardOrder: boardOrder, habitOrder: habitOrder, columnOrder: columnOrder,
            cardOrder: cardOrder, lastSynced: lastSynced
        )
        if let data = try? JSONEncoder().encode(snap) { try? data.write(to: cacheURL, options: .atomic) }
    }

    private func load() {
        guard let cacheURL, let data = try? Data(contentsOf: cacheURL), let s = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        cursor = s.cursor
        boards = Dictionary(s.boards.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        columns = Dictionary(s.columns.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        cards = Dictionary(s.cards.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        comments = Dictionary(s.comments.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        habits = Dictionary(s.habits.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        library = Dictionary(s.library.map { ($0.id, $0) }, uniquingKeysWith: { _, b in b })
        labels = s.labels
        logSettings = s.logSettings
        boardOrder = s.boardOrder
        habitOrder = s.habitOrder
        columnOrder = s.columnOrder
        cardOrder = s.cardOrder
        lastSynced = s.lastSynced
    }
}
