import Combine
import Foundation
import NarrasonTerminalCore

@MainActor
final class NarrasonSettings: ObservableObject {
    static let shared = NarrasonSettings()

    @Published var serverAddress: String {
        didSet { defaults.set(serverAddress, forKey: Keys.serverAddress) }
    }
    @Published var selectedPersonaId: String
    @Published var compressionRatio: Double?
    @Published var speed: Double?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        serverAddress = defaults.string(forKey: Keys.serverAddress) ?? "https://rhimac.tail073650.ts.net:17831"
        selectedPersonaId = NarrasonTerminalContract.defaultSelectedPersonaID
        compressionRatio = NarrasonTerminalContract.defaultSelectedCompression
        speed = NarrasonTerminalContract.defaultSelectedSpeed
        defaults.removeObject(forKey: Keys.selectedPersonaId)
        defaults.removeObject(forKey: Keys.compressionRatio)
        defaults.removeObject(forKey: Keys.speed)
    }

    var serverURL: URL? {
        let value = serverAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: value), ["http", "https", "ws", "wss"].contains(url.scheme), url.host != nil else { return nil }
        return NarrasonTerminalClient.normalizedServiceURL(url)
    }

    func resetRequestOverrides(using configuration: TerminalConfiguration) {
        selectedPersonaId = NarrasonTerminalContract.defaultSelectedPersonaID
        compressionRatio = NarrasonTerminalContract.defaultSelectedCompression
        speed = NarrasonTerminalContract.defaultSelectedSpeed
    }

    private enum Keys {
        static let serverAddress = "serverAddress"
        static let selectedPersonaId = "selectedPersonaId"
        static let compressionRatio = "compressionRatio"
        static let speed = "speed"
    }
}
