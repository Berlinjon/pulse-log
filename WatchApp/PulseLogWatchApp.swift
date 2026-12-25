import SwiftUI

@main
struct PulseLogWatchApp: App {
    @State private var manager = WatchSessionManager()

    var body: some Scene {
        WindowGroup {
            ContentView(manager: manager)
        }
    }
}
