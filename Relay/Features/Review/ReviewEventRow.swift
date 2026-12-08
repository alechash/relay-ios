import Foundation
import SwiftUI

/// Renders event snapshot values (JSON) compactly for before → after diffs.
enum ReviewValueFormat {
    static func render(_ value: JSONValue?, field: String = "", refs: Refs? = nil) -> String {
        guard let value else { return "—" }
        switch value {
        case .null:
            return "none"
        case .bool(let b):
            return b ? "yes" : "no"
        case .number(let n):
            return Fmt.num(n)
        case .string(let s):
            if let refs {
                if field.hasSuffix("column_id"), let name = refs.columns[s] { return name }
                if field.hasSuffix("board_id"), let name = refs.boards[s] { return name }
                if field.hasSuffix("card_id"), let card = refs.cards[s] { return "\(card.ref) \(card.title)" }
            }
            return s.isEmpty ? "empty" : clip(s.replacingOccurrences(of: "\n", with: " "))
        case .array(let items):
            if items.isEmpty { return "none" }
            let parts: [String] = items.map { item in item.string ?? ReviewValueFormat.render(item) }
            return clip(parts.joined(separator: ", "))
        case .object(let object):
            if object.isEmpty { return "{}" }
            let parts: [String] = object.keys.sorted().map { key in key + ": " + ReviewValueFormat.render(object[key]) }
            return clip(parts.joined(separator: ", "))
        }
    }

    static func clip(_ s: String, max: Int = 120) -> String {
        s.count > max ? String(s.prefix(max - 1)) + "…" : s
    }

    static func fieldName(_ field: String) -> String {
        field.replacingOccurrences(of: "_", with: " ")
    }
}

/// One changed field: old and new value, already formatted.
struct ReviewDiffItem: Hashable {
    var label: String
    var old: String
    var new: String
}

/// pending / approved / rejected / auto badge.
struct ReviewStatusBadge: View {
    let review: Review

    private var info: (title: String, color: Color)? {
        switch review.status {
        case "pending": return (title: "Pending", color: Color.orange)
        case "approved":
            if review.autoApproved { return (title: "Auto", color: Color.blue) }
            return (title: "Approved", color: Color.green)
        case "rejected": return (title: "Rejected", color: Color.red)
        default: return nil
        }
    }

    var body: some View {
        if let info {
            Text(info.title)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(info.color.opacity(0.15), in: Capsule())
                .foregroundStyle(info.color)
        }
    }
}

/// A recorded change: who, what, which fields (with before → after), why, when.
struct ReviewEventRow: View {
    let event: Event
    let refs: Refs
    var showStatus = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: event.actor.kind == "agent" ? "cpu" : "person.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(event.actor.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if let client = event.client, !client.isEmpty {
                    Text(client)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if showStatus { ReviewStatusBadge(review: event.review) }
                Text(RelayDate.relative(event.createdAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Text(summary)
                .font(.subheadline)

            if let context {
                Text(context)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if !event.changes.isEmpty {
                Text("Changed: " + event.changes.map(ReviewValueFormat.fieldName).joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ForEach(diffs, id: \.self) { diff in
                ReviewDiffLine(diff: diff)
            }

            if let reason = event.reason, !reason.isEmpty {
                Label(reason, systemImage: "text.bubble")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if showStatus, let note = event.review.note, !note.isEmpty {
                Label(note, systemImage: "checkmark.seal")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - Text

    private var summary: String {
        let verb: String
        switch event.action {
        case "create": verb = "Created"
        case "update": verb = "Updated"
        case "move": verb = "Moved"
        case "archive": verb = "Archived"
        case "restore": verb = "Restored"
        case "delete": verb = "Deleted"
        case "revert": verb = "Reverted"
        case "revoke": verb = "Revoked"
        default: verb = event.action.replacingOccurrences(of: "_", with: " ").capitalized
        }
        var kind = event.entityType
        if event.entityType == "log", let logKind = snap("kind") { kind = logKind + " entry" }
        if let name = entityName, !name.isEmpty { return "\(verb) \(kind) \(name)" }
        return "\(verb) \(kind)"
    }

    private func snap(_ key: String) -> String? {
        (event.after?[key] ?? event.before?[key])?.string
    }

    private var entityName: String? {
        switch event.entityType {
        case "card":
            if let card = refs.cards[event.entityId] { return "\(card.ref) \(card.title)" }
            if let card = event.card {
                let s = [card.ref, card.title].compactMap { $0 }.joined(separator: " ")
                if !s.isEmpty { return s }
            }
            return snap("title")
        case "comment":
            return snap("body").map { "“" + ReviewValueFormat.clip($0, max: 60) + "”" }
        case "column":
            return refs.columns[event.entityId] ?? snap("name")
        case "board":
            return refs.boards[event.entityId] ?? snap("name")
        default:
            return snap("title") ?? snap("name")
        }
    }

    /// "on #12 Title · Board · Column" where it adds something to the summary.
    private var context: String? {
        var parts: [String] = []
        if event.entityType != "card", let cardId = event.cardId {
            if let card = refs.cards[cardId] {
                parts.append("on \(card.ref) \(card.title)")
            } else if let card = event.card, let ref = card.ref {
                parts.append("on \(ref)")
            }
        }
        if event.entityType != "board", let boardId = event.boardId, let board = refs.boards[boardId] {
            parts.append(board)
        }
        if event.entityType == "card", let columnId = snap("column_id"), let column = refs.columns[columnId] {
            parts.append(column)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: - Diffs

    /// Before → after for the changed fields of an update (nested objects such as a log's `data`
    /// are expanded one level so only the changed keys show).
    private var diffs: [ReviewDiffItem] {
        guard event.action != "create", let before = event.before, let after = event.after else { return [] }
        var out: [ReviewDiffItem] = []
        for field in event.changes {
            let old = before[field]
            let new = after[field]
            if let oldObject = old?.object, let newObject = new?.object {
                let keys = Set(oldObject.keys).union(newObject.keys).sorted()
                for key in keys where oldObject[key] != newObject[key] {
                    out.append(ReviewDiffItem(
                        label: ReviewValueFormat.fieldName(field + "." + key),
                        old: ReviewValueFormat.render(oldObject[key], field: key, refs: refs),
                        new: ReviewValueFormat.render(newObject[key], field: key, refs: refs)
                    ))
                }
            } else if old != nil || new != nil {
                out.append(ReviewDiffItem(
                    label: ReviewValueFormat.fieldName(field),
                    old: ReviewValueFormat.render(old, field: field, refs: refs),
                    new: ReviewValueFormat.render(new, field: field, refs: refs)
                ))
            }
            if out.count >= 8 { break }
        }
        return Array(out.prefix(8))
    }
}

struct ReviewDiffLine: View {
    let diff: ReviewDiffItem

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(diff.label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(diff.old)
                    .strikethrough()
                    .foregroundStyle(.red)
                Image(systemName: "arrow.right")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("changed to")
                Text(diff.new)
                    .foregroundStyle(.green)
            }
            .font(.caption)
            .lineLimit(2)
        }
        .padding(.leading, 8)
        .accessibilityElement(children: .combine)
    }
}
