import Foundation

/// Playback identity is independent of history persistence and display names.
public struct TerminalPlayerIdentity: Sendable {
    public let personaID: String?
    public let compression: Double?
    public let speed: Double?

    public init(personaID: String? = nil, compression: Double? = nil, speed: Double? = nil) {
        self.personaID = personaID == NarrasonTerminalContract.autoPersonaID || personaID?.isEmpty == true ? nil : personaID
        self.compression = compression
        self.speed = speed
    }

    public func persona(in configuration: TerminalConfiguration?) -> TerminalPersona? {
        guard let configuration, let id = personaID else { return nil }
        return configuration.personas.first { $0.id == id }
    }

    public func displayLine(in configuration: TerminalConfiguration?) -> String {
        TerminalPlayerInformation.personaLine(
            name: personaID.map { persona(in: configuration)?.name ?? $0 },
            compression: compression, speed: speed
        )
    }

    public func displayName(in configuration: TerminalConfiguration?) -> String {
        TerminalPlayerInformation.personaName(name: personaID.map { persona(in: configuration)?.name ?? $0 })
    }

    public var settingsLine: String {
        TerminalPlayerInformation.requestSettings(compression: compression, speed: speed)
    }

    public func avatar(in configuration: TerminalConfiguration?, isNarrating: Bool = true) -> TerminalAvatar {
        guard isNarrating, let personaID else { return .appIcon }
        return TerminalAvatar(persona: persona(in: configuration), fallbackName: personaID)
    }
}

/// One avatar value feeds the in-app player and system Now Playing artwork.
public struct TerminalAvatar: Equatable, Sendable {
    public let name: String
    public let imageData: Data?
    public let usesAppIcon: Bool

    public static let appIcon = TerminalAvatar(persona: nil, fallbackName: "Narrason", usesAppIcon: true)

    public init(persona: TerminalPersona?, fallbackName: String, usesAppIcon: Bool = false) {
        self.usesAppIcon = usesAppIcon
        name = persona?.name ?? fallbackName
        if let value = persona?.avatar, value.count <= NarrasonTerminalContract.avatarMaxCharacters,
           value.hasPrefix("data:image/"), let comma = value.firstIndex(of: ",") {
            imageData = Data(base64Encoded: String(value[value.index(after: comma)...]))
        } else {
            imageData = nil
        }
    }
}

public enum TerminalPlayerInformation {
    public static func personaLine(name: String?, compression: Double?, speed: Double?) -> String {
        "\(personaName(name: name)) · \(requestSettings(compression: compression, speed: speed))"
    }

    public static func personaName(name: String?) -> String {
        let person = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        return person.flatMap { $0.isEmpty ? nil : $0 } ?? "正在选择讲述人"
    }

    public static func requestSettings(compression: Double?, speed: Double?) -> String {
        let ratio = compression.map { decimal($0) + "c" } ?? "—"
        let pace = speed.map { decimal($0) + "x" } ?? "—"
        return "\(ratio) · \(pace)"
    }

    public static func time(_ value: TimeInterval) -> String {
        guard value.isFinite, value >= 0 else { return "0:00" }
        let seconds = Int(value.rounded(.down))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    public static func timeline(current: TimeInterval, duration: TimeInterval) -> String {
        "\(time(current)) / \(time(duration))"
    }

    private static func decimal(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}
