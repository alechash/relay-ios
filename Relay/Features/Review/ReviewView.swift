import Foundation
import SwiftUI

enum ReviewMode: String, CaseIterable, Identifiable {
    case pending
    case activity

    var id: String { rawValue }
    var title: String { self == .pending ? "Pending" : "Activity" }
}

/// Sign-off: changes agents made that wait for approval, plus the full activity log.
struct ReviewView: View {
    @State private var mode: ReviewMode = .pending

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                switch mode {
                case .pending:
                    ReviewPendingList()
                case .activity:
                    ReviewActivityList()
                }
            }
            .navigationTitle("Sign-off")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Show", selection: $mode) {
                        ForEach(ReviewMode.allCases) { m in
                            Text(m.title).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 260)
                }
            }
        }
    }
}

/// What a bulk approve / reject applies to (asked for confirmation first).
struct ReviewBulk: Identifiable {
    var approve: Bool
    /// "all 12 pending changes", "5 changes by Claude"
    var what: String
    var selector: JSONBody
    var id: String { (approve ? "approve:" : "reject:") + what }
}

/// `POST /reviews/reject` result (RejectResult plus the reverts that failed).
struct ReviewRejectResponse: Decodable {
    struct Failure: Decodable {
        var eventId: String
        var error: String
        enum CodingKeys: String, CodingKey {
            case error
            case eventId = "event_id"
        }
    }

    var rejected: Int
    var revertErrors: [Failure]

    enum CodingKeys: String, CodingKey {
        case rejected
        case revertErrors = "revert_errors"
    }
}

