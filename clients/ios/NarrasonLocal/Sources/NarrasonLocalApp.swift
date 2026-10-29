import SwiftUI
import NarrasonEngineCore

@main
struct NarrasonLocalApp: App {
    private let backend = LocalEngineBackend()

    var body: some Scene {
        WindowGroup { LocalAppView(backend: backend) }
    }
}
