import Foundation
import SwiftUI

/// Everything that changed, newest first (`GET /events`), grouped by day, paged with `before_seq`.
struct InboxHistoryList: View {
    @Environment(Session.self) private var session
    @Environment(LifeStore.self) private var life

    @State private var events: [Event] = []
    @State private var refs = Refs(columns: [:], boards: [:], cards: [:])
    @State private var nextBeforeSeq: Int?
    @State private var hasMore = false
    @State private var loaded = false
    @State private var loadingMore = false
    @State private var loadError: String?
    @State private var error: String?
    @State private var agentsOnly = false

    private static let pageSize = "50"

    var body: some View {
        List {
            Section {
                HStack(spacing: Theme.Space.s) {
                    Chip(title: "Everyone", isSelected: !agentsOnly) { agentsOnly = false }
                    Chip(title: "Agents", symbol: "sparkles", tint: Theme.agent, isSelected: agentsOnly) { agentsOnly = true }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if loaded && shown.isEmpty {
                Section {
                    EmptyState(symbol: "clock.arrow.circlepath", title: agentsOnly ? "No agent activity yet" : "No activity yet")
                        .listRowBackground(Color.clear)
                }
            }
            ForEach(days, id: \.day) { group in
                Section {
                    ForEach(group.events) { event in
                        InboxEventRow(event: event, refs: refs, showStatus: true, showActor: true)
                            .padding(.vertical, Theme.Space.xs)
                            .listRowBackground(Theme.surface)
                    }
                } header: {
                    Text(RelayDate.friendlyDay(group.day, today: life.todayDate))
                        .font(Theme.Typo.eyebrow)
                }
            }
            if hasMore {
                Section {
                    Button {
                        Task { await loadMore() }
                    } label: {
                        HStack {
                            Spacer()
                            if loadingMore { ProgressView() } else { Text("Load older") }
                            Spacer()
                        }
                    }
                    .disabled(loadingMore)
                    .listRowBackground(Theme.surface)
                }
            }
        }
        .groupedList()
        .canvasList()
        .overlay {
            if !loaded {
                if let loadError {
                    EmptyState(symbol: "wifi.exclamationmark", title: "Couldn't load history", message: loadError, actionTitle: "Try again") {
                        Task { await reload() }
                    }
                } else {
                    ProgressView()
                }
            }
        }
        .refreshable { await reload() }
        .task { if !loaded { await reload() } }
        .errorAlert($error)
    }

    private var shown: [Event] {
        agentsOnly ? events.filter { $0.actor.isAgent } : events
    }

    private struct DayGroup { var day: String; var events: [Event] }

    private var days: [DayGroup] {
        var order: [String] = []
        var byDay: [String: [Event]] = [:]
        for e in shown {
            let day = RelayDate.parse(e.createdAt).map { RelayDate.day($0) } ?? String(e.createdAt.prefix(10))
            if byDay[day] == nil { order.append(day) }
            byDay[day, default: []].append(e)
        }
        return order.map { DayGroup(day: $0, events: byDay[$0] ?? []) }
    }

    private func reload() async {
        guard let api = session.api else { return }
        do {
            let page: EventPage = try await api.get("/events", query: ["limit": Self.pageSize])
            events = page.events
            refs = page.refs
            hasMore = page.hasMore
            nextBeforeSeq = page.nextBeforeSeq
            loaded = true
            loadError = nil
        } catch {
            if LifeStore.isCancellation(error) { return }
            if loaded { self.error = error.localizedDescription } else { loadError = error.localizedDescription }
        }
    }

    private func loadMore() async {
        guard let api = session.api, let before = nextBeforeSeq, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page: EventPage = try await api.get("/events", query: ["limit": Self.pageSize, "before_seq": String(before)])
            let known = Set(events.map { $0.id })
            events.append(contentsOf: page.events.filter { !known.contains($0.id) })
            refs.columns.merge(page.refs.columns) { _, new in new }
            refs.boards.merge(page.refs.boards) { _, new in new }
            refs.cards.merge(page.refs.cards) { _, new in new }
            hasMore = page.hasMore
            nextBeforeSeq = page.nextBeforeSeq
        } catch {
            if LifeStore.isCancellation(error) { return }
            self.error = error.localizedDescription
        }
    }
}
