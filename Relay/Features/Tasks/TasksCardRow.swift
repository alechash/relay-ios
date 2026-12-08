import Foundation
import SwiftUI

/// A card as a row on the board canvas: title (with "Needs sign-off" when an agent's change waits
/// for you), a meta line (priority dot, ref, due date, comments) and a line with who last touched it
/// (when that was an agent) and its labels.
struct TasksCardRow: View {
    let card: Card
    let today: String
    @Environment(SyncStore.self) private var store
    @Environment(LifeStore.self) private var life

    init(card: Card, today: String) {
        self.card = card
        self.today = today
    }

    private var overdue: Bool { TasksFormat.isOverdue(card, today: today) }
    private var needsSignOff: Bool { (life.pendingByCard[card.id] ?? 0) > 0 }
    private var byAgent: Bool { card.updatedBy.isAgent }
    private var shownLabels: [String] { Array(card.labels.prefix(4)) }
    private var commentCount: Int { store.comments(on: card.id).count }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text(card.title)
                    .font(Theme.Typo.rowTitle)
                    .foregroundStyle(card.completedAt == nil ? Color.primary : Color.secondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if needsSignOff {
                    Pill(text: "Needs sign-off", tint: Theme.warning)
                }
            }
            metaLine
            if byAgent || !card.labels.isEmpty {
                TasksFlowLayout(spacing: Theme.Space.xs) {
                    if byAgent {
                        ActorTag(card.updatedBy)
                    }
                    ForEach(shownLabels, id: \.self) { name in
                        LabelChip(name: name, label: store.label(name))
                    }
                    if card.labels.count > shownLabels.count {
                        Text("+\(card.labels.count - shownLabels.count)")
                            .font(Theme.Typo.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var metaLine: some View {
        HStack(spacing: Theme.Space.s) {
            if card.priority != "none" {
                Circle()
                    .fill(priorityColor(card.priority))
                    .frame(width: 8, height: 8)
                    .accessibilityLabel("\(card.priority) priority")
            }
            Text(card.ref)
                .monospacedDigit()
            if let due = card.dueOn {
                HStack(spacing: Theme.Space.xs) {
                    Image(systemName: overdue ? "exclamationmark.circle.fill" : "calendar")
                    Text(RelayDate.friendlyDay(due, today: today))
                }
                .foregroundStyle(overdue ? Theme.danger : Color.secondary)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(dueDescription(due))
            }
            if commentCount > 0 {
                HStack(spacing: Theme.Space.xs) {
                    Image(systemName: "text.bubble")
                    Text("\(commentCount)")
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(commentCount) comments")
            }
        }
        .font(Theme.Typo.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private func dueDescription(_ due: String) -> String {
        let day = RelayDate.friendlyDay(due, today: today)
        return overdue ? "Overdue, due \(day)" : "Due \(day)"
    }
}

/// Lays chips out left to right, wrapping onto new lines; items on a line are centred vertically.
nonisolated struct TasksFlowLayout: Layout {
    var spacing: CGFloat = 4
    var lineSpacing: CGFloat = 4

    nonisolated private struct Line {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeLines(_ subviews: Subviews, maxWidth: CGFloat) -> ([Line], [CGSize]) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var result: [Line] = []
        var current = Line()
        for (index, size) in sizes.enumerated() {
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if !current.indices.isEmpty && needed > maxWidth {
                result.append(current)
                current = Line()
                current.indices = [index]
                current.width = size.width
                current.height = size.height
            } else {
                current.indices.append(index)
                current.width = needed
                current.height = max(current.height, size.height)
            }
        }
        if !current.indices.isEmpty { result.append(current) }
        return (result, sizes)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let (lines, _) = computeLines(subviews, maxWidth: maxWidth)
        guard !lines.isEmpty else { return .zero }
        let widest = lines.map(\.width).max() ?? 0
        let height = lines.map(\.height).reduce(0, +) + lineSpacing * CGFloat(lines.count - 1)
        return CGSize(width: proposal.width.map { min(widest, $0) } ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (lines, sizes) = computeLines(subviews, maxWidth: bounds.width)
        var y = bounds.minY
        for line in lines {
            var x = bounds.minX
            for index in line.indices {
                let size = sizes[index]
                let point = CGPoint(x: x, y: y + (line.height - size.height) / 2)
                subviews[index].place(at: point, anchor: .topLeading, proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }
}
