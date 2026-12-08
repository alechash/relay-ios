import SwiftUI

/// Sign-in until there's a session; then the main tabs. Refreshes today's summary and syncs the
/// local cache on launch and whenever the app comes back to the foreground.
struct ContentView: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(LifeStore.self) private var life
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let api = session.api {
                MainTabs()
                    .task(id: session.serverURL) {
                        if let url = session.serverURL { store.open(server: url) }
                        life.connect(api)
                        await life.refreshToday()
                        await session.refreshMe()
                        await store.sync(api)
                    }
                    .onChange(of: scenePhase) { _, phase in
                        guard phase == .active else { return }
                        Task {
                            await life.refreshToday()
                            await store.sync(api)
                        }
                    }
            } else {
                SignInView()
                    .onAppear { life.connect(nil) }
            }
        }
    }
}

/// Today · Timeline · Inbox · Tasks · You. Quick add, toasts and action errors live here so
/// every tab shares them.
struct MainTabs: View {
    @Environment(AppRouter.self) private var router
    @Environment(LifeStore.self) private var life

    var body: some View {
        @Bindable var router = router
        @Bindable var life = life
        TabView(selection: $router.tab) {
            Tab("Today", systemImage: "sun.max.fill", value: AppTab.today) {
                TodayView()
            }
            Tab("Timeline", systemImage: "calendar.day.timeline.left", value: AppTab.timeline) {
                TimelineScreen()
            }
            Tab("Inbox", systemImage: "tray.full.fill", value: AppTab.inbox) {
                InboxView()
            }
            .badge(life.pendingCount)
            Tab("Tasks", systemImage: "square.stack.fill", value: AppTab.tasks) {
                TasksView()
            }
            Tab("You", systemImage: "person.crop.circle.fill", value: AppTab.you) {
                YouView()
            }
        }
        .sheet(isPresented: $router.showQuickAdd) {
            QuickAddSheet()
        }
        .overlay(alignment: .bottom) {
            if let toast = life.toast {
                ToastBanner(toast: toast)
                    .padding(.horizontal, Theme.Space.l)
                    .padding(.bottom, Theme.Space.xxl * 2)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .errorAlert($life.actionError)
    }
}

/// The floating confirmation for a quick action, with Undo when it can be undone.
struct ToastBanner: View {
    let toast: Toast
    @Environment(LifeStore.self) private var life
    @State private var undoing = false

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            IconBadge(toast.symbol, tint: toast.tint, size: .small)
            Text(toast.message)
                .font(Theme.Typo.rowSubtitle.weight(.medium))
                .lineLimit(2)
            Spacer(minLength: Theme.Space.s)
            if let undo = toast.undo {
                Button {
                    undoing = true
                    Task {
                        await undo()
                        undoing = false
                        withAnimation(Theme.spring) { life.toast = nil }
                    }
                } label: {
                    if undoing { ProgressView() } else { Text("Undo") }
                }
                .buttonStyle(.relaySecondary)
                .disabled(undoing)
            }
        }
        .padding(.leading, Theme.Space.m)
        .padding(.trailing, Theme.Space.s)
        .padding(.vertical, Theme.Space.s)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
        .sensoryFeedback(.success, trigger: toast.id)
        .accessibilityElement(children: .contain)
    }
}