struct ReviewPendingList: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store

    @State private var queue: ReviewQueue?
    @State private var loadError: String?
    @State private var error: String?
    @State private var busy: Set<String> = []
    @State private var bulk: ReviewBulk?

    var body: some View {
        List {
            if let queue, queue.pendingCount > 0 {
                Section {
                    HStack(spacing: 10) {
                        Button {
                            bulk = ReviewBulk(approve: true, what: allText(queue), selector: ["all": .bool(true)])
                        } label: {
                            Label("Approve all", systemImage: "checkmark.circle")
                                .frame(maxWidth: .infinity)
                        }
                        .tint(.green)
                        Button(role: .destructive) {
                            bulk = ReviewBulk(approve: false, what: allText(queue), selector: ["all": .bool(true)])
                        } label: {
                            Label("Reject all", systemImage: "arrow.uturn.backward.circle")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(!busy.isEmpty)
                } footer: {
                    Text("Rejecting undoes the change.")
                }

                if !queue.groups.isEmpty {
                    Section("By agent") {
                        ForEach(queue.groups, id: \.self) { group in
                            ReviewGroupRow(group: group)
                                .swipeActions(edge: .leading) {
                                    Button {
                                        bulk = ReviewBulk(approve: true, what: groupText(group), selector: selector(for: group, in: queue))
                                    } label: {
                                        Label("Approve", systemImage: "checkmark")
                                    }
                                    .tint(.green)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button {
                                        bulk = ReviewBulk(approve: false, what: groupText(group), selector: selector(for: group, in: queue))
                                    } label: {
                                        Label("Reject", systemImage: "arrow.uturn.backward")
                                    }
                                    .tint(.red)
                                }
                        }
                    }
                }

                Section {
                    ForEach(queue.events) { event in
                        VStack(alignment: .leading, spacing: 8) {
                            ReviewEventRow(event: event, refs: queue.refs)
                            HStack(spacing: 10) {
                                Button {
                                    Task { await act(approve: true, selector: ["event_ids": JSONValue([event.id])], key: event.id) }
                                } label: {
                                    Label("Approve", systemImage: "checkmark")
                                }
                                .tint(.green)
                                Button(role: .destructive) {
                                    Task { await act(approve: false, selector: ["event_ids": JSONValue([event.id])], key: event.id) }
                                } label: {
                                    Label("Reject", systemImage: "arrow.uturn.backward")
                                }
                                Spacer(minLength: 0)
                                if busy.contains(event.id) { ProgressView() }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(busy.contains(event.id) || busy.contains("bulk"))
                        }
                    }
                } header: {
                    Text("Changes")
                } footer: {
                    if queue.events.count < queue.pendingCount {
                        Text("Showing \(queue.events.count) of \(queue.pendingCount). Approve or reject these to see the rest.")
                    }
                }
            }
        }
        .overlay {
            if let queue {
                if queue.pendingCount == 0 {
                    EmptyHint(title: "All signed off", systemImage: "checkmark.seal", message: "Changes made by agents show up here for you to approve or reject.")
                }
            } else if let loadError {
                EmptyHint(title: "Couldn't load sign-off", systemImage: "exclamationmark.triangle", message: loadError)
            } else {
                ProgressView()
            }
        }
        .refreshable { await load() }
        .task { await load() }
        .confirmationDialog(dialogTitle, isPresented: bulkShown, titleVisibility: .visible, presenting: bulk) { b in
            if b.approve {
                Button("Approve") {
                    Task { await act(approve: true, selector: b.selector, key: "bulk") }
                }
            } else {
                Button("Reject and undo", role: .destructive) {
                    Task { await act(approve: false, selector: b.selector, key: "bulk") }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { b in
            Text(b.approve ? "These changes stay as they are." : "These changes will be undone where possible.")
        }
        .errorAlert($error)
    }

    // MARK: - Helpers

    private var bulkShown: Binding<Bool> {
        Binding(get: { bulk != nil }, set: { if !$0 { bulk = nil } })
    }

    private var dialogTitle: String {
        guard let bulk else { return "" }
        return (bulk.approve ? "Approve " : "Reject ") + bulk.what + "?"
    }

    private func allText(_ queue: ReviewQueue) -> String {
        let n = queue.pendingCount
        return n == 1 ? "1 pending change" : "all \(n) pending changes"
    }

    private func groupText(_ group: ReviewQueue.Group) -> String {
        "\(group.count) change\(group.count == 1 ? "" : "s") by \(group.actor.name)"
    }

    /// A session's changes by session id; changes made outside a session by their event ids.
    private func selector(for group: ReviewQueue.Group, in queue: ReviewQueue) -> JSONBody {
        if let sessionId = group.sessionId {
            return ["session_id": .string(sessionId), "actor_id": .string(group.actor.id)]
        }
        let ids = queue.events.filter { $0.actor.id == group.actor.id && $0.sessionId == nil }.map { $0.id }
        return ["event_ids": JSONValue(ids)]
    }

    // MARK: - Network

    private func load() async {
        guard let api = session.api else { return }
        do {
            let fresh: ReviewQueue = try await api.get("/reviews")
            queue = fresh
            loadError = nil
        } catch {
            if error is CancellationError { return }
            if let relay = error as? RelayError, case .network(let e) = relay, e.code == .cancelled { return }
            if queue == nil { loadError = error.localizedDescription } else { self.error = error.localizedDescription }
        }
    }

    private func act(approve: Bool, selector: JSONBody, key: String) async {
        guard let api = session.api else { return }
        busy.insert(key)
        defer { busy.remove(key) }
        do {
            if approve {
                let _: ApproveResult = try await api.send("POST", "/reviews/approve", selector)
            } else {
                let result: ReviewRejectResponse = try await api.send("POST", "/reviews/reject", selector)
                Task { await store.sync(api) }
                if !result.revertErrors.isEmpty {
                    let n = result.revertErrors.count
                    let first = result.revertErrors[0].error
                    self.error = "Rejected \(result.rejected), but \(n) change\(n == 1 ? "" : "s") couldn't be undone because \(n == 1 ? "it was" : "they were") edited afterwards. \(first)"
                }
            }
        } catch {
            self.error = error.localizedDescription
        }
        await load()
    }
}

/// One agent / session's batch of pending changes.
struct ReviewGroupRow: View {
    let group: ReviewQueue.Group

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: group.actor.kind == "agent" ? "cpu" : "person.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(group.actor.name)
                    .font(.subheadline.weight(.semibold))
                if let client = group.client, !client.isEmpty {
                    Text(client)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text("\(group.count)")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .accessibilityLabel("\(group.count) changes")
            }
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        var parts = ["\(group.count) change\(group.count == 1 ? "" : "s")"]
        if group.cards > 0 { parts.append("\(group.cards) card\(group.cards == 1 ? "" : "s")") }
        parts.append(timeRange)
        return parts.joined(separator: " · ")
    }

    private var timeRange: String {
        guard let first = RelayDate.parse(group.firstAt), let last = RelayDate.parse(group.lastAt) else {
            return RelayDate.relative(group.lastAt)
        }
        let start = first.formatted(date: .abbreviated, time: .shortened)
        if abs(last.timeIntervalSince(first)) < 60 { return start }
        let sameDay = Calendar.current.isDate(first, inSameDayAs: last)
        let end = sameDay ? last.formatted(date: .omitted, time: .shortened) : last.formatted(date: .abbreviated, time: .shortened)
        return start + " – " + end
    }
}
