import Foundation
import NarrasonEngineCore
import NarrasonLocalSettings
import NarrasonTerminalCore

@MainActor func makeLocalVoiceService(repository: LocalConfigurationRepository) -> SharedVoiceService {
    SharedVoiceService(repository: repository, credentials: {
        let store = LocalCredentialStore()
        return try ["payAsYouGo": store.read(.payAsYouGo, interactive: true) ?? "", "tokenPlan": store.read(.tokenPlan, interactive: true) ?? ""]
    }, audition: { payload in try await NativeNarrationEngine().preview(payload) })
}
