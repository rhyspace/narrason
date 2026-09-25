import Combine
import Foundation
import NarrasonTerminalCore
import UIKit

@MainActor
final class NarrationManager: ObservableObject {
    static let shared = NarrationManager()

    @Published private(set) var state: NarrationState = .idle
    @Published private(set) var connectionState: WebSocketConnectionState = .disconnected
    @Published private(set) var configuration: TerminalConfiguration?
    @Published private(set) var progress: TerminalProgress?
    @Published private(set) var subtitleText = "等待快捷指令开始讲述"
    @Published private(set) var lastTextStatistics: TerminalTextStatistics?
    @Published private(set) var pendingInputCharacterCount: Int?
    @Published var connectionTestError: String?
    @Published private(set) var historyEntries = (try? TerminalHistoryStore().entries()) ?? []
    @Published var historyError: String?
    @Published private(set) var playbackTitle = "还没有正在播放的讲述"
    @Published private(set) var selectedHistoryID: UUID?

    func refreshHistory() {
        do {
            historyEntries = try TerminalHistoryStore().entries()
        } catch {
            historyError = error.localizedDescription
        }
    }

    func replayHistory(_ entry: TerminalHistoryEntry) {
        do {
            let data = try TerminalHistoryStore().wavData(for: entry)
            stopPlayback()
            try player.loadHistory(data: data)
            subtitleText = entry.script
            playbackTitle = entry.title
            selectedHistoryID = entry.id
            progress = nil
            lastTextStatistics = entry.statistics
            pendingInputCharacterCount = entry.inputChars
            player.updateNowPlayingMetadata(title: entry.title, artist: Self.nowPlayingArtist(personaName: entry.voice, compression: entry.compression, speed: entry.speed), inputCharacters: entry.inputChars, oralizedCharacters: entry.statistics?.oralizedChars, artwork: UIImage(named: "NarrasonMark"))
            state = .playing
        } catch { historyError = error.localizedDescription }
    }

    func deleteHistory(_ entry: TerminalHistoryEntry) {
        do {
            if selectedHistoryID == entry.id {
                stopPlayback()
                selectedHistoryID = nil
                playbackTitle = "还没有正在播放的讲述"
                subtitleText = "等待快捷指令开始讲述"
                lastTextStatistics = nil
                pendingInputCharacterCount = nil
            }
            try TerminalHistoryStore().delete(entry)
            historyEntries.removeAll { $0.id == entry.id }
        } catch {
            historyError = error.localizedDescription
        }
    }

    let player: AudioPlaybackManager
    let settings: NarrasonSettings

    private var currentRequest: NarrationRequest?
    private var generationTask: Task<Void, Never>?
    private var startupContinuation: CheckedContinuation<Void, Error>?
    private var generationCancellation: TerminalCancellation?
    private var pauseTimeoutTask: Task<Void, Never>?
    private var activeGenerationID: UUID?

    private init(
        settings: NarrasonSettings = .shared,
        player: AudioPlaybackManager = AudioPlaybackManager()
    ) {
        self.settings = settings
        self.player = player
        player.onPlaybackEnded = { [weak self] in
            guard let self else { return }
            state = .finished
        }
        player.onPlaybackPaused = { [weak self] in self?.schedulePauseTimeoutIfStreaming() }
        player.onPlaybackResumed = { [weak self] in self?.pauseTimeoutTask?.cancel(); self?.pauseTimeoutTask = nil }
    }

    var personas: [TerminalPersona] { configuration?.personas ?? [] }

    var characterCountsText: String {
        TerminalInformationFormatter.characterCounts(
            statistics: progress?.textStats ?? lastTextStatistics,
            pendingInputChars: pendingInputCharacterCount
        )
    }

    func start(text rawText: String) async throws {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw NarrasonError.emptyText }
        guard let serviceURL = settings.serverURL else { throw NarrasonError.invalidServerAddress }

        cancelGeneration(reason: .superseded)
        player.stop(notify: false)

