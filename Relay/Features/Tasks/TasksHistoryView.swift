import Foundation
import SwiftUI

/// `GET /cards/{id}/history` (the response also carries card_id and ref, which aren't needed).
private struct TasksHistoryResponse: Decodable {
    var events: [Event]
    var refs: Refs
}

/// A card's change history as a vertical timeline, newest first.
struct TasksHistoryView: View {
    let cardId: String
    @Environment(Session.self) private var session
    @State private var events: [Event] = []
    @State private var refs: Refs?
    @State private var loading = true
    @State private var errorMessage: String?

    init(cardId: String) {
        self.cardId = cardId
    }

    private var newestFirst: [Event] { Array(events.reversed()) }

    var body: some View {
        ScreenScroll {
            if events.isEmpty {
                if loading {
                    LoadingCard(height: 240)
                } else {
                    EmptyState(
                        symbol: "clock.arrow.circlepath",
                        title: "No history yet",
                        message: "Changes to this card, and who made them, show up here."
                    )
                }
            } else {
                let ordered = newestFirst
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(ordered) { event in
                        TasksHistoryRow(
                            event: event,
                            refs: refs,
                            isFirst: event.id == ordered.first?.id,
                            isLast: event.id == ordered.last?.id
                        )
                    }
                }
                .surfaceCard()
            }
        }
        .navigationTitle("History")
        .inlineTitle()
        .task(id: cardId) { await loadHistory() }
        .refreshable { await loadHistory() }
        .errorAlert($errorMessage)
    }

    private func loadHistory() async {
        guard let api = session.api else {
            loading = false
            return
        }
        loading = true
        defer { loading = false }
        do {
            let response: TasksHistoryResponse = try await api.get("/cards/\(cardId)/history")
            events = response.events
            refs = response.refs
        } catch {
            if !LifeStore.isCancellation(error) { errorMessage = error.localizedDescription }
        }
    }
}

/// One field change in a history event ("Priority: Low → High").
private struct TasksHistoryDiff: Identifiable {
    let id: String
    let field: String
    let before: String?
    let after: String?
}

/// One event on the timeline: a dot on the rail, who did it and when, a sentence, the field diffs,
/// the reason they gave and the sign-off status.
struct TasksHistoryRow: View {
    let event: Event
    let refs: Refs?
    let isFirst: Bool
    let isLast: Bool

    init(event: Event, refs: Refs?, isFirst: Bool, isLast: Bool) {
        self.event = event
        self.refs = refs
        self.isFirst = isFirst
        self.isLast = isLast
    }

    /// Bookkeeping fields that aren't worth showing as a change.
    private static let hiddenFields: Set<String> = ["position", "completed_at", "archived_at", "created_at"]

    private var isComment: Bool { event.entityType == "comment" }

