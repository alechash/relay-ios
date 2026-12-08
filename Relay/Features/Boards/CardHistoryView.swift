import SwiftUI

/// `GET /cards/{id}/history` (the response also carries card_id and ref, which aren't needed).
private struct CardHistoryResponse: Decodable {
    var events: [Event]
    var refs: Refs
}

/// A card's change history, newest first.
struct CardHistoryView: View {
    let cardId: String
    @Environment(Session.self) private var session
    @State private var events: [Event] = []
    @State private var refs: Refs?
    @State private var loading = true
    @State private var errorMessage: String?

    init(cardId: String) {
        self.cardId = cardId
    }

    var body: some View {
        List {
            ForEach(Array(events.reversed())) { event in
                CardHistoryRow(event: event, refs: refs)
            }
        }
        .overlay {
            if events.isEmpty {
                if loading {
                    ProgressView()
                } else {
                    EmptyHint(title: "No history", systemImage: "clock.arrow.circlepath")
                }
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
            let response: CardHistoryResponse = try await api.get("/cards/\(cardId)/history")
            events = response.events
            refs = response.refs
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// One event: who, what, when, why, and its sign-off status.
struct CardHistoryRow: View {
    let event: Event
    let refs: Refs?

    init(event: Event, refs: Refs?) {
        self.event = event
        self.refs = refs
    }

    private var actionText: String {
        let isComment = event.entityType == "comment"
        switch event.action {
        case "create": return isComment ? "commented" : "created the card"
        case "update": return isComment ? "edited a comment" : "edited"
        case "delete": return isComment ? "deleted a comment" : "deleted"
        case "move": return "moved"
        case "archive": return "archived"
        case "restore": return "restored"
        case "revert": return "reverted a change"
        default: return event.action.replacingOccurrences(of: "_", with: " ")
        }
    }

    /// "To do → Doing" for moves; otherwise the changed fields.
    private var detail: String? {
        if event.action == "move" {
            let from = columnName(event.before?["column_id"]?.string)
            let to = columnName(event.after?["column_id"]?.string)
            if let from, let to { return "\(from) → \(to)" }
            if let to { return "to \(to)" }
        }
        if event.entityType == "comment", let text = event.after?["body"]?.string, !text.isEmpty {
            return text
        }
        let fields = event.changes.map { $0.replacingOccurrences(of: "_", with: " ") }
        return fields.isEmpty ? nil : "Changed " + fields.joined(separator: ", ")
    }

    private func columnName(_ id: String?) -> String? {
        guard let id else { return nil }
        return refs?.columns[id] ?? id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(event.actor.name).font(.subheadline.weight(.semibold))
                Text(actionText).font(.subheadline)
                Spacer(minLength: 8)
                Text(RelayDate.relative(event.createdAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
            if let reason = event.reason, !reason.isEmpty {
                Text("“\(reason)”")
                    .font(.footnote)
                    .italic()
            }
            HStack(spacing: 6) {
                reviewBadge
                if event.revertedBy != nil {
                    BoardStatusBadge(text: "Reverted", color: .purple)
                }
                Text("via \(event.via)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var reviewBadge: some View {
        switch event.review.status {
        case "pending":
            BoardStatusBadge(text: "Pending sign-off", color: .orange)
        case "approved":
            BoardStatusBadge(text: event.review.autoApproved ? "Auto-approved" : "Approved", color: .green)
        case "rejected":
            BoardStatusBadge(text: "Rejected", color: .red)
        default:
            EmptyView()
        }
    }
}
