import Foundation

public struct TerminalHealth: Decodable, Sendable {
    public let status: String
    public let configured: Bool
    public let ffmpeg: Bool
    public let queue: TerminalQueue
    public let pipeline: TerminalPipelineObservation?
    public let models: [String]
}

public struct TerminalQueue: Decodable, Sendable {
    public let active: Int
    public let queued: Int
}

public struct TerminalPipelineObservation: Decodable, Sendable {
    public let active: TerminalProgress?
    public let lastRun: TerminalPipelineRun?
}

public struct TerminalProgress: Decodable, Sendable {
    public let stage: String
    public let current: Int
    public let total: Int
    public let elapsedMs: Int
    public let textStats: TerminalTextStatistics?

    public init(stage: String, current: Int, total: Int, elapsedMs: Int, textStats: TerminalTextStatistics?) {
        self.stage = stage
        self.current = current
        self.total = total
        self.elapsedMs = elapsedMs
        self.textStats = textStats
    }
}

public struct TerminalPipelineRun: Decodable, Sendable {
    public let success: Bool
    public let timings: TerminalTimings?
    public let totalMs: Int?
    public let error: String?
    public let textStats: TerminalTextStatistics?
    public let fallbackReason: String?
}

public struct TerminalTextStatistics: Codable, Sendable {
    public let inputChars: Int
    public let oralizedChars: Int
    public let targetRatio: Double
    public init(inputChars: Int, oralizedChars: Int, targetRatio: Double) {
        self.inputChars = inputChars; self.oralizedChars = oralizedChars; self.targetRatio = targetRatio
    }
}

public struct TerminalTimings: Codable, Sendable {
    public let queueWaitMs: Int
    public let prepareMs: Int
    public let oralizeMs: Int
    public let ttsMs: Int
    public let downloadMs: Int
    public let mergeMs: Int
    public let totalMs: Int
    public let segments: Int
}

public struct TerminalConfiguration: Decodable, Sendable {
    public let activePersonaId: String
    public let personas: [TerminalPersona]

    public var activePersonaName: String {
        personas.first(where: { $0.id == activePersonaId })?.name ?? activePersonaId
    }

    public var defaultPersonaID: String {
        if let preferred = personas.first(where: {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines) == NarrasonTerminalContract.defaultPersonaName
        }) {
            return preferred.id
        }
        if personas.contains(where: { $0.id == activePersonaId }) {
            return activePersonaId
        }
        return personas.first?.id ?? ""
    }
}

public struct TerminalPersonaLanguage: Decodable, Sendable {
    public let targetRatio: Double
}

public struct TerminalPersonaVoice: Decodable, Sendable {
    public let speed: Double?
    public let activeIdentityId: String?
    public let identities: [TerminalVoiceIdentity]?
}

public struct TerminalVoiceIdentity: Decodable, Sendable, Identifiable {
    public let id: String
    public let name: String
}

public struct TerminalPersona: Decodable, Sendable, Identifiable {
    public let avatar: String?
    public let id: String
    public let name: String
    public let tags: [String]?
    public let language: TerminalPersonaLanguage
    public let voice: TerminalPersonaVoice?

    public var summary: TerminalPersonaSummary {
        TerminalPersonaSummary(
            avatar: avatar, id: id, name: name, tags: tags ?? [],
            compression: language.targetRatio, speed: voice?.speed,
            voiceName: voice?.identities?.first(where: { $0.id == voice?.activeIdentityId })?.name
        )
    }
}

public struct TerminalPersonaSummary: Sendable, Identifiable {
    public let avatar: String?
    public let id: String
    public let name: String
    public let tags: [String]
    public let compression: Double
    public let speed: Double?
    public let voiceName: String?
}

public struct TerminalSpeechRequest: Encodable, Sendable {
    public let model: String
    public let input: String
    public let voice: String
    public let oralizationRatio: Double?
    public let speed: Double?
    public let responseFormat: String
    public let terminalId: String

    public init(input: String, voice: String, oralizationRatio: Double?, speed: Double?, terminalId: String) {
        model = NarrasonTerminalContract.model
        self.input = TerminalInputText.recoverClipboardText(input)
        self.voice = voice
        self.oralizationRatio = oralizationRatio
        self.speed = speed
        responseFormat = NarrasonTerminalContract.audioFormat
        self.terminalId = terminalId
    }

    enum CodingKeys: String, CodingKey {
        case model, input, voice, speed
        case oralizationRatio = "oralization_ratio"
        case responseFormat = "response_format"
        case terminalId = "terminal_id"
    }
}

public struct TerminalStreamingCompletion: Sendable {
    public var historySaveError: String? = nil
    public let historyID: UUID
    public let iconName: String?
    public let timings: TerminalTimings?
    public let textStats: TerminalTextStatistics?
    public let displayTitle: String?
    public let personaID: String?
    public let effectiveSpeed: Double?
    public let effectiveCompression: Double?
}

struct TerminalConfigurationEnvelope: Decodable {
    let config: TerminalConfiguration?
    let activePersonaId: String?
    let personas: [TerminalPersona]?

    var snapshot: TerminalConfiguration? {
        if let config { return config }
        guard let activePersonaId, let personas else { return nil }
        return TerminalConfiguration(activePersonaId: activePersonaId, personas: personas)
    }
}

struct TerminalStreamEnvelope: Decodable {
    struct StreamError: Decodable { let message: String }

    let type: String
    let effectiveSpeed: Double?
    let effectiveCompression: Double?
    let format: String?
    let sampleRate: Int?
    let timings: TerminalTimings?
    let textStats: TerminalTextStatistics?
    let progressTextStats: TerminalTextStatistics?
    let displayTitle: String?
    let iconName: String?
    let persona: String?
    let text: String?
    let error: StreamError?
    let stage: String?
    let current: Int?
    let total: Int?
    let elapsedMs: Int?

    var playerIdentity: TerminalPlayerIdentity? {
        guard let persona, !persona.isEmpty, persona != NarrasonTerminalContract.autoPersonaID else { return nil }
        return TerminalPlayerIdentity(personaID: persona, compression: effectiveCompression, speed: effectiveSpeed)
    }

    enum CodingKeys: String, CodingKey {
        case type, format, timings, text, error, stage, current, total, elapsedMs, persona
        case sampleRate = "sample_rate"
        case textStats = "text_stats"
        case progressTextStats = "textStats"
        case displayTitle = "display_title"
        case iconName = "icon_name"
        case effectiveSpeed = "effective_speed"
        case effectiveCompression = "effective_compression"
    }
}
