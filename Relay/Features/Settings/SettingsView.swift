import Foundation
import SwiftUI

/// Account, sync, life-log settings, tokens and sign-out.
struct SettingsView: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store

    @State private var confirmSignOut = false
    @State private var confirmResync = false

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                syncSection
                lifeLogSection

                Section("Access") {
                    NavigationLink {
                        SettingsTokensView()
                    } label: {
                        Label("Tokens", systemImage: "key")
                    }
                    if let docs = session.serverURL?.appendingPathComponent("docs") {
                        Link(destination: docs) {
                            Label("Server docs", systemImage: "book")
                        }
                    }
                }

                Section {
                    Button("Sign out", role: .destructive) { confirmSignOut = true }
                        .confirmationDialog("Sign out of Relay?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                            Button("Sign out", role: .destructive) {
                                store.clear()
                                session.signOut()
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("The copy of your boards on this device will be removed.")
                        }
                }
            }
            .navigationTitle("Settings")
            .task {
                if session.me == nil { await session.refreshMe() }
            }
        }
    }

    // MARK: - Sections

    private var accountSection: some View {
        Section("Account") {
            if let me = session.me {
                LabeledContent("Signed in as", value: me.actor.name)
                LabeledContent("Kind", value: me.actor.kind.capitalized)
                LabeledContent("Access", value: me.scope == "write" ? "Read & write" : "Read only")
            } else {
                LabeledContent("Signed in as", value: "…")
            }
            LabeledContent("Server", value: session.serverURL?.host ?? "—")
            if let me = session.me {
                LabeledContent("Server version", value: me.serverVersion)
                LabeledContent("API version", value: "v\(me.apiVersion)")
            }
        }
    }

    private var syncSection: some View {
        Section {
            LabeledContent("Last synced") {
                if store.isSyncing {
                    ProgressView()
                } else if let last = store.lastSynced {
                    TimelineView(.periodic(from: Date(), by: 30)) { _ in
                        Text(last.formatted(.relative(presentation: .named)))
                    }
                } else {
                    Text("Never")
                }
            }
            Button("Sync now") {
                if let api = session.api { Task { await store.sync(api) } }
            }
            .disabled(store.isSyncing || session.api == nil)
            Button("Re-download everything") { confirmResync = true }
                .disabled(store.isSyncing || session.api == nil)
                .confirmationDialog("Re-download everything?", isPresented: $confirmResync, titleVisibility: .visible) {
                    Button("Re-download") {
                        if let api = session.api { Task { await store.resync(api) } }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Fetches a fresh copy of all boards, cards, habits and the library from the server.")
                }
            if let syncError = store.syncError {
                Text(syncError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Sync")
        } footer: {
            Text("Boards, cards, habits and the library are kept on this device and synced when the app opens.")
        }
    }

    private var lifeLogSection: some View {
        Section("Life log") {
            NavigationLink {
                SettingsLogView()
            } label: {
                LabeledContent("Targets & time zone", value: timezoneSummary)
            }
        }
    }

    private var timezoneSummary: String {
        guard let settings = store.logSettings else { return "" }
        return settings.timezone ?? settings.effectiveTimezone ?? "UTC"
    }
}
