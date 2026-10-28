import SwiftUI
import WidgetKit

@main
struct NarrasonApp: App {
    @StateObject private var manager = NarrationManager.shared

    init() { ControlCenter.shared.reloadAllControls() }

    var body: some Scene {
        WindowGroup {
            ContentView(manager: manager)
        }
    }
}

