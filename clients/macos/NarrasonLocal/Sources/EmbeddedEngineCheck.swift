import Foundation
import NarrasonEngineCore
import NarrasonLocalSettings
import NarrasonTerminalCore

/// Explicit diagnostic entrypoint only. A normal launch never reads credentials.
@MainActor enum EmbeddedEngineCheck {
    static func run() async {
        let live = CommandLine.arguments.contains("--embedded-engine-live-test")
        do {
            guard live else {
                do { try NativeEngineConfiguration.validate(.object([:])); exit(1) }
                catch { print("Shared Swift configuration validation: OK"); exit(0) }
            }
            let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            let repository = NarrasonLocalSettings.LocalConfigurationRepository(directory: root.appendingPathComponent("NarrasonLocal/Settings"), sharedReaders: true)
            let config = try TerminalReaderConfiguration(responseData: await repository.exportConfiguration())
            let store = LocalCredentialStore(), interactive = CommandLine.arguments.contains("--authorize-credentials")
            let keys = try NativeEngineCredentials(payAsYouGo: store.read(.payAsYouGo, interactive: interactive) ?? "", tokenPlan: store.read(.tokenPlan, interactive: interactive) ?? "")
            var frames = 0
            _ = try await NativeNarrationEngine().synthesize(request: .init(input: "这是一条共享 Swift 内核验证。", voice: "auto", oralizationRatio: nil, speed: nil, terminalId: "mac-diagnostic"), configuration: config, credentials: keys, onAccepted: { _ in }, onAudio: { _ in frames += 1 })
            print("Shared Swift generation completed; PCM frames: \(frames)"); exit(frames > 0 ? 0 : 1)
        } catch { print("Swift engine check failed; credential/provider payloads omitted"); exit(1) }
    }
}
