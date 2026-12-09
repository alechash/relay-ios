import Foundation
import SwiftUI

/// A card as a canvas of cards: a header (ref, title, column, priority, due date, labels), sign-off
/// status, description, comments with a composer, and a link to its history.
///
/// Title, description, priority and due date are drafts saved together from the bottom bar with
/// optimistic concurrency (`expected_version`); column, labels, comments and archive apply at once.
struct TasksCardDetailView: View {
    let cardId: String
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(LifeStore.self) private var life
    @Environment(AppRouter.self) private var router
    @State private var card: Card?
    @State private var title = ""
    @State private var details = ""
    @State private var priority = "none"
    @State private var hasDue = false
    @State private var dueDate = Date()
    @State private var busy = false
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var savedCount = 0

    init(cardId: String) {
        self.cardId = cardId
    }

    private var trimmedTitle: String { TasksFormat.trimmed(title) }
    private var dueString: String? { hasDue ? RelayDate.day(dueDate) : nil }

    private var isDirty: Bool {
        guard let card else { return false }
        return trimmedTitle != card.title || details != card.description || priority != card.priority || dueString != card.dueOn
    }

    /// Whether the drafted due date is already past (and the card isn't complete).
    private var draftOverdue: Bool {
        guard let due = dueString, card?.completedAt == nil else { return false }
        return due < TasksFormat.today(store)
    }

    var body: some View {
        Group {
            if let card {
                canvas(card)
            } else if loading {
                ScreenScroll {
                    LoadingCard(height: 180)
                    LoadingCard()
                }
            } else {
                ScreenScroll {
                    EmptyState(
                        symbol: "questionmark.square.dashed",
                        title: "Card not available",
                        message: "Pull to refresh or check your connection."
                    )
                }
            }
        }
        .navigationTitle(card?.ref ?? "Card")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if busy {
                    ProgressView()
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if isDirty {
                saveBar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Theme.animation, value: isDirty)
        .task(id: cardId) { await initialLoad() }
        .refreshable { await loadCard(resetDrafts: false) }
        .sensoryFeedback(.success, trigger: savedCount)
        .errorAlert($errorMessage)
    }

    // MARK: - Canvas

    private func canvas(_ card: Card) -> some View {
        ScreenScroll {
            headerCard(card)
            if let pending = card.pendingReviews, pending > 0 {
                signOffCard(pending)
            }
            ScreenSection(title: "Description") {
                TextField("Add a description", text: $details, axis: .vertical)
                    .lineLimit(3...)
                    .surfaceCard()
            }
            TasksCardComments(cardId: card.id, errorMessage: $errorMessage)
            historySection(card)
            archiveButton(card)
        }
    }

    private func headerCard(_ card: Card) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.s) {
                IconBadge(.task, size: .small)
                Text(card.ref)
                    .font(Theme.Typo.metricSmall)
                    .foregroundStyle(.secondary)
                if let boardName = card.boardName ?? store.boards[card.boardId]?.name {
                    Text(boardName)
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: Theme.Space.s)
                if card.archived {
                    Pill(text: "Archived", tint: .secondary, symbol: "archivebox")
                } else if card.completedAt != nil {
                    Pill(text: "Done", tint: Theme.positive, symbol: "checkmark")
                }
            }

            TextField("Title", text: $title, axis: .vertical)
                .font(.title2.weight(.bold))
                .lineLimit(1...6)

