import SwiftUI

/// A card tile in a board column: ref, priority, title, labels, due date and pending sign-off.
struct BoardCardRow: View {
    let card: Card
    let today: String
    @Environment(SyncStore.self) private var store

    init(card: Card, today: String) {
        self.card = card
        self.today = today
    }

    private var overdue: Bool { BoardFormat.isOverdue(card, today: today) }
    private var shownLabels: [String] { Array(card.labels.prefix(4)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 6) {
                if card.priority != "none" {
                    Circle()
                        .fill(priorityColor(card.priority))
                        .frame(width: 8, height: 8)
                        .accessibilityLabel("\(card.priority) priority")
                }
                Text(card.ref)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if let pending = card.pendingReviews, pending > 0 {
                    BoardStatusBadge(text: "\(pending) to sign off", color: .orange)
                }
                if let comments = card.commentCount, comments > 0 {
                    HStack(spacing: 2) {
                        Image(systemName: "text.bubble")
                        Text("\(comments)")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(comments) comments")
                }
            }
            Text(card.title)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !card.labels.isEmpty {
                HStack(spacing: 4) {
                    ForEach(shownLabels, id: \.self) { name in
                        LabelChip(name: name, label: store.label(name))
                    }
                    if card.labels.count > shownLabels.count {
                        Text("+\(card.labels.count - shownLabels.count)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let due = card.dueOn {
                Label(RelayDate.friendlyDay(due, today: today), systemImage: overdue ? "exclamationmark.circle" : "calendar")
                    .font(.caption)
                    .foregroundStyle(overdue ? Color.red : Color.secondary)
            }
        }
        .padding(10)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary)
        }
        .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// A small coloured capsule ("Pending sign-off", "Approved"…).
struct BoardStatusBadge: View {
    let text: String
    let color: Color

    init(text: String, color: Color) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}
