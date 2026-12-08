import SwiftUI

/// Sign-in until there's a session; then the main tabs. Syncs the local cache on launch and
/// whenever the app comes back to the foreground.
struct ContentView: View {
    @Environment(Session.self) private var session
    @Environment(SyncStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let api = session.api {
                MainTabs()
                    .task(id: session.serverURL) {
                        if let url = session.serverURL { store.open(server: url) }
                        await session.refreshMe()
                        await store.sync(api)
                    }
                    .onChange(of: scenePhase) { _, phase in
                        if phase == .active { Task { await store.sync(api) } }
                    }
            } else {
                SignInView()
            }
        }
    }
}

struct MainTabs: View {
    @Environment(Session.self) private var session

    var body: some View {
        TabView {
            Tab("Today", systemImage: "sun.max") { TodayView() }
            Tab("Log", systemImage: "list.bullet.rectangle") { LogView() }
            Tab("Boards", systemImage: "rectangle.split.3x1") { BoardsView() }
            Tab("Sign-off", systemImage: "checkmark.seal") { ReviewView() }
            Tab("Settings", systemImage: "gearshape") { SettingsView() }
        }
    }
}
