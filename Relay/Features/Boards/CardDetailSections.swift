import SwiftUI

/// The card's labels with remove buttons, plus a field and a menu of existing labels to add one.
/// Adds use `POST /cards/{id}/labels`; removes use `PATCH /cards/{id}` with `remove_labels`
/// (the server reads DELETE inputs from the query string, which RelayAPI.send doesn't send).
struct CardLabelsSection: View {
    let card: Card
    let onUpdated: (Card) -> Void
    @Binding var errorMessage: String?
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @State private var newLabel = ""
    @State private var working = false

    init(card: Card, errorMessage: Binding<String?>, onUpdated: @escaping (Card) -> Void) {
        self.card = card
        self._errorMessage = errorMessage
        self.onUpdated = onUpdated
    }

    private var trimmedLabel: String { newLabel.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Known labels the card doesn't have yet.
    private var suggestions: [RelayLabel] {
        let have = Set(card.labels.map { $0.lowercased() })
        return Array(store.labels.filter { !have.contains($0.name.lowercased()) }.prefix(40))
    }

    var body: some View {
        Section {
            ForEach(card.labels, id: \.self) { name in
                HStack {
                    LabelChip(name: name, label: store.label(name))
                    Spacer()
                    Button {
                        Task { await removeLabel(name) }
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .disabled(working)
                    .accessibilityLabel("Remove label \(name)")
                }
            }
            HStack(spacing: 10) {
                TextField("Add label", text: $newLabel)
                    .autocorrectionDisabled()
                    .onSubmit { Task { await addLabel(newLabel) } }
                if !suggestions.isEmpty {
                    Menu {
                        ForEach(suggestions) { known in
                            Button(known.name) { Task { await addLabel(known.name) } }
                        }
                    } label: {
                        Image(systemName: "tag")
                    }
                    .disabled(working)
                    .accessibilityLabel("Choose an existing label")
                }
                if working {
                    ProgressView()
                } else {
                    Button {
                        Task { await addLabel(newLabel) }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .disabled(trimmedLabel.isEmpty)
                    .accessibilityLabel("Add label")
                }
            }
        } header: {
            Text("Labels")
        }
    }

    private func addLabel(_ raw: String) async {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !working, let api = session.api else { return }
        working = true
        defer { working = false }
        do {
            let updated: Card = try await api.send("POST", "/cards/\(card.id)/labels", ["labels": .array([.string(name)])])
            newLabel = ""
            onUpdated(updated)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removeLabel(_ name: String) async {
        guard !working, let api = session.api else { return }
        working = true
        defer { working = false }
        do {
            let updated: Card = try await api.send("PATCH", "/cards/\(card.id)", ["remove_labels": .array([.string(name)])])
            onUpdated(updated)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Comments from the local cache, newest last, with a composer.
struct CardCommentsSection: View {
    let cardId: String
    @Binding var errorMessage: String?
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @State private var draft = ""
    @State private var sending = false

    init(cardId: String, errorMessage: Binding<String?>) {
        self.cardId = cardId
        self._errorMessage = errorMessage
    }

    private var trimmedDraft: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let comments = store.comments(on: cardId)
        Section {
            if comments.isEmpty {
                Text("No comments yet").foregroundStyle(.secondary)
            }
            ForEach(comments) { comment in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(comment.author.name).font(.subheadline.weight(.semibold))
                        if comment.author.kind == "agent" {
                            Image(systemName: "cpu")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("Agent")
                        }
                        Spacer()
                        Text(RelayDate.relative(comment.createdAt))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(comment.body)
                        .textSelection(.enabled)
                }
                .padding(.vertical, 2)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Add a comment", text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                if sending {
                    ProgressView()
                } else {
                    Button {
                        Task { await sendComment() }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill").font(.title2)
                    }
                    .buttonStyle(.borderless)
                    .disabled(trimmedDraft.isEmpty)
                    .accessibilityLabel("Send comment")
                }
            }
        } header: {
            Text("Comments")
        }
    }

    private func sendComment() async {
        let text = trimmedDraft
        guard !text.isEmpty, !sending, let api = session.api else { return }
        sending = true
        defer { sending = false }
        do {
            let comment: Comment = try await api.send("POST", "/cards/\(cardId)/comments", ["body": .string(text)])
            store.upsert(comment)
            draft = ""
            Task { await store.sync(api) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
