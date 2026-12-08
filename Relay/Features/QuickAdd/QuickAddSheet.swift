import SwiftUI

enum QuickAddRoute: Hashable {
    case food, saved, water, workout, metric, journal
}

/// One place to log anything by hand: instant water, then a tile per kind of entry. Most logging
/// comes from agents, so this stays small and fast, and says so.
struct QuickAddSheet: View {
    @Environment(AppRouter.self) private var router
    @Environment(LifeStore.self) private var life
    @Environment(SyncStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var path: [QuickAddRoute] = []
    @State private var adding: Double?

    private var date: String? { router.quickAddDate }

    var body: some View {
        NavigationStack(path: $path) {
            ScreenScroll(spacing: Theme.Space.l) {
                if let date {
                    Pill(text: "Logging to \(RelayDate.friendlyDay(date, today: life.todayDate))", tint: Theme.accent, symbol: "calendar")
                }

                if date == nil {
                    waterCard
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.Space.s), GridItem(.flexible(), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
                    tile(.food, kind: .food, title: "Food", subtitle: "A meal or snack")
                    if !store.liveLibrary.isEmpty {
                        tile(.saved, symbol: "bookmark.fill", tint: LifeKind.food.tint, title: "Saved", subtitle: "From your library")
                    }
                    tile(.workout, kind: .workout, title: "Workout", subtitle: "Training or a session")
                    tile(.metric, kind: .metric, title: "Body", subtitle: "Weight, sleep, HR…")
                    tile(.journal, kind: .journal, title: "Journal", subtitle: "How the day went")
                    tile(.water, kind: .water, title: "Water", subtitle: date == nil ? "Custom amount" : "Any amount")
                }

                HStack(alignment: .top, spacing: Theme.Space.m) {
                    IconBadge("sparkles", tint: Theme.agent, size: .small)
                    VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                        Text("Your agents can log this for you")
                            .font(Theme.Typo.rowSubtitle.weight(.semibold))
                        Text("Tell one “had oatmeal with berries and a coffee” and it logs the food with nutrition. It shows up on Today, marked with the agent's name.")
                            .font(Theme.Typo.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .surfaceCard(padding: Theme.Space.m)
            }
            .navigationTitle("Log")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .navigationDestination(for: QuickAddRoute.self) { route in
                destination(route)
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: - Pieces

    private var waterCard: some View {
        HStack(spacing: Theme.Space.m) {
            IconBadge(.water)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text("Water").font(Theme.Typo.rowTitle)
                Text("\(Fmt.num(life.today?.waterMl ?? 0)) ml today")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: Theme.Space.s)
            ForEach([250.0, 500.0], id: \.self) { ml in
                Button {
                    adding = ml
                    Task {
                        await life.addWater(ml)
                        adding = nil
                        dismiss()
                    }
                } label: {
                    if adding == ml { ProgressView().controlSize(.small) } else { Text("+\(Fmt.num(ml))") }
                }
                .buttonStyle(.relaySecondary(LifeKind.water.tint))
                .disabled(adding != nil)
                .accessibilityLabel("Add \(Fmt.num(ml)) millilitres")
            }
        }
        .surfaceCard(padding: Theme.Space.m)
    }

    private func tile(_ route: QuickAddRoute, kind: LifeKind, title: String, subtitle: String) -> some View {
        tile(route, symbol: kind.symbol, tint: kind.tint, title: title, subtitle: subtitle)
    }

    private func tile(_ route: QuickAddRoute, symbol: String, tint: Color, title: String, subtitle: String) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                IconBadge(symbol, tint: tint, size: .large)
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text(title)
                        .font(Theme.Typo.rowTitle)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(Theme.Typo.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .surfaceCard(padding: Theme.Space.m)
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func destination(_ route: QuickAddRoute) -> some View {
        let done = { dismiss() }
        switch route {
        case .food: FoodForm(date: date, onDone: done)
        case .saved: SavedItemForm(date: date, onDone: done)
        case .water: WaterForm(date: date, onDone: done)
        case .workout: WorkoutForm(date: date, onDone: done)
        case .metric: MetricForm(date: date, onDone: done)
        case .journal: JournalForm(date: date, onDone: done)
        }
    }
}
