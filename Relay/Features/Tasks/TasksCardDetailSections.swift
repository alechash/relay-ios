import Foundation
import SwiftUI

/// The card's labels as chips (each with a remove button) and a well to add one, by typing or from
/// a menu of existing labels. Adds use `POST /cards/{id}/labels`; removes use `PATCH /cards/{id}`
/// with `remove_labels` (the server reads DELETE inputs from the query string, which
/// RelayAPI.send doesn't send).
struct TasksCardLabels: View {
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

    private var trimmedLabel: String { TasksFormat.trimmed(newLabel) }

    /// Known labels the card doesn't have yet.
    private var suggestions: [RelayLabel] {
        let have = Set(card.labels.map { $0.lowercased() })
        return Array(store.labels.filter { !have.contains($0.name.lowercased()) }.prefix(40))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            if !card.labels.isEmpty {
                TasksFlowLayout(spacing: Theme.Space.s, lineSpacing: Theme.Space.s) {
                    ForEach(card.labels, id: \.self) { name in
                        HStack(spacing: Theme.Space.xs) {
                            LabelChip(name: name, label: store.label(name))
                            Button {
                                Task { await removeLabel(name) }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .imageScale(.small)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .disabled(working)
                            .accessibilityLabel("Remove label \(name)")
                        }
                    }
                }
            }
            HStack(spacing: Theme.Space.s) {
                TextField("Add a label", text: $newLabel)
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
                            .imageScale(.large)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(trimmedLabel.isEmpty ? Color.secondary : Theme.accent)
                    .disabled(trimmedLabel.isEmpty)
                    .accessibilityLabel("Add label")
                }
            }
            .raisedWell(padding: Theme.Space.s)
        }
    }

    private func addLabel(_ raw: String) async {
        let name = TasksFormat.trimmed(raw)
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

/// Comments from the local cache, oldest first, each with who wrote it, plus a composer.
struct TasksCardComments: View {
    let cardId: String
    @Binding var errorMessage: String?
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @State private var draft = ""
    @State private var sending = false
    @State private var sentCount = 0

    init(cardId: String, errorMessage: Binding<String?>) {
        self.cardId = cardId
        self._errorMessage = errorMessage
    }

    private var trimmedDraft: String { TasksFormat.trimmed(draft) }

    var body: some View {
        let comments = store.comments(on: cardId)
        ScreenSection(title: "Comments", detail: comments.isEmpty ? nil : "\(comments.count)") {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                if comments.isEmpty {
                    Text("No comments yet. Agents post progress and findings here.")
                        .font(Theme.Typo.rowSubtitle)
                        .foregroundStyle(.secondary)
                }
                ForEach(comments) { comment in
                    commentView(comment)
                    Divider()
                }
                if comments.isEmpty {
                    Divider()
                }
                composer
            }
            .surfaceCard()
        }
        .sensoryFeedback(.success, trigger: sentCount)
    }

    private func commentView(_ comment: Comment) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                ActorTag(comment.author)
                Spacer(minLength: Theme.Space.s)
                Text(RelayDate.relative(comment.createdAt))
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
            }
            Text(Self.markdown(comment.body))
                .font(.body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: Theme.Space.s) {
            TextField("Add a comment", text: $draft, axis: .vertical)
                .lineLimit(1...6)
                .raisedWell(padding: Theme.Space.s)
            if sending {
                ProgressView()
                    .padding(.bottom, Theme.Space.xs)
            } else {
                Button {
                    Task { await sendComment() }
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(trimmedDraft.isEmpty ? Color.secondary : Theme.accent)
                .disabled(trimmedDraft.isEmpty)
                .accessibilityLabel("Send comment")
            }
        }
    }

    /// Agents write Markdown; show its inline styling (bold, code, links) and keep line breaks.
    private static func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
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
            sentCount += 1
            Task { await store.sync(api) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
