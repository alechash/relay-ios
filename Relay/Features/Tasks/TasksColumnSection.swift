import Foundation
import SwiftUI

/// One column on the board canvas: a header (name, card count, WIP limit) and a card holding the
/// column's cards as rows. Done columns stay collapsed behind "Show N done". A row opens the card;
/// long-press to mark done, move or archive (with Undo), or drag it onto another column. Open
/// columns end with a quick-add row.
struct TasksColumnSection: View {
    let column: Column
    let allColumns: [Column]
    let today: String
    @Binding var showsDone: Bool
    @Binding var errorMessage: String?
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(LifeStore.self) private var life
    @State private var newTitle = ""
    @State private var adding = false
    @State private var dropTargeted = false
    @State private var changeCount = 0

    init(column: Column, allColumns: [Column], today: String, showsDone: Binding<Bool>, errorMessage: Binding<String?>) {
        self.column = column
        self.allColumns = allColumns
        self.today = today
        self._showsDone = showsDone
        self._errorMessage = errorMessage
    }

    private var collapsed: Bool { column.isDone && !showsDone }
    private var trimmedTitle: String { TasksFormat.trimmed(newTitle) }

    var body: some View {
        let cards = store.cards(in: column.id)
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            header(count: cards.count)
            VStack(alignment: .leading, spacing: 0) {
                rows(cards)
            }
            .surfaceCard(padding: 0)
            .overlay {
                if dropTargeted {
                    RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                        .strokeBorder(Theme.accent, lineWidth: 2)
                }
            }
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
        .sensoryFeedback(.success, trigger: changeCount)
    }

    // MARK: - Header

    private func header(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            SectionHeader(title: column.name, detail: countText(count))
            if isOverLimit(count) {
                Pill(text: "Over limit", tint: Theme.warning, symbol: "exclamationmark.triangle.fill")
                    .padding(.trailing, Theme.Space.xs)
            } else if column.isDone {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Theme.positive)
                    .padding(.trailing, Theme.Space.xs)
                    .accessibilityLabel("Done column")
            }
        }
    }

    private func countText(_ count: Int) -> String {
        if let limit = column.wipLimit { return "\(count) of \(limit)" }
        return "\(count)"
    }

    private func isOverLimit(_ count: Int) -> Bool {
        if let limit = column.wipLimit { return count > limit }
        return false
    }

    // MARK: - Rows

    @ViewBuilder
    private func rows(_ cards: [Card]) -> some View {
        if collapsed {
            if cards.isEmpty {
                emptyRow("Nothing done yet")
            } else {
                toggleRow(title: "Show \(cards.count) done", symbol: "chevron.down")
            }
        } else {
            if cards.isEmpty {
                emptyRow(column.isDone ? "Nothing done yet" : "No cards")
            }
            ForEach(cards) { card in
                if card.id != cards.first?.id {
                    rowDivider
                }
                cardLink(card)
            }
            if column.isDone {
                if !cards.isEmpty {
                    rowDivider
                    toggleRow(title: "Hide done", symbol: "chevron.up")
                }
            } else {
                rowDivider
                quickAdd
            }
        }
    }

    /// Thin separator inset to the row text.
    private var rowDivider: some View {
        Divider().padding(.leading, Theme.Space.l)
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text)
            .font(Theme.Typo.rowSubtitle)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.m)
    }

    private func toggleRow(title: String, symbol: String) -> some View {
        Button {
            showsDone.toggle()
        } label: {
            HStack(spacing: Theme.Space.s) {
                Text(title)
                    .font(Theme.Typo.rowSubtitle.weight(.medium))
                Spacer(minLength: Theme.Space.s)
                Image(systemName: symbol)
                    .imageScale(.small)
            }
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.m)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func cardLink(_ card: Card) -> some View {
        NavigationLink(value: TasksRoute.card(card.id)) {
            TasksCardRow(card: card, today: today)
                .padding(.horizontal, Theme.Space.l)
                .padding(.vertical, Theme.Space.m)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { cardMenu(card) }
        .draggable(card.id)
    }

    private var quickAdd: some View {
        HStack(spacing: Theme.Space.m) {
            Image(systemName: "plus.circle.fill")
                .imageScale(.large)
                .foregroundStyle(LifeKind.task.tint)
                .accessibilityHidden(true)
            TextField("Add to \(column.name)", text: $newTitle)
                .onSubmit { addCard() }
                .disabled(adding)
            if adding {
                ProgressView()
            } else if !trimmedTitle.isEmpty {
                Button("Add") { addCard() }
                    .buttonStyle(.relaySecondary)
                    .accessibilityLabel("Add card to \(column.name)")
            }
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.m)
    }

    @ViewBuilder
    private func cardMenu(_ card: Card) -> some View {
        if let done = allColumns.first(where: { $0.isDone }), card.columnId != done.id {
            Button {
                move(card, to: done)
            } label: {
                Label("Mark done", systemImage: "checkmark.circle")
            }
        }
        Menu {
            ForEach(allColumns.filter { $0.id != card.columnId }) { target in
                Button(target.name) { move(card, to: target) }
            }
        } label: {
            Label("Move to", systemImage: "arrow.right.square")
        }
        Divider()
        Button(role: .destructive) {
            archive(card)
        } label: {
            Label("Archive", systemImage: "archivebox")
        }
    }

    // MARK: - Writes

    private func handleDrop(_ ids: [String]) -> Bool {
        guard let id = ids.first, let card = store.cards[id], card.columnId != column.id else { return false }
        move(card, to: column)
        return true
    }

    private func move(_ card: Card, to target: Column) {
        guard let api = session.api else { return }
        let store = self.store
        let life = self.life
        let fromColumnId = card.columnId
        Task {
            do {
                let updated = try await TasksActions.move(card.id, to: target.id, api: api, store: store)
                changeCount += 1
                let toast = Toast(
                    message: target.isDone ? "Done: \(updated.title)" : "Moved \(updated.ref) to \(target.name)",
                    symbol: target.isDone ? "checkmark.circle.fill" : LifeKind.task.symbol,
                    tint: target.isDone ? Theme.positive : LifeKind.task.tint,
                    undo: {
                        do {
                            _ = try await TasksActions.move(updated.id, to: fromColumnId, api: api, store: store)
                        } catch {
                            life.actionError = error.localizedDescription
                        }
                    }
                )
                life.show(toast)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func archive(_ card: Card) {
        guard let api = session.api else { return }
        let store = self.store
        let life = self.life
        Task {
            do {
                let updated = try await TasksActions.setArchived(card.id, true, expectedVersion: card.version, api: api, store: store)
                changeCount += 1
                let toast = Toast(
                    message: "Archived \(updated.ref)",
                    symbol: "archivebox",
                    tint: .secondary,
                    undo: {
                        do {
                            _ = try await TasksActions.setArchived(updated.id, false, api: api, store: store)
                        } catch {
                            life.actionError = error.localizedDescription
                        }
                    }
                )
                life.show(toast)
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
                changeCount += 1
                await store.sync(api)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
