import Foundation
import SwiftUI

/// An API / agent token as `GET /tokens` returns it (server schema `Token`; the secret is never listed).
struct AgentToken: Decodable, Identifiable, Hashable {
    var id: String
    var name: String
    /// human | agent
    var kind: String
    /// read | write
    var scope: String
    var requiresReview: Bool
    var canSkipReview: Bool
    var prefix: String
    var createdAt: String
    var lastUsedAt: String?
    var revoked: Bool
    var revokedAt: String?

    var isAgent: Bool { kind == "agent" }

    enum CodingKeys: String, CodingKey {
        case id, name, kind, scope, prefix, revoked
        case requiresReview = "requires_review"
        case canSkipReview = "can_skip_review"
        case createdAt = "created_at"
        case lastUsedAt = "last_used_at"
        case revokedAt = "revoked_at"
    }
}

struct AgentTokenList: Decodable {
    var tokens: [AgentToken]
}

/// Connected agents: who can read and write your Relay, through the API and MCP. Agents first,
/// then your own devices and keys. Swipe (or long-press) to revoke.
struct AgentsScreen: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store

    @State private var tokens: [AgentToken] = []
    @State private var loaded = false
    @State private var showRevoked = false
    @State private var pendingRevoke: AgentToken?
    @State private var revoking: String?
    @State private var loadError: String?
    @State private var error: String?

    init() {}

    var body: some View {
        List {
            Section {
                intro
            }
            .listRowBackground(Theme.surface)

            if !loaded {
                Section {
                    if let loadError {
                        EmptyState(symbol: "exclamationmark.triangle", title: "Couldn't load agents", message: loadError, tint: Theme.warning, actionTitle: "Try again") {
                            Task { await load() }
                        }
                    } else {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    }
                }
                .listRowBackground(Color.clear)
            } else {
                tokenSection("Agents", tokens: agents, empty: "No agents connected yet.")
                tokenSection("Your devices & keys", tokens: humans, empty: nil)
            }

            Section {
                Toggle("Show revoked", isOn: $showRevoked)
                if let web = session.serverURL {
                    Link(destination: web) {
                        HStack(spacing: Theme.Space.m) {
                            IconBadge("plus", tint: Theme.agent, size: .small)
                            Text("Connect a new agent")
                                .foregroundStyle(Color.primary)
                            Spacer(minLength: Theme.Space.s)
                            Image(systemName: "arrow.up.right")
                                .imageScale(.small)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: {
                Text("Create tokens for new agents on the Relay website → Settings. Agent tokens need your sign-off by default.")
            }
            .listRowBackground(Theme.surface)
        }
        .groupedList()
        .canvasList()
        .navigationTitle("Connected agents")
        .inlineTitle()
        .refreshable { await load() }
        .task(id: showRevoked) { await load() }
        .confirmationDialog(revokeTitle, isPresented: revokeShown, titleVisibility: .visible, presenting: pendingRevoke) { token in
            Button(isCurrent(token) ? "Revoke and sign out" : "Revoke", role: .destructive) {
                Task { await revoke(token) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { token in
            if isCurrent(token) {
                Text("This is the token this app is signed in with. Revoking it signs you out of Relay on this device right away.")
            } else if token.isAgent {
                Text("\(token.name) stops working immediately and can no longer read or change anything in Relay. Its past changes stay.")
            } else {
                Text("Anything using this token stops working immediately.")
            }
        }
        .errorAlert($error)
    }

    // MARK: - Sections

    private var intro: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            IconBadge("sparkles", tint: Theme.agent)
            Text("Agents log and update things for you through Relay's API and MCP. Changes from agents that require review wait in your Inbox.")
                .font(Theme.Typo.rowSubtitle)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Theme.Space.xs)
    }

    @ViewBuilder private func tokenSection(_ title: String, tokens: [AgentToken], empty: String?) -> some View {
        if !tokens.isEmpty || empty != nil {
            Section {
                if tokens.isEmpty, let empty {
                    Text(empty)
                        .font(Theme.Typo.rowSubtitle)
                        .foregroundStyle(.secondary)
                }
                ForEach(tokens) { token in
                    AgentTokenRow(token: token, busy: revoking == token.id, isCurrent: isCurrent(token))
                        .swipeActions(edge: .trailing) {
                            if !token.revoked {
                                Button {
                                    pendingRevoke = token
                                } label: {
                                    Label("Revoke", systemImage: "xmark.circle")
                                }
                                .tint(Theme.danger)
                            }
                        }
                        .contextMenu {
                            if !token.revoked {
                                Button(role: .destructive) {
                                    pendingRevoke = token
                                } label: {
                                    Label("Revoke", systemImage: "xmark.circle")
                                }
                            }
                        }
                }
            } header: {
                Text(title)
            }
            .listRowBackground(Theme.surface)
        }
    }

    private var agents: [AgentToken] { sorted(tokens.filter { $0.isAgent }) }
    private var humans: [AgentToken] { sorted(tokens.filter { !$0.isAgent }) }

    /// Live tokens first, most recently used first; never-used ones after.
    private func sorted(_ list: [AgentToken]) -> [AgentToken] {
        list.sorted { a, b in
            if a.revoked != b.revoked { return !a.revoked }
            return (a.lastUsedAt ?? "", a.name) > (b.lastUsedAt ?? "", b.name)
        }
    }

    private func isCurrent(_ token: AgentToken) -> Bool {
        token.id == session.me?.actor.id
    }

    private var revokeShown: Binding<Bool> {
        Binding(get: { pendingRevoke != nil }, set: { if !$0 { pendingRevoke = nil } })
    }

    private var revokeTitle: String {
        guard let pendingRevoke else { return "" }
        return "Revoke “" + pendingRevoke.name + "”?"
    }

    // MARK: - Loading

    private func load() async {
        guard let api = session.api else { return }
        let query: [String: String?] = showRevoked ? ["include_revoked": "true"] : [:]
        do {
            let list: AgentTokenList = try await api.get("/tokens", query: query)
            withAnimation(Theme.animation) {
                tokens = list.tokens
                loaded = true
            }
            loadError = nil
        } catch {
            if LifeStore.isCancellation(error) { return }
            if loaded { self.error = error.localizedDescription } else { loadError = error.localizedDescription }
        }
    }

    private func revoke(_ token: AgentToken) async {
        guard let api = session.api else { return }
        let current = isCurrent(token)
        revoking = token.id
        defer { revoking = nil }
        do {
            let _: AgentToken = try await api.send("DELETE", "/tokens/\(token.id)")
            if current {
                // This app's own token: sign out cleanly, like Settings → Sign out.
                store.clear()
                session.signOut()
                return
            }
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Row

/// A token: who it is, when it was last used, what it may do.
struct AgentTokenRow: View {
    let token: AgentToken
    let busy: Bool
    /// The token this app is signed in with (revoking it signs you out).
    var isCurrent: Bool = false

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            IconBadge(symbol, tint: token.revoked ? .secondary : (token.isAgent ? Theme.agent : .secondary))
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(token.name)
                    .font(Theme.Typo.rowTitle)
                    .strikethrough(token.revoked)
                    .foregroundStyle(token.revoked ? Color.secondary : Color.primary)
                    .lineLimit(1)
                Text(usageLine)
                    .font(Theme.Typo.rowSubtitle)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(detailLine)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !pills.isEmpty {
                    HStack(spacing: Theme.Space.xs) {
                        ForEach(pills.indices, id: \.self) { i in
                            let pill = pills[i]
                            Pill(text: pill.text, tint: pill.tint, symbol: pill.symbol)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            if busy { ProgressView() }
        }
        .padding(.vertical, Theme.Space.xs)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        if token.isAgent { return "sparkles" }
        let name = token.name.lowercased()
        if isCurrent || ["iphone", "ipad", "ios", "phone", "app"].contains(where: { name.contains($0) }) { return "iphone" }
        return "key.fill"
    }

    private var usageLine: String {
        if token.revoked, let at = token.revokedAt { return "Revoked " + RelayDate.relative(at) }
        if let used = token.lastUsedAt { return "Last used " + RelayDate.relative(used) }
        return "Never used"
    }

    private var detailLine: String {
        var parts = [token.scope == "write" ? "Read & write" : "Read only"]
        if token.canSkipReview { parts.append("can skip sign-off") }
        parts.append(token.prefix + "…")
        return parts.joined(separator: " · ")
    }

    private struct TokenPill {
        var text: String
        var tint: Color
        var symbol: String?
    }

    private var pills: [TokenPill] {
        var out: [TokenPill] = []
        if isCurrent { out.append(TokenPill(text: "This app", tint: Theme.accent, symbol: "iphone")) }
        if token.revoked {
            out.append(TokenPill(text: "Revoked", tint: Theme.danger, symbol: nil))
        } else if token.requiresReview {
            out.append(TokenPill(text: "Needs sign-off", tint: Theme.agent, symbol: "checkmark.seal"))
        }
        return out
    }
}
