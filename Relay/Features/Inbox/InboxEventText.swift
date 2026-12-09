import Foundation
import SwiftUI

/// Turns a recorded change into plain language: an icon, a sentence ("Logged food · Oatmeal"),
/// context ("on #12 · Home board") and field-level before → after diffs.
struct InboxEventText {
    let event: Event
    let refs: Refs

    // MARK: Icon

    var kind: LifeKind {
        switch event.entityType {
        case "card", "comment", "column", "board", "label": return .task
        case "log": return LifeKind(kind: snap("kind") ?? "other")
        case "habit": return .habit
        case "library": return .food
        default: return .other
        }
    }

    // MARK: Sentence

    var sentence: String {
        let name = entityName
        switch (event.entityType, event.action) {
        case ("log", "create"):
            return "Logged \(LifeKind(kind: snap("kind") ?? "").title.lowercased())" + suffix(name)
        case ("log", "update"):
            return "Edited \(LifeKind(kind: snap("kind") ?? "").title.lowercased()) entry" + suffix(name)
        case ("log", "delete"):
            return "Deleted \(LifeKind(kind: snap("kind") ?? "").title.lowercased()) entry" + suffix(name)
        case ("card", "create"):
            return "Added task" + suffix(name)
        case ("card", "move"):
            if let col = event.after?["column_id"]?.string, let column = refs.columns[col] {
                return "Moved \(name ?? "a task") to \(column)"
            }
            return "Moved task" + suffix(name)
        case ("comment", "create"):
            return "Commented" + (cardName.map { " on \($0)" } ?? "")
        case (_, "archive"):
            return "Archived \(noun)" + suffix(name)
        case (_, "restore"):
            return "Restored \(noun)" + suffix(name)
        default:
            return "\(verb) \(noun)" + suffix(name)
        }
    }

    /// The comment body, entry notes or similar, when the sentence doesn't already say it.
    var detail: String? {
        if event.entityType == "comment" { return snap("body").map { "“" + Self.clip($0, max: 140) + "”" } }
        if event.entityType == "log", event.action == "create" {
            let entry = event.after
            if let totals = entry?["data"]?["totals"]?.object, let kcal = totals["calories"]?.double {
                var parts = ["\(Fmt.num(kcal)) kcal"]
                if let p = totals["protein_g"]?.double { parts.append("\(Fmt.num(p)) g protein") }
                return parts.joined(separator: " · ")
            }
            if let ml = entry?["data"]?["amount_ml"]?.double { return "\(Fmt.num(ml)) ml" }
            if let text = entry?["data"]?["text"]?.string { return Self.clip(text, max: 140) }
            if let v = entry?["data"]?["value"]?.double {
                return [Fmt.num(v), entry?["data"]?["unit"]?.string].compactMap { $0 }.joined(separator: " ")
            }
        }
        return nil
    }

