import Foundation
import SwiftUI

/// Everything that changed, newest first (`GET /events`), paged with `before_seq`.
struct ReviewActivityList: View {
    @Environment(Session.self) private var session

    @State private var events: [Event] = []
    @State private var refs = Refs(columns: [:], boards: [:], cards: [:])
    @State private var nextBeforeSeq: Int?
    @State private var hasMore = false
    @State private var loaded = false
    @State private var loadingMore = false
    @State private var loadError: String?
    @State private var error: String?

    private static let pageSize = "50"

    var body: some View {
        List {
            ForEach(events) { event in
                ReviewEventRow(event: event, refs: refs, showStatus: true)
            }
            if hasMore {
                Button {
                    Task { await loadMore() }
                } label: {
                    HStack {
                        Spacer()
                        if loadingMore {
                            ProgressView()
                        } else {
                            Text("Load more")
                        }
                        Spacer()
                    }
                }
                .disabled(loadingMore)
            }
        }
        .overlay {
            if !loaded {
                if let loadError {
                    EmptyHint(title: "Couldn't load activity", systemImage: "exclamationmark.triangle", message: loadError)
                } else {
                    ProgressView()
                }
            } else if events.isEmpty {
                EmptyHint(title: "No activity yet", systemImage: "clock.arrow.circlepath")
            }
        }
        .refreshable { await reload() }
        .task {
            if !loaded { await reload() }
        }
        .errorAlert($error)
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
            if Self.isCancellation(error) { return }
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
            if Self.isCancellation(error) { return }
            self.error = error.localizedDescription
        }
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let relay = error as? RelayError, case .network(let urlError) = relay, urlError.code == .cancelled { return true }
        return false
    }
}
