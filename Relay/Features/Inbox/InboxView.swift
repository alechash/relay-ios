import Foundation
import SwiftUI

/// Sign-off, as an inbox: what your agents changed that needs your OK, grouped by agent and
/// session, in plain language. Approve keeps a change; reject undoes it. History shows everything
/// that happened, by anyone.
struct InboxView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case pending = "Needs review"
        case history = "History"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .pending

    var body: some View {
        NavigationStack {
            Group {
                switch mode {
                case .pending: InboxPendingList()
                case .history: InboxHistoryList()
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                Picker("Show", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, Theme.Space.l)
                .padding(.bottom, Theme.Space.s)
                .background(Theme.canvas)
            }
            .navigationTitle("Inbox")
            .inlineTitle()
        }
    }
}

/// A batch to approve or reject, confirmed first.
struct InboxBulk: Identifiable {
    var approve: Bool
    /// "all 12 changes", "5 changes by Claude"
    var what: String
    var selector: JSONBody
    var id: String { (approve ? "approve:" : "reject:") + what }
}

/// `POST /reviews/reject` result.
struct InboxRejectResponse: Decodable {
    struct Failure: Decodable {
        var eventId: String
        var error: String
        enum CodingKeys: String, CodingKey { case error; case eventId = "event_id" }
    }
    var rejected: Int
    var revertErrors: [Failure]
    enum CodingKeys: String, CodingKey { case rejected; case revertErrors = "revert_errors" }
}

/// One agent session's pending changes.
struct InboxGroupModel: Identifiable {
    var group: ReviewQueue.Group
    var events: [Event]
    var id: String { (group.sessionId ?? "-") + ":" + group.actor.id }
}

