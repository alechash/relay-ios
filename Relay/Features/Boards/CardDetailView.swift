import SwiftUI

/// A card: edit title, description, priority, due date and column; labels; archive/restore;
/// comments; and a link to its history. Field edits are saved together with optimistic
/// concurrency (`expected_version`); labels, column and archive apply immediately.
struct CardDetailView: View {
    let cardId: String
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @State private var card: Card?
    @State private var title = ""
    @State private var details = ""
    @State private var priority = "none"
    @State private var hasDue = false
    @State private var dueDate = Date()
    @State private var busy = false
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var notice: String?

    init(cardId: String) {
        self.cardId = cardId
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var dueString: String? { hasDue ? RelayDate.day(dueDate) : nil }

    private var isDirty: Bool {
        guard let card else { return false }
        return trimmedTitle != card.title || details != card.description || priority != card.priority || dueString != card.dueOn
    }

    var body: some View {
        Group {
            if let card {
                editor(card)
            } else if loading {
                ProgressView()
            } else {
                EmptyHint(title: "Card not available", systemImage: "questionmark.square.dashed", message: "Pull to refresh or check your connection.")
            }
        }
        .navigationTitle(card?.ref ?? "Card")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if busy {
                    ProgressView()
                } else {
                    Button("Save") { Task { await saveEdits() } }
                        .disabled(!isDirty || trimmedTitle.isEmpty)
                }
            }
        }
        .safeAreaInset(edge: .top) {
            if let notice {
                Text(notice)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.orange.opacity(0.2), in: Capsule())
                    .padding(.top, 4)
            }
        }
        .task(id: notice) {
            guard notice != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { notice = nil }
        }
        .task(id: cardId) { await initialLoad() }
        .refreshable { await loadCard(resetDrafts: false) }
        .errorAlert($errorMessage)
    }

    @ViewBuilder
    private func editor(_ card: Card) -> some View {
        Form {
            Section {
                TextField("Title", text: $title, axis: .vertical)
                    .font(.headline)
                if let boardName = card.boardName ?? store.boards[card.boardId]?.name {
                    LabeledContent("Board", value: boardName)
                }
                Picker("Column", selection: columnBinding(card)) {
                    ForEach(store.columns(in: card.boardId)) { column in
                        Text(column.name).tag(column.id)
                    }
                }
                .disabled(busy || card.archived)
                Picker("Priority", selection: $priority) {
                    ForEach(priorities, id: \.self) { p in
                        Text(p.capitalized).tag(p)
                    }
                }
                Toggle("Due date", isOn: $hasDue)
                if hasDue {
                    DatePicker("Due", selection: $dueDate, displayedComponents: .date)
                }
            } footer: {
                if let pending = card.pendingReviews, pending > 0 {
                    Text("\(pending) change(s) to this card are awaiting sign-off.")
                }
            }

            Section("Description") {
                TextEditor(text: $details)
                    .frame(minHeight: 120)
            }

            CardLabelsSection(card: card, errorMessage: $errorMessage, onUpdated: { updated in
                applyUpdate(updated, resetDrafts: false)
            })

            CardCommentsSection(cardId: card.id, errorMessage: $errorMessage)

            Section {
                NavigationLink(value: BoardRoute.history(card.id)) {
                    Label("History", systemImage: "clock.arrow.circlepath")
                }
                Button(role: card.archived ? nil : .destructive) {
                    Task { await setArchived(!card.archived) }
                } label: {
                    if card.archived {
                        Label("Restore card", systemImage: "arrow.uturn.backward")
                    } else {
                        Label("Archive card", systemImage: "archivebox")
                    }
                }
                .disabled(busy)
            } footer: {
                Text("Created by \(card.createdBy.name) \(RelayDate.relative(card.createdAt)) · updated by \(card.updatedBy.name) \(RelayDate.relative(card.updatedAt))")
            }
        }
        .formStyle(.grouped)
    }

    private func columnBinding(_ card: Card) -> Binding<String> {
        Binding(
            get: { card.columnId },
            set: { newValue in
                if newValue != card.columnId { Task { await moveCard(to: newValue) } }
            }
        )
    }

    // MARK: - Loading

    private func initialLoad() async {
        if card == nil, let cached = store.cards[cardId] { adopt(cached, resetDrafts: true) }
        await loadCard(resetDrafts: false)
    }

    private func loadCard(resetDrafts: Bool) async {
        guard let api = session.api else {
            loading = false
            return
        }
        loading = true
        defer { loading = false }
        do {
            let fresh: Card = try await api.get("/cards/\(cardId)")
            adopt(fresh, resetDrafts: resetDrafts)
            store.upsert(fresh)
        } catch {
            var offline = false
            if let relayError = error as? RelayError, case .network = relayError { offline = true }
            // Offline with a cached copy: just show the cached card.
            if !(offline && card != nil) { errorMessage = error.localizedDescription }
        }
    }

    /// Takes the server's card. Unsaved field edits survive unless `resetDrafts` is set.
    private func adopt(_ fresh: Card, resetDrafts: Bool) {
        let keepDrafts = !resetDrafts && isDirty
        card = fresh
        if !keepDrafts {
            title = fresh.title
            details = fresh.description
            priority = fresh.priority
            hasDue = fresh.dueOn != nil
            dueDate = fresh.dueOn.flatMap { RelayDate.date(fromDay: $0) } ?? Date()
        }
    }

    // MARK: - Writes

    private func saveEdits() async {
        guard let api = session.api, let card else { return }
        var payload: JSONBody = ["expected_version": .number(Double(card.version))]
        if trimmedTitle != card.title { payload["title"] = .string(trimmedTitle) }
        if details != card.description { payload["description"] = .string(details) }
        if priority != card.priority { payload["priority"] = .string(priority) }
        if dueString != card.dueOn { payload["due_on"] = JSONValue(dueString) }
        guard payload.count > 1 else { return }
        let request = payload
        let path = "/cards/\(card.id)"
        await runWrite(resetDrafts: true) { try await api.send("PATCH", path, request) }
    }

    private func moveCard(to columnId: String) async {
        guard let api = session.api, let card else { return }
        let request: JSONBody = ["column_id": .string(columnId), "expected_version": .number(Double(card.version))]
        let path = "/cards/\(card.id)/move"
        await runWrite(resetDrafts: false) { try await api.send("POST", path, request) }
    }

    private func setArchived(_ archived: Bool) async {
        guard let api = session.api, let card else { return }
        let request: JSONBody = ["archived": .bool(archived), "expected_version": .number(Double(card.version))]
        let path = "/cards/\(card.id)"
        await runWrite(resetDrafts: false) { try await api.send("PATCH", path, request) }
    }

    private func runWrite(resetDrafts: Bool, _ work: () async throws -> Card) async {
        busy = true
        defer { busy = false }
        do {
            let updated = try await work()
            applyUpdate(updated, resetDrafts: resetDrafts)
        } catch {
            if (error as? RelayError)?.api?.isConflict == true {
                await loadCard(resetDrafts: true)
                notice = "Changed elsewhere — reloaded"
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// After every write: show the returned card, update the cache, then sync for ordering.
    private func applyUpdate(_ updated: Card, resetDrafts: Bool) {
        adopt(updated, resetDrafts: resetDrafts)
        store.upsert(updated)
        if let api = session.api {
            Task { await store.sync(api) }
        }
    }
}
