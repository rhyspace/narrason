// Generated from clients/terminal-core/terminal-contract.json. Do not edit.
import Foundation

public struct TerminalChoice: Hashable, Sendable {
    public let value: Double
    public let label: String

    public init(value: Double, label: String) {
        self.value = value
        self.label = label
    }
}

public enum NarrasonTerminalContract {
    public static let protocolVersion = "terminal-v1"
    public static let model = "narrason-auto"
    public static let streamPath = "/v1/audio/speech/ws"
    public static let configurationPath = "/api/config"
    public static let healthPath = "/health"
    public static let pauseTimeoutMs = 300000
    public static let historySchemaVersion = 1
    public static let historyTimeZone = "Asia/Shanghai"
    public static let historyDateFormat = "yyyy-MM-dd_HH-mm-ss"
    public static let avatarMaxCharacters = 2000000
    public static let avatarMaxDimension = 1024
    public static let avatarJPEGQuality = 0.95
    public static let audioFormat = "pcm"
    public static let pcmChannels = 1
    public static let pcmBytesPerSample = 2
    public static let defaultPersonaName = "李易"
    public static let autoPersonaID = "auto"
    public static let autoPersonaName = "自动"
    public static let defaultSelectedPersonaID = "auto"
    public static let defaultSelectedCompression: Double? = nil
    public static let defaultSelectedSpeed: Double? = nil
    public static let automaticSettingName = "自动"
    public static let defaultCompression = 0.6
    public static let defaultSpeed = 1.1
    public static let compressionOptions = [TerminalChoice(value: 0.2, label: "0.2"), TerminalChoice(value: 0.4, label: "0.4"), TerminalChoice(value: 0.6, label: "0.6"), TerminalChoice(value: 0.8, label: "0.8"), TerminalChoice(value: 1.0, label: "1.0"), TerminalChoice(value: 1.2, label: "1.2")]
    public static let speedOptions = [TerminalChoice(value: 0.8, label: "0.8"), TerminalChoice(value: 1.0, label: "1"), TerminalChoice(value: 1.1, label: "1.1"), TerminalChoice(value: 1.2, label: "1.2"), TerminalChoice(value: 1.3, label: "1.3"), TerminalChoice(value: 1.5, label: "1.5"), TerminalChoice(value: 2.0, label: "2.0")]
    public static let macOSTerminalID = "macos-menubar"
    public static let iOSTerminalID = "ios-app"

    public static func nearestCompression(to value: Double) -> Double {
        nearest(to: value, in: compressionOptions, fallback: defaultCompression)
    }

    public static func nearestSpeed(to value: Double) -> Double {
        nearest(to: value, in: speedOptions, fallback: defaultSpeed)
    }

    public static func compressionLabel(_ value: Double) -> String {
        optionLabel(value, in: compressionOptions) ?? String(format: "%.1f", value)
    }

    public static func speedLabel(_ value: Double) -> String {
        optionLabel(value, in: speedOptions) ?? String(format: "%.1f", value)
    }

    private static func nearest(to value: Double, in options: [TerminalChoice], fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return options.min(by: { abs($0.value - value) < abs($1.value - value) })?.value ?? fallback
    }

    private static func optionLabel(_ value: Double, in options: [TerminalChoice]) -> String? {
        options.first(where: { abs($0.value - value) < 0.000_1 })?.label
    }
}