    private var visibleChanges: [String] {
        event.changes.filter { !Self.hiddenFields.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                ActorTag(event.actor)
                Spacer(minLength: Theme.Space.s)
                Text(RelayDate.relative(event.createdAt))
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
            }
            Text(sentence)
                .font(Theme.Typo.rowTitle)
            if let quote = commentText {
                Text(quote)
                    .font(Theme.Typo.rowSubtitle)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
            let diffs = self.diffs
            if !diffs.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    ForEach(diffs) { diff in
                        diffLine(diff)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .raisedWell(padding: Theme.Space.s)
            }
            if let reason = event.reason, !reason.isEmpty {
                Text("“\(reason)”")
                    .font(Theme.Typo.rowSubtitle)
                    .italic()
                    .foregroundStyle(.secondary)
            }
            if let note = event.review.note, !note.isEmpty {
                Text("Sign-off note: \(note)")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: Theme.Space.xs) {
                statusPill
                if event.revertedBy != nil {
                    Pill(text: "Reverted", tint: .secondary, symbol: "arrow.uturn.backward")
                }
                Text("via \(event.via)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.leading, Theme.Space.xl)
        .padding(.bottom, isLast ? 0 : Theme.Space.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topLeading) { rail }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Rail

    private var dotTint: Color {
        event.actor.isAgent ? Theme.agent : LifeKind.task.tint
    }

    /// The timeline's line and this event's dot. The line joins the dots above and below.
    private var rail: some View {
        ZStack(alignment: .top) {
            if !(isFirst && isLast) {
                Rectangle()
                    .fill(Theme.hairline)
                    .frame(width: 2)
                    .frame(maxHeight: isLast ? Theme.Space.s : CGFloat.infinity, alignment: .top)
                    .padding(.top, isFirst ? Theme.Space.s : 0)
            }
            Circle()
                .fill(dotTint)
                .frame(width: 10, height: 10)
                .padding(.top, Theme.Space.xs)
        }
        .frame(width: 12)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityHidden(true)
    }

    // MARK: - Wording

    private var sentence: String {
        switch event.action {
        case "create": return isComment ? "Commented" : "Created the card"
        case "update":
            if isComment { return "Edited a comment" }
            let names = visibleChanges.map { Self.fieldName($0).lowercased() }
            return names.isEmpty ? "Edited the card" : "Changed " + names.formatted(.list(type: .and))
        case "delete": return isComment ? "Deleted a comment" : "Deleted the card"
        case "move": return "Moved the card"
        case "archive": return "Archived the card"
        case "restore": return "Restored the card"
        case "revert": return "Reverted a change"
        default:
            let words = event.action.replacingOccurrences(of: "_", with: " ")
            return words.prefix(1).uppercased() + String(words.dropFirst())
        }
    }

    /// The comment's text for new comments.
    private var commentText: String? {
        guard isComment, event.action == "create", let text = event.after?["body"]?.string, !text.isEmpty else { return nil }
        return text
    }

    private var diffs: [TasksHistoryDiff] {
        if event.action == "move" {
            let from = display(event.before?["column_id"], field: "column_id")
            let to = display(event.after?["column_id"], field: "column_id")
            if from == nil && to == nil { return [] }
            return [TasksHistoryDiff(id: "column_id", field: "Column", before: from, after: to)]
        }
        guard event.action == "update" || event.action == "revert" else { return [] }
        return visibleChanges.compactMap { key in
            let before = display(event.before?[key], field: key)
            let after = display(event.after?[key], field: key)
            if before == nil && after == nil { return nil }
            return TasksHistoryDiff(id: key, field: Self.fieldName(key), before: before, after: after)
        }
    }

    private func diffLine(_ diff: TasksHistoryDiff) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
            Text(diff.field)
                .foregroundStyle(.secondary)
            if let before = diff.before {
                Text(before)
                    .strikethrough()
                    .foregroundStyle(.secondary)
                Image(systemName: "arrow.right")
                    .imageScale(.small)
                    .foregroundStyle(.tertiary)
            }
            Text(diff.after ?? "none")
                .foregroundStyle(.primary)
        }
        .font(Theme.Typo.caption)
        .lineLimit(2)
    }

    @ViewBuilder
    private var statusPill: some View {
        switch event.review.status {
        case "pending":
            Pill(text: "Pending", tint: Theme.warning, symbol: "hourglass")
        case "approved":
            if event.review.autoApproved {
                Pill(text: "Auto", tint: .secondary, symbol: "bolt.fill")
            } else {
                Pill(text: "Approved", tint: Theme.positive, symbol: "checkmark")
            }
        case "rejected":
            Pill(text: "Rejected", tint: Theme.danger, symbol: "xmark")
        default:
            EmptyView()
        }
    }

    private static func fieldName(_ field: String) -> String {
        switch field {
        case "column_id": return "Column"
        case "board_id": return "Board"
        case "due_on": return "Due date"
        case "body": return "Comment"
        default:
            let words = field.replacingOccurrences(of: "_", with: " ")
            return words.prefix(1).uppercased() + String(words.dropFirst())
        }
    }

    /// A snapshot value as short text, with ids turned into names.
    private func display(_ value: JSONValue?, field: String) -> String? {
        guard let value else { return nil }
        switch value {
        case .null:
            return "none"
        case .bool(let flag):
            return flag ? "yes" : "no"
        case .number(let number):
            return Fmt.num(number)
        case .string(let text):
            if field == "column_id" { return refs?.columns[text] ?? text }
            if field == "board_id" { return refs?.boards[text] ?? text }
            if field == "priority" { return TasksFormat.priorityTitle(text) }
            if text.isEmpty { return "empty" }
            let flat = text.replacingOccurrences(of: "\n", with: " ")
            return flat.count > 80 ? String(flat.prefix(80)) + "…" : flat
        case .array(let items):
            let names = items.compactMap { $0.string }
            return names.isEmpty ? "none" : names.joined(separator: ", ")
        case .object:
            return "…"
        }
    }
}
