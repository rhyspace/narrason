import SwiftUI

@main
struct NarrasonApp: App {
    @StateObject private var manager = NarrationManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView(manager: manager)
        }
    }
}

