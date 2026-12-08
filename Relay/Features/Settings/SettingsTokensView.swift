import Foundation
import SwiftUI

/// An API / agent token as `GET /tokens` returns it (server schema `Token`; the secret is never listed).
struct SettingsToken: Decodable, Identifiable, Hashable {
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

    enum CodingKeys: String, CodingKey {
        case id, name, kind, scope, prefix, revoked
        case requiresReview = "requires_review"
        case canSkipReview = "can_skip_review"
        case createdAt = "created_at"
        case lastUsedAt = "last_used_at"
        case revokedAt = "revoked_at"
    }
}

struct SettingsTokenList: Decodable {
    var tokens: [SettingsToken]
}

/// Lists tokens; swipe to revoke.
struct SettingsTokensView: View {
    @Environment(Session.self) private var session

    @State private var tokens: [SettingsToken] = []
    @State private var loaded = false
    @State private var showRevoked = false
    @State private var pendingRevoke: SettingsToken?
    @State private var revoking: String?
    @State private var loadError: String?
    @State private var error: String?

    var body: some View {
        List {
            Section {
                Toggle("Show revoked", isOn: $showRevoked)
            }
            Section {
                ForEach(tokens) { token in
                    SettingsTokenRow(token: token, busy: revoking == token.id, isCurrent: token.id == session.me?.actor.id)
                        .swipeActions(edge: .trailing) {
                            if !token.revoked {
                                Button {
                                    pendingRevoke = token
                                } label: {
                                    Label("Revoke", systemImage: "xmark.circle")
                                }
                                .tint(.red)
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
            } footer: {
                if loaded && !tokens.isEmpty {
                    Text("Swipe left on a token to revoke it. Create new tokens on the Relay website.")
                }
            }
        }
        .overlay {
            if !loaded {
                if let loadError {
                    EmptyHint(title: "Couldn't load tokens", systemImage: "exclamationmark.triangle", message: loadError)
                } else {
                    ProgressView()
                }
            } else if tokens.isEmpty {
                EmptyHint(title: "No tokens", systemImage: "key", message: "Create tokens for agents and scripts on the Relay website.")
            }
        }
        .navigationTitle("Tokens")
        .inlineTitle()
        .refreshable { await load() }
        .task(id: showRevoked) { await load() }
        .confirmationDialog(revokeTitle, isPresented: revokeShown, titleVisibility: .visible, presenting: pendingRevoke) { token in
            Button("Revoke", role: .destructive) {
                Task { await revoke(token) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Anything using this token stops working immediately. If it's the token this app signed in with, you'll be signed out.")
        }
        .errorAlert($error)
    }

    private var revokeShown: Binding<Bool> {
        Binding(get: { pendingRevoke != nil }, set: { if !$0 { pendingRevoke = nil } })
    }

    private var revokeTitle: String {
        guard let pendingRevoke else { return "" }
        return "Revoke “" + pendingRevoke.name + "”?"
    }

    private func load() async {
        guard let api = session.api else { return }
        let query: [String: String?] = showRevoked ? ["include_revoked": "true"] : [:]
        do {
            let list: SettingsTokenList = try await api.get("/tokens", query: query)
            tokens = list.tokens
            loaded = true
            loadError = nil
        } catch {
            if error is CancellationError { return }
            if let relay = error as? RelayError, case .network(let e) = relay, e.code == .cancelled { return }
            if loaded { self.error = error.localizedDescription } else { loadError = error.localizedDescription }
        }
    }

    private func revoke(_ token: SettingsToken) async {
        guard let api = session.api else { return }
        revoking = token.id
        defer { revoking = nil }
        do {
            let _: SettingsToken = try await api.send("DELETE", "/tokens/\(token.id)")
            await load()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct SettingsTokenRow: View {
    let token: SettingsToken
    let busy: Bool
    /// The token this app is signed in with (revoking it signs you out).
    var isCurrent: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: token.kind == "agent" ? "cpu" : "person.fill")
                .foregroundStyle(token.revoked ? Color.secondary : Color.accentColor)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(token.name)
                        .font(.body.weight(.medium))
                        .strikethrough(token.revoked)
                    if isCurrent {
                        Text("This app")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    if token.revoked {
                        Text("Revoked")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.red)
                    }
                }
                Text(kindLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(usageLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if busy { ProgressView() }
        }
        .accessibilityElement(children: .combine)
    }

    private var kindLine: String {
        var parts = [token.kind.capitalized, token.scope == "write" ? "Read & write" : "Read only"]
        if token.requiresReview { parts.append("Needs sign-off") }
        if token.canSkipReview { parts.append("Can skip sign-off") }
        parts.append(token.prefix + "…")
        return parts.joined(separator: " · ")
    }

    private var usageLine: String {
        if token.revoked, let at = token.revokedAt { return "Revoked " + RelayDate.relative(at) }
        if let used = token.lastUsedAt { return "Last used " + RelayDate.relative(used) }
        return "Never used"
    }
}