            VStack(spacing: 0) {
                propertyRow("Column", symbol: "rectangle.split.3x1") { columnMenu(card) }
                Divider()
                propertyRow("Priority", symbol: "flag") { priorityMenu }
                Divider()
                propertyRow("Due", symbol: "calendar") { dueControl }
                Divider()
            }

            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Label("Labels", systemImage: "tag")
                    .font(Theme.Typo.rowSubtitle)
                    .foregroundStyle(.secondary)
                TasksCardLabels(card: card, errorMessage: $errorMessage, onUpdated: { updated in
                    applyUpdate(updated, resetDrafts: false)
                })
            }
        }
        .surfaceCard()
    }

    private func propertyRow<Control: View>(_ title: String, symbol: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: Theme.Space.m) {
            Label(title, systemImage: symbol)
                .font(Theme.Typo.rowSubtitle)
                .foregroundStyle(.secondary)
            Spacer(minLength: Theme.Space.s)
            control()
        }
        .padding(.vertical, Theme.Space.s)
    }

    /// "Doing ⌃⌄": the current value of a menu-backed property.
    private func menuLabel(_ text: String, dot: Color? = nil) -> some View {
        HStack(spacing: Theme.Space.xs) {
            if let dot {
                Circle()
                    .fill(dot)
                    .frame(width: 8, height: 8)
            }
            Text(text)
                .lineLimit(1)
            Image(systemName: "chevron.up.chevron.down")
                .imageScale(.small)
                .foregroundStyle(.secondary)
        }
        .font(Theme.Typo.rowSubtitle.weight(.medium))
        .foregroundStyle(.primary)
    }

    private func columnMenu(_ card: Card) -> some View {
        Menu {
            Picker("Column", selection: columnBinding(card)) {
                ForEach(store.columns(in: card.boardId)) { column in
                    Text(column.name).tag(column.id)
                }
            }
        } label: {
            menuLabel(store.columns[card.columnId]?.name ?? card.columnName ?? "Column")
        }
        .disabled(busy || card.archived)
        .accessibilityLabel("Column")
    }

    private var priorityMenu: some View {
        Menu {
            Picker("Priority", selection: $priority) {
                ForEach(priorities, id: \.self) { p in
                    Text(TasksFormat.priorityTitle(p)).tag(p)
                }
            }
        } label: {
            menuLabel(TasksFormat.priorityTitle(priority), dot: priority == "none" ? nil : priorityColor(priority))
        }
        .accessibilityLabel("Priority")
    }

    @ViewBuilder
    private var dueControl: some View {
        if hasDue {
            HStack(spacing: Theme.Space.s) {
                if draftOverdue {
                    Pill(text: "Overdue", tint: Theme.danger)
                }
                DatePicker("Due", selection: $dueDate, displayedComponents: .date)
                    .labelsHidden()
                Button {
                    withAnimation(Theme.animation) { hasDue = false }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove due date")
            }
        } else {
            Button("Add date") {
                withAnimation(Theme.animation) { hasDue = true }
            }
            .buttonStyle(.relaySecondary)
        }
    }

    private func signOffCard(_ pending: Int) -> some View {
        RowView(
            symbol: "sparkles",
            tint: Theme.agent,
            title: "Needs sign-off",
            subtitle: pending == 1 ? "A change to this card is waiting for you." : "\(pending) changes to this card are waiting for you."
        ) {
            Button("Review") { router.tab = .inbox }
                .buttonStyle(.relaySecondary(Theme.agent))
        }
        .surfaceCard()
    }

    private func historySection(_ card: Card) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            NavigationLink(value: TasksRoute.history(card.id)) {
                RowView(
                    symbol: "clock.arrow.circlepath",
                    tint: LifeKind.task.tint,
                    title: "History",
                    subtitle: "Every change, who made it and its sign-off"
                ) {
                    Image(systemName: "chevron.right")
                        .imageScale(.small)
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            .surfaceCard()

            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                actorLine("Created", actor: card.createdBy, at: card.createdAt)
                actorLine("Updated", actor: card.updatedBy, at: card.updatedAt)
            }
            .padding(.horizontal, Theme.Space.xs)
        }
    }

    /// "Created 3 days ago by ✦ Planner".
    private func actorLine(_ verb: String, actor: ActorRef, at timestamp: String) -> some View {
        HStack(spacing: Theme.Space.xs) {
            Text("\(verb) \(RelayDate.relative(timestamp)) by")
            ActorTag(actor)
        }
        .font(Theme.Typo.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
    }

    private func archiveButton(_ card: Card) -> some View {
        let title: String = card.archived ? "Restore card" : "Archive card"
        let symbol: String = card.archived ? "arrow.uturn.backward" : "archivebox"
        return Button {
            Task { await setArchived(!card.archived) }
        } label: {
            Label(title, systemImage: symbol)
        }
        .buttonStyle(.relaySecondary(card.archived ? Theme.accent : Theme.danger, fullWidth: true))
        .disabled(busy)
    }

    private var saveBar: some View {
        HStack(spacing: Theme.Space.m) {
            Button("Discard") { discardDrafts() }
                .buttonStyle(.relaySecondary(.secondary))
                .disabled(busy)
            Button {
                Task { await saveEdits() }
            } label: {
                if busy {
                    ProgressView().tint(Theme.canvas)
                } else {
                    Text("Save changes")
                }
            }
            .buttonStyle(.relayPrimary)
            .disabled(busy || trimmedTitle.isEmpty)
        }
        .padding(.horizontal, Theme.Space.page)
        .padding(.vertical, Theme.Space.s)
        .background(Theme.canvas)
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
            if !(offline && card != nil) && !LifeStore.isCancellation(error) {
                errorMessage = error.localizedDescription
            }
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

    private func discardDrafts() {
        guard let card else { return }
        withAnimation(Theme.animation) { adopt(card, resetDrafts: true) }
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
        if await runWrite(resetDrafts: true, { try await api.send("PATCH", path, request) }) {
            savedCount += 1
        }
    }

    private func moveCard(to columnId: String) async {
        guard let api = session.api, let card else { return }
        let store = self.store
        if await runWrite(resetDrafts: false, { try await TasksActions.move(card.id, to: columnId, expectedVersion: card.version, api: api, store: store) }) {
            savedCount += 1
        }
    }

    private func setArchived(_ archived: Bool) async {
        guard let api = session.api, let card else { return }
        let store = self.store
        if await runWrite(resetDrafts: false, { try await TasksActions.setArchived(card.id, archived, expectedVersion: card.version, api: api, store: store) }) {
            savedCount += 1
            life.show(Toast(
                message: archived ? "Archived \(card.ref)" : "Restored \(card.ref)",
                symbol: archived ? "archivebox" : "arrow.uturn.backward",
                tint: archived ? Color.secondary : LifeKind.task.tint
            ))
        }
    }

    /// Runs one write; on a version conflict reloads the card and says so. Returns whether it worked.
    private func runWrite(resetDrafts: Bool, _ work: () async throws -> Card) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            let updated = try await work()
            applyUpdate(updated, resetDrafts: resetDrafts)
            return true
        } catch {
            if (error as? RelayError)?.api?.isConflict == true {
                await loadCard(resetDrafts: true)
                life.show(Toast(message: "Changed elsewhere — reloaded", symbol: "arrow.triangle.2.circlepath", tint: Theme.warning))
            } else {
                errorMessage = error.localizedDescription
            }
            return false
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
