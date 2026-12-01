import SwiftUI

@main
struct NarrasonLocalApp: App {
    init() {
        #if targetEnvironment(simulator)
        LibrarySimulatorAcceptance.runIfRequested()
        #endif
    }
    var body: some Scene { WindowGroup { ContentView(manager: .shared) } }
}
