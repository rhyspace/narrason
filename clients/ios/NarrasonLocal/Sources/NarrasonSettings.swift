import Combine
import Foundation
import NarrasonTerminalCore

@MainActor
final class NarrasonSettings: ObservableObject {
    static let shared = NarrasonSettings()

    @Published var selectedPersonaId: String
    @Published var compressionRatio: Double?
    @Published var speed: Double?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selectedPersonaId = NarrasonTerminalContract.defaultSelectedPersonaID
        compressionRatio = NarrasonTerminalContract.defaultSelectedCompression
        speed = NarrasonTerminalContract.defaultSelectedSpeed
        defaults.removeObject(forKey: Keys.selectedPersonaId)
        defaults.removeObject(forKey: Keys.compressionRatio)
        defaults.removeObject(forKey: Keys.speed)
    }

    func resetRequestOverrides(using configuration: TerminalConfiguration) {
        selectedPersonaId = NarrasonTerminalContract.defaultSelectedPersonaID
        compressionRatio = NarrasonTerminalContract.defaultSelectedCompression
        speed = NarrasonTerminalContract.defaultSelectedSpeed
    }

    private enum Keys {
        static let selectedPersonaId = "selectedPersonaId"
        static let compressionRatio = "compressionRatio"
        static let speed = "speed"
    }
}