struct InboxPendingList: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(LifeStore.self) private var life

    @State private var queue: ReviewQueue?
    @State private var loadError: String?
    @State private var error: String?
    @State private var busy: Set<String> = []
    @State private var bulk: InboxBulk?
    @State private var approvedCount = 0
    @State private var rejectedCount = 0

    var body: some View {
        ScreenScroll(spacing: Theme.Space.l) {
            if let queue {
                if queue.pendingCount == 0 {
                    EmptyState(
                        symbol: "checkmark.seal.fill",
                        title: "All caught up",
                        message: "When an agent changes something that needs your OK, it shows up here.",
                        tint: Theme.positive
                    )
                    .padding(.top, Theme.Space.xxl)
                } else {
                    summaryCard(queue)
                    ForEach(groups(queue)) { model in
                        groupCard(model, queue: queue)
                    }
                    if queue.events.count < queue.pendingCount {
                        Text("Showing \(queue.events.count) of \(queue.pendingCount). Review these to see the rest.")
                            .font(Theme.Typo.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
            } else if let loadError {
                EmptyState(symbol: "wifi.exclamationmark", title: "Couldn't load the inbox", message: loadError, actionTitle: "Try again") {
                    Task { await load() }
                }
                .padding(.top, Theme.Space.xxl)
            } else {
                LoadingCard(height: 120)
                LoadingCard(height: 220)
            }
        }
        .refreshable { await load() }
        .task { await load() }
        .confirmationDialog(dialogTitle, isPresented: bulkShown, titleVisibility: .visible, presenting: bulk) { b in
            if b.approve {
                Button("Approve") { Task { await act(approve: true, selector: b.selector, key: "bulk") } }
            } else {
                Button("Reject and undo", role: .destructive) { Task { await act(approve: false, selector: b.selector, key: "bulk") } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { b in
            Text(b.approve ? "These changes stay as they are." : "These changes will be undone where possible.")
        }
        .sensoryFeedback(.success, trigger: approvedCount)
        .sensoryFeedback(.impact(weight: .medium), trigger: rejectedCount)
        .errorAlert($error)
    }

    // MARK: - Cards

    private func summaryCard(_ queue: ReviewQueue) -> some View {
        let agents = Array(Set(queue.groups.map { $0.actor.name })).sorted()
        return VStack(alignment: .leading, spacing: Theme.Space.l) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                IconBadge("sparkles", tint: Theme.agent, size: .large)
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(queue.pendingCount == 1 ? "1 change waiting" : "\(queue.pendingCount) changes waiting")
                        .font(Theme.Typo.sectionTitle)
                    Text("From " + ListFormatter.localizedString(byJoining: agents) + ". Approve to keep, reject to undo.")
                        .font(Theme.Typo.rowSubtitle)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: Theme.Space.s) {
                Button {
                    bulk = InboxBulk(approve: true, what: allText(queue), selector: ["all": true])
                } label: {
                    Label("Approve all", systemImage: "checkmark")
                }
                .buttonStyle(.relayPrimary(Theme.positive))
                Button {
                    bulk = InboxBulk(approve: false, what: allText(queue), selector: ["all": true])
                } label: {
                    Label("Reject all", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.relaySecondary(Theme.danger, fullWidth: true))
            }
            .disabled(!busy.isEmpty)
        }
        .surfaceCard()
    }

    private func groupCard(_ model: InboxGroupModel, queue: ReviewQueue) -> some View {
        let group = model.group
        let key = "group:" + model.id
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: Theme.Space.m) {
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    ActorTag(group.actor)
                    Text(groupDetail(group))
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: Theme.Space.s)
                if busy.contains(key) {
                    ProgressView()
                } else {
                    Menu {
                        Button {
                            Task { await act(approve: true, selector: selector(for: model), key: key) }
                        } label: {
                            Label("Approve these \(group.count)", systemImage: "checkmark")
                        }
                        Button(role: .destructive) {
                            bulk = InboxBulk(approve: false, what: "\(group.count) change\(group.count == 1 ? "" : "s") by \(group.actor.name)", selector: selector(for: model))
                        } label: {
                            Label("Reject these \(group.count)", systemImage: "arrow.uturn.backward")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.body.weight(.semibold))
                            .frame(width: 32, height: 32)
                            .background(Theme.raised, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Actions for \(group.actor.name)'s changes")
                }
            }
            .padding(.bottom, Theme.Space.m)

            ForEach(Array(model.events.enumerated()), id: \.element.id) { index, event in
                if index > 0 { RowDivider(badge: .small) }
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    InboxEventRow(event: event, refs: queue.refs)
                    HStack(spacing: Theme.Space.s) {
                        Spacer(minLength: 0)
                        if busy.contains(event.id) {
                            ProgressView().controlSize(.small)
                        }
                        Button {
                            Task { await act(approve: false, selector: ["event_ids": JSONValue([event.id])], key: event.id) }
                        } label: {
                            Label("Reject", systemImage: "arrow.uturn.backward")
                        }
                        .buttonStyle(.relaySecondary(Theme.danger))
                        Button {
                            Task { await act(approve: true, selector: ["event_ids": JSONValue([event.id])], key: event.id) }
                        } label: {
                            Label("Approve", systemImage: "checkmark")
                        }
                        .buttonStyle(.relaySecondary(Theme.positive))
                    }
                    .disabled(busy.contains(event.id) || busy.contains("bulk") || busy.contains(key))
                }
                .padding(.vertical, Theme.Space.m)
            }
        }
        .surfaceCard()
    }

    // MARK: - Helpers

    private func groups(_ queue: ReviewQueue) -> [InboxGroupModel] {
        var used = Set<String>()
        var out: [InboxGroupModel] = []
        for g in queue.groups {
            let events = queue.events.filter { $0.actor.id == g.actor.id && $0.sessionId == g.sessionId && !used.contains($0.id) }
            events.forEach { used.insert($0.id) }
            if !events.isEmpty { out.append(InboxGroupModel(group: g, events: events)) }
        }
        // Anything the summary didn't group (shouldn't happen, but never hide a change).
        let rest = queue.events.filter { !used.contains($0.id) }
        if let first = rest.first {
            let g = ReviewQueue.Group(sessionId: nil, actor: first.actor, client: first.client, count: rest.count, cards: 0, firstAt: first.createdAt, lastAt: rest.last?.createdAt ?? first.createdAt)
            out.append(InboxGroupModel(group: g, events: rest))
        }
        return out
    }

    private func groupDetail(_ g: ReviewQueue.Group) -> String {
        var parts = ["\(g.count) change\(g.count == 1 ? "" : "s")"]
        if let first = RelayDate.parse(g.firstAt) {
            parts.append(first.formatted(.relative(presentation: .named)))
        }
        if let client = g.client, !client.isEmpty { parts.append(client) }
        return parts.joined(separator: " · ")
    }

    private var bulkShown: Binding<Bool> {
        Binding(get: { bulk != nil }, set: { if !$0 { bulk = nil } })
    }

    private var dialogTitle: String {
        guard let bulk else { return "" }
        return (bulk.approve ? "Approve " : "Reject ") + bulk.what + "?"
    }

    private func allText(_ queue: ReviewQueue) -> String {
        queue.pendingCount == 1 ? "1 change" : "all \(queue.pendingCount) changes"
    }

    /// A session's changes by session id; changes outside a session by their event ids.
    private func selector(for model: InboxGroupModel) -> JSONBody {
        if let sessionId = model.group.sessionId {
            return ["session_id": .string(sessionId), "actor_id": .string(model.group.actor.id)]
        }
        return ["event_ids": JSONValue(model.events.map { $0.id })]
    }

    // MARK: - Network

    private func load() async {
        guard let api = session.api else { return }
        do {
            let fresh: ReviewQueue = try await api.get("/reviews", query: ["limit": "500"])
            withAnimation(Theme.spring) { queue = fresh }
            life.setPending(fresh)
            loadError = nil
        } catch {
            if LifeStore.isCancellation(error) { return }
            if queue == nil { loadError = error.localizedDescription } else { self.error = error.localizedDescription }
        }
    }

    private func act(approve: Bool, selector: JSONBody, key: String) async {
        guard let api = session.api else { return }
        busy.insert(key)
        defer { busy.remove(key) }
        do {
            if approve {
                let r: ApproveResult = try await api.send("POST", "/reviews/approve", selector)
                approvedCount += 1
                if r.approved > 1 { life.show(Toast(message: "Approved \(r.approved) changes", symbol: "checkmark", tint: Theme.positive)) }
            } else {
                let result: InboxRejectResponse = try await api.send("POST", "/reviews/reject", selector)
                rejectedCount += 1
                life.show(Toast(message: result.rejected == 1 ? "Rejected and undone" : "Rejected \(result.rejected) changes", symbol: "arrow.uturn.backward", tint: Theme.danger))
                if !result.revertErrors.isEmpty {
                    let n = result.revertErrors.count
                    self.error = "\(n) change\(n == 1 ? "" : "s") couldn't be undone because \(n == 1 ? "it was" : "they were") edited afterwards. \(result.revertErrors[0].error)"
                }
                Task {
                    await store.sync(api)
                    await life.didChange()
                }
            }
        } catch {
            self.error = error.localizedDescription
        }
        await load()
    }
}
