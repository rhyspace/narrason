import Foundation

/// P1 prototype contract, not the persisted Config/v2 schema.
/// All values are frozen at request creation; credentials are references only.
public struct NarrationRequestSnapshot: Codable, Equatable, Sendable {
    public static let currentSemanticsVersion = 1

    public let requestID: UUID
    public let libraryID: UUID
    public let semanticsVersion: Int
    public let configuration: ExecutionConfigurationSnapshot
    public let input: String
    public let overrides: NarrationOverrides

    public init(
        requestID: UUID = UUID(), libraryID: UUID,
        semanticsVersion: Int = Self.currentSemanticsVersion,
        configuration: ExecutionConfigurationSnapshot, input: String,
        overrides: NarrationOverrides = .init()
    ) {
        self.requestID = requestID
        self.libraryID = libraryID
        self.semanticsVersion = semanticsVersion
        self.configuration = configuration
        self.input = input
        self.overrides = overrides
    }
}

public struct CredentialReference: Codable, Equatable, Sendable {
    public let profileID: UUID
    public let version: Int

    public init(profileID: UUID, version: Int) {
        self.profileID = profileID
        self.version = version
    }
}

/// A minimal execution snapshot. Full prompts/voice generations and Config/v2
/// validation belong to the next phase; this cannot execute a production request.
public struct ExecutionConfigurationSnapshot: Codable, Equatable, Sendable {
    public let revision: String
    public let defaultPersonaID: String
    public let personaCandidates: [PersonaSnapshot]
    public let textModelID: String
    public let speechModelID: String
    public let routing: RoutingPolicy
    public let credentials: [CredentialReference]

    public enum RoutingPolicy: String, Codable, Sendable {
        case payAsYouGo, tokenPlan, tokenPlanWithExplicitQuotaFallback
    }

    public init(
        revision: String, defaultPersonaID: String, personaCandidates: [PersonaSnapshot],
        textModelID: String, speechModelID: String, routing: RoutingPolicy,
        credentials: [CredentialReference]
    ) {
        self.revision = revision
        self.defaultPersonaID = defaultPersonaID
        self.personaCandidates = personaCandidates
        self.textModelID = textModelID
        self.speechModelID = speechModelID
        self.routing = routing
        self.credentials = credentials
    }
}

public struct PersonaSnapshot: Codable, Equatable, Sendable {
    public let personaUUID: UUID
    public let voice: String
    public let tags: [String]
    public let compression: Double
    public let speed: Double

    public init(personaUUID: UUID, voice: String, tags: [String], compression: Double, speed: Double) {
        self.personaUUID = personaUUID
        self.voice = voice
        self.tags = tags
        self.compression = compression
        self.speed = speed
    }
}

/// nil means automatic/persona default; overrides never mutate saved settings.
public struct NarrationOverrides: Codable, Equatable, Sendable {
    public let voice: String?
    public let compression: Double?
    public let speed: Double?

    public init(voice: String? = nil, compression: Double? = nil, speed: Double? = nil) {
        self.voice = voice
        self.compression = compression
        self.speed = speed
    }
}

public enum NarrationBackendKind: String, Sendable { case local, legacyRemote }

/// In-memory events; every event is scoped to one request. Progress is text-free.
/// completed means generation ended, not that the playback queue has drained.
public struct NarrationEvent: Equatable, Sendable {
    public let requestID: UUID
    public let payload: Payload

    public enum Payload: Equatable, Sendable {
        case accepted(backend: NarrationBackendKind)
        case progress(stage: Stage, semanticChunkIndex: Int?)
        case script(delta: String)
        case metadata(ResolvedNarrationMetadata)
        case audio(PCMChunk)
        case completed
        case error(NarrationFailure)
    }

    public enum Stage: String, Sendable { case preparing, routing, oralizing, synthesizing }

    public init(requestID: UUID, payload: Payload) {
        self.requestID = requestID
        self.payload = payload
    }
}

public struct ResolvedNarrationMetadata: Equatable, Sendable {
    public let voice: String
    public let compression: Double
    public let speed: Double

    public init(voice: String, compression: Double, speed: Double) {
        self.voice = voice
        self.compression = compression
        self.speed = speed
    }
}

/// Provider-native mono PCM Int16 little-endian; chunks may split a sample.
/// The player adapter must retain odd trailing bytes between incoming chunks.
public struct PCMChunk: Equatable, Sendable {
    public let data: Data
    public let sampleRate: Int

    public init(data: Data, sampleRate: Int) {
        self.data = data
        self.sampleRate = sampleRate
    }
}

public struct NarrationFailure: Error, Equatable, Sendable {
    public enum Code: String, Sendable {
        case invalidRequest, unsupportedSemantics, duplicateRequest, cancelled
        case localEngineNotImplemented, legacyRemoteNotImplemented
    }

    public let code: Code
    public let message: String

    public init(code: Code, message: String) {
        self.code = code
        self.message = message
    }
}
