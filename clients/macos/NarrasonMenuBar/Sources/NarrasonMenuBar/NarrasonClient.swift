import Foundation
import NarrasonTerminalCore

typealias HealthSnapshot = TerminalHealth
typealias QueueSnapshot = TerminalQueue
typealias PipelineObservationSnapshot = TerminalPipelineObservation
typealias PipelineProgressSnapshot = TerminalProgress
typealias PipelineRunSnapshot = TerminalPipelineRun
typealias TextStatisticsSnapshot = TerminalTextStatistics
typealias PipelineTimingsSnapshot = TerminalTimings
typealias ConfigurationSnapshot = TerminalConfiguration
typealias PersonaSnapshot = TerminalPersona
typealias StreamingCompletion = TerminalStreamingCompletion

struct NarrasonClient: Sendable {
    private let core: NarrasonTerminalClient

    init(baseURL: URL = URL(string: "http://127.0.0.1:17831")!) {
        core = NarrasonTerminalClient(serviceURL: baseURL)
    }

    func health() async throws -> HealthSnapshot {
        try await core.health()
    }

    func configuration() async throws -> ConfigurationSnapshot {
        try await core.configuration()
    }

    @MainActor
    func synthesizeStreaming(
        text: String,
        voice: String,
        oralizationRatio: Double?,
        speed: Double?,
        cancellation: TerminalCancellation,
        onAccepted: (Int) throws -> Void,
        onProgress: (PipelineProgressSnapshot) -> Void,
        onScript: (String) -> Void,
        onAudio: (Data) throws -> Void,
        onIdentity: (TerminalPlayerIdentity) -> Void,
        isFavorite: () -> Bool = { false }
    ) async throws -> StreamingCompletion {
        try await core.synthesizeStreaming(
            request: TerminalSpeechRequest(
                input: text,
                voice: voice,
                oralizationRatio: oralizationRatio,
                speed: speed,
                terminalId: NarrasonTerminalContract.macOSTerminalID
            ),
            cancellation: cancellation,
            onAccepted: onAccepted,
            onProgress: onProgress,
            onScript: onScript,
            onAudio: onAudio,
            onIdentity: onIdentity,
            isFavorite: isFavorite
        )
    }
}
