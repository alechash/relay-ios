import Foundation
import SwiftUI

/// You: how the week is going, the things that shape your tracking (habits, library, targets),
/// the agents that work for you, and the app itself.
struct YouView: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(LifeStore.self) private var life
    @Environment(AppRouter.self) private var router

    @AppStorage("displayName") private var displayName = ""
    @State private var report: WeeklyReport?
    @State private var confirmSignOut = false
    @State private var confirmResync = false

    var body: some View {
        NavigationStack {
            ScreenScroll {
                profileCard

                ScreenSection(title: "This week") {
                    NavigationLink { TrendsScreen() } label: {
                        YouWeekCard(report: report)
                    }
                    .buttonStyle(.plain)
                }

                ScreenSection(title: "Tracking") {
                    YouLinkGroup {
                        YouLink(symbol: "chart.line.uptrend.xyaxis", tint: Theme.accent, title: "Trends", value: nil) { TrendsScreen() }
                        YouLink(symbol: LifeKind.habit.symbol, tint: LifeKind.habit.tint, title: "Habits", value: store.liveHabits.isEmpty ? nil : "\(store.liveHabits.count)") { HabitsScreen() }
                        YouLink(symbol: "bookmark.fill", tint: LifeKind.food.tint, title: "Library", value: store.liveLibrary.isEmpty ? nil : "\(store.liveLibrary.count)") { LibraryScreen() }
                        YouLink(symbol: "target", tint: LifeKind.metric.tint, title: "Targets & time zone", value: timezone) { TargetsScreen() }
                    }
                }

                ScreenSection(title: "Agents") {
                    YouLinkGroup {
                        YouLink(symbol: "sparkles", tint: Theme.agent, title: "Connected agents", value: nil) { AgentsScreen() }
                        Button { router.tab = .inbox } label: {
                            RowView(symbol: "tray.full.fill", tint: Theme.agent, title: "Waiting for sign-off") {
                                if life.pendingCount > 0 {
                                    Pill(text: "\(life.pendingCount)", tint: Theme.agent)
                                } else {
                                    Text("None").font(Theme.Typo.rowSubtitle).foregroundStyle(.secondary)
                                }
                                YouChevron()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                ScreenSection(title: "App") {
                    YouLinkGroup {
                        Button {
                            if let api = session.api { Task { await store.sync(api) } }
                        } label: {
                            RowView(symbol: "arrow.triangle.2.circlepath", tint: .secondary, title: "Sync now", subtitle: syncStatus) {
                                if store.isSyncing { ProgressView() }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isSyncing)

                        Button { confirmResync = true } label: {
                            RowView(symbol: "icloud.and.arrow.down", tint: .secondary, title: "Re-download everything")
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isSyncing)

                        if let server = session.serverURL {
                            Link(destination: server) {
                                RowView(symbol: "safari", tint: .secondary, title: "Open Relay on the web", subtitle: server.host) {
                                    Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        Button { confirmSignOut = true } label: {
                            RowView(symbol: "rectangle.portrait.and.arrow.right", tint: Theme.danger, title: "Sign out")
                        }
                        .buttonStyle(.plain)
                    }
                    if let me = session.me {
                        Text("Server \(me.serverVersion) · API v\(me.apiVersion)")
                            .font(Theme.Typo.caption)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, Theme.Space.s)
                    }
                }
            }
            .navigationTitle("You")
            .refreshable {
                await loadReport()
                if let api = session.api { await store.sync(api) }
            }
            .task {
                if session.me == nil { await session.refreshMe() }
                if report == nil { await loadReport() }
            }
            .confirmationDialog("Sign out of Relay?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) {
                    store.clear()
                    session.signOut()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your data stays on your Relay server. The copy on this device is removed.")
            }
            .confirmationDialog("Re-download everything?", isPresented: $confirmResync, titleVisibility: .visible) {
                Button("Re-download") {
                    if let api = session.api { Task { await store.resync(api) } }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Fetches a fresh copy of your tasks, habits and library from the server.")
            }
        }
    }

    /// Who you are here, and the name Today greets you by.
    private var profileCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.m) {
                Text(initials)
                    .font(Theme.Typo.sectionTitle)
                    .foregroundStyle(Theme.canvas)
                    .frame(width: 52, height: 52)
                    .background(Theme.ink, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text(session.me?.actor.name ?? "You")
                        .font(Theme.Typo.sectionTitle)
                    Text(session.serverURL?.host ?? "")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            Divider()
            HStack(spacing: Theme.Space.m) {
                Text("Greet me as")
                    .font(Theme.Typo.rowSubtitle)
                    .foregroundStyle(.secondary)
                TextField(firstName ?? "Your name", text: $displayName)
                    .font(Theme.Typo.rowTitle)
                    .multilineTextAlignment(.trailing)
                    .submitLabel(.done)
                    #if os(iOS)
                    .textInputAutocapitalization(.words)
                    #endif
                    .autocorrectionDisabled()
                    .accessibilityLabel("Greet me as")
            }
        }
        .surfaceCard()
    }

    /// A suggestion for the greeting from the account name.
    private var firstName: String? {
        session.me?.actor.name.split(separator: " ").first.map(String.init)
    }

    private var initials: String {
        let name = session.me?.actor.name ?? "You"
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "Y" : String(letters).uppercased()
    }

    private var timezone: String? {
        guard let s = store.logSettings else { return nil }
        let id = s.timezone ?? s.effectiveTimezone ?? "UTC"
        return id.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? id
    }

    private var syncStatus: String {
        if let e = store.syncError { return e }
        guard let last = store.lastSynced else { return "Never synced" }
        return "Synced " + last.formatted(.relative(presentation: .named))
    }

    private func loadReport() async {
        guard let api = session.api else { return }
        do {
            report = try await api.get("/reports/weekly")
        } catch {
            // The card shows a placeholder; Trends reports errors in detail.
        }
    }
}

/// This week vs last: four tiles and the server's highlights.
struct YouWeekCard: View {
    let report: WeeklyReport?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if let report {
                let w = report.thisWeek
                let p = report.previousWeek
                LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.Space.s), GridItem(.flexible(), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
                    tile("Avg calories", w.avgCalories, p.avgCalories, unit: "kcal", kind: .food, upIsGood: nil)
                    tile("Avg protein", w.avgProteinG, p.avgProteinG, unit: "g", kind: .food, upIsGood: true)
                    tile("Workouts", w.workouts.map { Double($0) }, p.workouts.map { Double($0) }, unit: nil, kind: .workout, upIsGood: true)
                    tile("Tasks done", Double(w.tasksCompleted), Double(p.tasksCompleted), unit: nil, kind: .task, upIsGood: true)
                }
                ForEach(report.highlights.prefix(3), id: \.self) { h in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                        Image(systemName: "sparkle").imageScale(.small).foregroundStyle(Theme.accent)
                        Text(h).font(Theme.Typo.rowSubtitle)
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 100)
            }
            HStack {
                Text("See trends").font(Theme.Typo.rowSubtitle.weight(.medium)).foregroundStyle(Theme.accent)
                Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(Theme.accent)
            }
        }
        .surfaceCard()
    }

    private func tile(_ title: String, _ value: Double?, _ previous: Double?, unit: String?, kind: LifeKind, upIsGood: Bool?) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            StatTile(title: title, value: value.map { Fmt.num($0.rounded()) } ?? "—", unit: unit, symbol: kind.symbol, tint: kind.tint)
                .overlay(alignment: .bottomTrailing) {
                    if let value, let previous, previous > 0 {
                        DeltaLabel(delta: (value - previous).rounded(), upIsGood: upIsGood)
                            .padding(Theme.Space.s)
                    }
                }
        }
    }
}

// MARK: - Grouped links

/// Rows in one card, separated by inset dividers.
struct YouLinkGroup<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content()) { subviews in
                let lastID = subviews.last?.id
                ForEach(subviews) { subview in
                    subview.padding(.vertical, Theme.Space.s)
                    if subview.id != lastID {
                        RowDivider()
                    }
                }
            }
        }
        .surfaceCard(padding: Theme.Space.m)
    }
}

/// A navigation row: icon, title, optional value and a chevron.
struct YouLink<Destination: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    let value: String?
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            RowView(symbol: symbol, tint: tint, title: title) {
                if let value {
                    Text(value).font(Theme.Typo.rowSubtitle).foregroundStyle(.secondary).lineLimit(1)
                }
                YouChevron()
            }
        }
        .buttonStyle(.plain)
    }
}

struct YouChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .accessibilityHidden(true)
    }
}
