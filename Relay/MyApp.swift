import SwiftUI

@main
struct RelayApp: App {
    @State private var session = Session()
    @State private var store = SyncStore()
    @State private var life = LifeStore()
    @State private var router = AppRouter()

    init() {
        Theme.applyChrome()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(session)
                .environment(store)
                .environment(life)
                .environment(router)
                .tint(Theme.accent)
                .foregroundStyle(Theme.ink)
        }
    }
}