        let request = NarrationRequest(text: text)
        currentRequest = request
        activeGenerationID = request.id
        progress = nil
        lastTextStatistics = nil
        pendingInputCharacterCount = text.count
        subtitleText = "正在生成口播稿…"
        playbackTitle = "正在生成新的讲述"
        selectedHistoryID = nil
        state = .connecting
        connectionState = .connecting

        let client = NarrasonTerminalClient(serviceURL: serviceURL)
        do {
            if configuration == nil { try await refreshConfiguration(using: client) }
        } catch {
            if currentRequest?.id == request.id { await failCurrent(error.localizedDescription) }
            throw error
        }
        guard currentRequest?.id == request.id else { throw CancellationError() }
        let personaID = resolvedPersonaID
        let compression = settings.compressionRatio
        let speed = settings.speed
        let personaName = personaID == NarrasonTerminalContract.autoPersonaID
            ? NarrasonTerminalContract.autoPersonaName
            : configuration?.personas.first(where: { $0.id == personaID })?.name ?? personaID
        if let configuration {
            settings.resetRequestOverrides(using: configuration)
        }
        player.updateNowPlayingMetadata(
            title: "正在生成口播稿…",
            artist: Self.nowPlayingArtist(personaName: personaName, compression: compression, speed: speed),
            inputCharacters: text.count,
            artwork: UIImage(named: "NarrasonMark")
        )
        let cancellation = TerminalCancellation()
        generationCancellation = cancellation
        // The intent waits only for the first playable audio, not the complete stream.
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            startupContinuation = continuation
            generationTask = Task { @MainActor in
                do {
                    let completion = try await client.synthesizeStreaming(
                        request: TerminalSpeechRequest(
                            input: text,
                            voice: personaID,
                            oralizationRatio: compression,
                            speed: speed,
                            terminalId: NarrasonTerminalContract.iOSTerminalID
                        ),
                        cancellation: cancellation,
                        onAccepted: { sampleRate in
                            guard self.currentRequest?.id == request.id else { throw CancellationError() }
                            try self.player.beginPCMStream(sampleRate: sampleRate)
                            self.connectionState = .connected
                            self.state = .audioReady
                        },
                        onProgress: { progress in
                            guard self.currentRequest?.id == request.id else { return }
                            self.progress = progress
                            if let stats = progress.textStats {
                                self.player.updateNowPlayingMetadata(
                                    inputCharacters: stats.inputChars,
                                    oralizedCharacters: stats.oralizedChars
                                )
                            }
                            self.state = progress.stage == "synthesizing" || progress.stage == "downloading" ? .generatingAudio : .processing
                        },
                        onScript: { script in
                            guard self.currentRequest?.id == request.id else { return }
                            self.subtitleText = self.subtitleText == "正在生成口播稿…"
                                ? script
                                : self.subtitleText + "  " + script
                        },
                        onAudio: { data in
                            guard self.currentRequest?.id == request.id else { throw CancellationError() }
                            try self.player.appendPCM(data)
                            self.state = .playing
                            if self.player.duration > 0 { self.resolveStartup(.success(())) }
                        },
                        onTitle: { title in
                            guard self.currentRequest?.id == request.id else { return }
                            self.playbackTitle = title
                            self.player.updateNowPlayingMetadata(title: title)
                        }
                    )
                    guard self.currentRequest?.id == request.id else { throw CancellationError() }
                    self.lastTextStatistics = completion.textStats ?? self.progress?.textStats
                    if let title = completion.displayTitle { self.playbackTitle = title }
                    self.player.updateNowPlayingMetadata(
                        title: completion.displayTitle,
                        artist: Self.nowPlayingArtist(
                            personaName: self.configuration?.personas.first(where: { $0.id == completion.personaID })?.name ?? personaName,
                            compression: completion.effectiveCompression ?? compression,
                            speed: completion.effectiveSpeed ?? speed
                        ),
                        inputCharacters: completion.textStats?.inputChars,
                        oralizedCharacters: completion.textStats?.oralizedChars
                    )
                    guard self.player.duration > 0 else {
                        throw NarrasonError.service(code: "AUDIO_FAILED", message: "服务未返回可播放的音频。")
                    }
                    self.player.finishPCMStream()
                    self.historyEntries = (try? TerminalHistoryStore().entries()) ?? self.historyEntries
                    self.historyError = completion.historySaveError
                    self.currentRequest = nil
                    self.connectionState = .disconnected
                    self.resolveStartup(.success(()))
                } catch {
                    // An old request must never resolve or stop its replacement.
                    guard self.activeGenerationID == request.id else { return }
                    self.resolveStartup(.failure(error))
                    if error is CancellationError {
                        self.currentRequest = nil
                    } else {
                        await self.failCurrent(error.localizedDescription)
                    }
                }
                if self.activeGenerationID == request.id {
                    self.generationTask = nil
                    self.generationCancellation = nil
                    self.activeGenerationID = nil
                }
            }
        }
    }

    private func resolveStartup(_ result: Result<Void, Error>) {
        let continuation = startupContinuation
        startupContinuation = nil
        continuation?.resume(with: result)
    }

    private static func nowPlayingArtist(personaName: String, compression: Double?, speed: Double?) -> String {
        "\(personaName) · \(compression.map { formatDecimal($0) + "c" } ?? NarrasonTerminalContract.automaticSettingName) · \(speed.map { formatDecimal($0) + "x" } ?? NarrasonTerminalContract.automaticSettingName)"
    }

    private static func formatDecimal(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    func testConnection() async {
        connectionTestError = nil
        guard let url = settings.serverURL else {
            connectionTestError = NarrasonError.invalidServerAddress.localizedDescription
            return
        }
        connectionState = .connecting
        do {
            let client = NarrasonTerminalClient(serviceURL: url)
            _ = try await client.health()
            try await refreshConfiguration(using: client)
            connectionState = .connected
        } catch {
            connectionState = .disconnected
            connectionTestError = error.localizedDescription
        }
    }

    func stopPlayback() {
        cancelGeneration(reason: .userCancelled)
        currentRequest = nil
        player.stop(notify: false)
        state = .idle
        connectionState = .disconnected
    }

    func togglePlayback() {
        player.togglePlayback()
    }

    private func cancelGeneration(reason: TerminalCancellationReason) {
        resolveStartup(.failure(CancellationError()))
        pauseTimeoutTask?.cancel()
        pauseTimeoutTask = nil
        generationCancellation?.cancel(reason)
        generationTask?.cancel()
        generationTask = nil
        generationCancellation = nil
        activeGenerationID = nil
    }

    private func schedulePauseTimeoutIfStreaming() {
        guard generationTask != nil else { return }
        pauseTimeoutTask?.cancel()
        pauseTimeoutTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(NarrasonTerminalContract.pauseTimeoutMs)) }
            catch { return }
            guard let self, !self.player.isPlaying, self.generationTask != nil else { return }
            self.cancelGeneration(reason: .pauseTimeout)
            self.currentRequest = nil
            self.player.stop(notify: false)
            self.state = .idle
            self.connectionState = .disconnected
        }
    }

    private var resolvedPersonaID: String {
        if settings.selectedPersonaId == NarrasonTerminalContract.autoPersonaID { return NarrasonTerminalContract.autoPersonaID }
        if personas.contains(where: { $0.id == settings.selectedPersonaId }) { return settings.selectedPersonaId }
        return configuration?.defaultPersonaID ?? settings.selectedPersonaId
    }

    private func refreshConfiguration(using client: NarrasonTerminalClient) async throws {
        let snapshot = try await client.configuration()
        configuration = snapshot
        if settings.selectedPersonaId != NarrasonTerminalContract.autoPersonaID && !snapshot.personas.contains(where: { $0.id == settings.selectedPersonaId }) {
            settings.resetRequestOverrides(using: snapshot)
        }
    }

    private func failCurrent(_ message: String) async {
        currentRequest = nil
        connectionState = .disconnected
        player.stop(notify: false)
        state = .failed(message)
    }
}

enum WebSocketConnectionState: Equatable, Sendable {
    case disconnected
    case connecting
    case connected
}