    /// "on #12 Title · Board"
    var context: String? {
        var parts: [String] = []
        if event.entityType != "card", event.entityType != "comment", let c = cardName { parts.append("on \(c)") }
        if event.entityType != "board", let b = event.boardId, let board = refs.boards[b] { parts.append(board) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: Diffs

    struct Diff: Hashable {
        var field: String
        var old: String
        var new: String
    }

    /// Before → after for the changed fields of an update (nested objects such as a log's `data`
    /// are expanded one level so only the changed keys show). At most eight.
    var diffs: [Diff] {
        guard event.action != "create", let before = event.before, let after = event.after else { return [] }
        var out: [Diff] = []
        for field in event.changes {
            let old = before[field]
            let new = after[field]
            if let o = old?.object, let n = new?.object {
                for key in Set(o.keys).union(n.keys).sorted() where o[key] != n[key] {
                    out.append(Diff(field: Self.fieldName(key), old: render(o[key], field: key), new: render(n[key], field: key)))
                }
            } else if old != nil || new != nil {
                out.append(Diff(field: Self.fieldName(field), old: render(old, field: field), new: render(new, field: field)))
            }
            if out.count >= 8 { break }
        }
        return Array(out.prefix(8))
    }

    // MARK: Helpers

    private var verb: String {
        switch event.action {
        case "create": return "Created"
        case "update": return "Edited"
        case "move": return "Moved"
        case "delete": return "Deleted"
        case "revert": return "Reverted"
        case "revoke": return "Revoked"
        default: return event.action.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    private var noun: String {
        switch event.entityType {
        case "card": return "task"
        case "log": return "\(LifeKind(kind: snap("kind") ?? "").title.lowercased()) entry"
        case "library": return "saved item"
        default: return event.entityType.replacingOccurrences(of: "_", with: " ")
        }
    }

    private func suffix(_ name: String?) -> String {
        guard let name, !name.isEmpty else { return "" }
        return " · " + name
    }

    private func snap(_ key: String) -> String? {
        (event.after?[key] ?? event.before?[key])?.string
    }

    private var cardName: String? {
        if let id = event.cardId ?? (event.entityType == "card" ? event.entityId : nil), let card = refs.cards[id] {
            return "\(card.ref) \(card.title)"
        }
        if let card = event.card {
            let s = [card.ref, card.title].compactMap { $0 }.joined(separator: " ")
            return s.isEmpty ? nil : s
        }
        return nil
    }

    private var entityName: String? {
        switch event.entityType {
        case "card": return cardName ?? snap("title")
        case "comment": return nil
        case "column": return refs.columns[event.entityId] ?? snap("name")
        case "board": return refs.boards[event.entityId] ?? snap("name")
        default: return snap("title") ?? snap("name")
        }
    }

    private func render(_ value: JSONValue?, field: String) -> String {
        guard let value else { return "—" }
        switch value {
        case .null: return "none"
        case .bool(let b): return b ? "yes" : "no"
        case .number(let n): return Fmt.num(n)
        case .string(let s):
            if field.hasSuffix("column_id"), let name = refs.columns[s] { return name }
            if field.hasSuffix("board_id"), let name = refs.boards[s] { return name }
            if field.hasSuffix("card_id"), let card = refs.cards[s] { return "\(card.ref) \(card.title)" }
            if field.hasSuffix("_at"), let d = RelayDate.parse(s) { return d.formatted(date: .abbreviated, time: .shortened) }
            return s.isEmpty ? "empty" : Self.clip(s.replacingOccurrences(of: "\n", with: " "))
        case .array(let items):
            if items.isEmpty { return "none" }
            return Self.clip(items.map { $0.string ?? render($0, field: "") }.joined(separator: ", "))
        case .object(let object):
            if object.isEmpty { return "—" }
            return Self.clip(object.keys.sorted().map { "\(Self.fieldName($0)): \(render(object[$0], field: $0))" }.joined(separator: ", "))
        }
    }

    static func clip(_ s: String, max: Int = 90) -> String {
        s.count > max ? String(s.prefix(max - 1)) + "…" : s
    }

    static func fieldName(_ field: String) -> String {
        switch field {
        case "column_id": return "Column"
        case "due_on": return "Due"
        case "occurred_at": return "Time"
        case "protein_g": return "Protein"
        case "carbs_g": return "Carbs"
        case "fat_g": return "Fat"
        case "amount_ml": return "Amount"
        default:
            let s = field.replacingOccurrences(of: "_", with: " ")
            return s.prefix(1).uppercased() + s.dropFirst()
        }
    }
}

/// pending / approved / auto / rejected
struct ReviewStatusPill: View {
    let review: Review

    var body: some View {
        switch review.status {
        case "pending": Pill(text: "Pending", tint: Theme.agent)
        case "approved":
            if review.autoApproved { Pill(text: "Auto", tint: .secondary) } else { Pill(text: "Approved", tint: Theme.positive) }
        case "rejected": Pill(text: "Rejected", tint: Theme.danger)
        default: EmptyView()
        }
    }
}

/// One change: icon, sentence, detail, reason, and (expandable) diffs.
struct InboxEventRow: View {
    let event: Event
    let refs: Refs
    var showStatus = false
    var showActor = false

    @State private var expanded = false

    var body: some View {
        let text = InboxEventText(event: event, refs: refs)
        let diffs = text.diffs
        HStack(alignment: .top, spacing: Theme.Space.m) {
            IconBadge(text.kind, size: .small)
                .padding(.top, Theme.Space.xxs)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Text(text.sentence)
                        .font(Theme.Typo.rowTitle)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Theme.Space.xs)
                    Text(RelayDate.time(event.createdAt))
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if let detail = text.detail {
                    Text(detail)
                        .font(Theme.Typo.rowSubtitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                if let context = text.context {
                    Text(context)
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let reason = event.reason, !reason.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
                        Image(systemName: "quote.opening").imageScale(.small)
                        Text(reason).lineLimit(expanded ? nil : 2)
                    }
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.agent)
                }
                if showActor || showStatus {
                    HStack(spacing: Theme.Space.s) {
                        if showActor { ActorTag(event.actor) }
                        if showStatus { ReviewStatusPill(review: event.review) }
                        if showStatus, let note = event.review.note, !note.isEmpty {
                            Text(note).font(Theme.Typo.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                if !diffs.isEmpty {
                    Button {
                        withAnimation(Theme.animation) { expanded.toggle() }
                    } label: {
                        HStack(spacing: Theme.Space.xs) {
                            Text(expanded ? "Hide changes" : "\(diffs.count) field\(diffs.count == 1 ? "" : "s") changed")
                            Image(systemName: "chevron.down")
                                .imageScale(.small)
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                        }
                        .font(Theme.Typo.caption.weight(.medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                    if expanded {
                        VStack(alignment: .leading, spacing: Theme.Space.s) {
                            ForEach(diffs, id: \.self) { InboxDiffLine(diff: $0) }
                        }
                        .raisedWell(padding: Theme.Space.s)
                        .transition(.opacity)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct InboxDiffLine: View {
    let diff: InboxEventText.Diff

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            Eyebrow(text: diff.field)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
                Text(diff.old)
                    .strikethrough()
                    .foregroundStyle(.secondary)
                Image(systemName: "arrow.right")
                    .imageScale(.small)
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("changed to")
                Text(diff.new)
                    .foregroundStyle(.primary)
            }
            .font(Theme.Typo.caption)
            .lineLimit(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
