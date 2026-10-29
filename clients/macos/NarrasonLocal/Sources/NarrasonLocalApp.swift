import SwiftUI
import NarrasonEngineCore

@main
struct NarrasonLocalApp: App {
    private let backend = LocalEngineBackend()

    var body: some Scene {
        WindowGroup {
            LocalAppView(backend: backend).frame(minWidth: 520, minHeight: 440)
        }
        .defaultSize(width: 640, height: 560)
    }
}
