import SwiftUI

@main
struct RelayApp: App {
    @State private var session = Session()
    @State private var store = SyncStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(session)
                .environment(store)
        }
    }
}
