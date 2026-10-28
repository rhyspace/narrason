import AppIntents
import Combine
import Foundation
import NarrasonTerminalCore
import SwiftUI
import UIKit

@MainActor
final class NarrationManager: ObservableObject {
    static let shared = NarrationManager()

    @Published private(set) var state: NarrationState = .idle
    @Published private(set) var connectionState: WebSocketConnectionState = .disconnected
    @Published private(set) var serviceConfigured = false
    @Published private(set) var configuration: TerminalConfiguration?
    @Published private(set) var progress: TerminalProgress?
    @Published private(set) var playerIdentity = TerminalPlayerIdentity()
    @Published private(set) var lastTextStatistics: TerminalTextStatistics?
    @Published private(set) var pendingInputCharacterCount: Int?
    @Published var connectionTestError: String?
    @Published var clipboardNarrationError: String?
    @Published private(set) var savedForLaterID: UUID?
    private var incomingNarrationID = UUID()
    @Published private(set) var resolvingSharedLinks = 0
    @Published private(set) var isTestingConnection = false
    @Published private(set) var historyEntries: [TerminalHistoryEntry] = TerminalHistoryStore().cachedEntries()
    @Published var historyError: String?
    @Published private(set) var playbackTitle = "还没有正在播放的讲述"
    @Published private(set) var selectedHistoryID: UUID?

    @Published private(set) var pendingFavorite = false
    var playerIsFavorite: Bool {
        if let selectedHistoryID { return historyEntries.first { $0.id == selectedHistoryID }?.isFavorite ?? false }
        return pendingFavorite
    }
    func toggleFavorite(_ entry: TerminalHistoryEntry) {
        do {
            let store = TerminalHistoryStore()
            try store.setFavorite(entry, to: !entry.isFavorite)
            historyEntries = store.cachedEntries()
            refreshHistory()
        } catch { historyError = error.localizedDescription }
    }
    func togglePlayerFavorite() {
        if let entry = historyEntries.first(where: { $0.id == selectedHistoryID }) {
            toggleFavorite(entry)
        } else if currentRequest != nil {
            pendingFavorite.toggle()
        }
    }

    private var historyRefreshTask: Task<Void, Never>?

    func refreshHistory() {
        historyEntries = TerminalHistoryStore().cachedEntries()
        Task { await refreshPersonas() }
        guard historyRefreshTask == nil else { return }
        let protectedIDs = Set((state == .idle ? [] : [selectedHistoryID]).compactMap { $0 })
        historyRefreshTask = Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                Result { () throws -> [TerminalHistoryEntry] in
                    try TerminalHistoryStore.migrateICloudDriveRootSelectionToNarrasonIfNeeded()
                    let store = TerminalHistoryStore()
                    try store.enforceRetention(protecting: protectedIDs)
                    return try store.entries()
                }
            }.value
            guard let self else { return }
            defer { self.historyRefreshTask = nil }
            switch result {
            case .success(let entries): self.historyEntries = entries
            case .failure(let error): self.historyError = error.localizedDescription
            }
        }
    }

    func replayHistory(_ entry: TerminalHistoryEntry) {
        if selectedHistoryID == entry.id, player.isLoaded {
            togglePlayback()
            return
        }
        do {
            let data = try TerminalHistoryStore().wavData(for: entry)
            stopPlayback()
            try player.loadHistory(data: data)
            playerIdentity = entry.playerIdentity
            playbackTitle = entry.readableTitle
            selectedHistoryID = entry.id
            progress = nil
            lastTextStatistics = entry.statistics
            pendingInputCharacterCount = entry.inputChars
            player.updateNowPlayingMetadata(title: entry.readableTitle, artist: playerPersonaLine, inputCharacters: entry.inputChars, oralizedCharacters: entry.statistics?.oralizedChars, artwork: playerAvatarArtwork())
            state = .playing
        } catch { historyError = error.localizedDescription }
    }

    func deleteHistory(_ entry: TerminalHistoryEntry) {
        do {
            if selectedHistoryID == entry.id {
                stopPlayback()
                selectedHistoryID = nil
                playbackTitle = "还没有正在播放的讲述"
                playerIdentity = TerminalPlayerIdentity()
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
        if let url = settings.serverURL {
            configuration = TerminalReaderResourceStore(serviceURL: url).cachedConfiguration()?.terminalConfiguration
        }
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

    var playerPersonaLine: String {
        playerIdentity.displayLine(in: configuration)
    }

    private func setPlayerPersona(id: String?, compression: Double?, speed: Double?) {
        playerIdentity = TerminalPlayerIdentity(personaID: id, compression: compression, speed: speed)
    }

    private func playerAvatarArtwork() -> UIImage? {
        let avatar = playerIdentity.avatar(in: configuration)
        // System media controls apply their own cover shape; preserve the source image.
        if let data = avatar.imageData, let image = UIImage(data: data) {
            return image
        }
        let renderer = ImageRenderer(content: TerminalPlayerArtwork(avatar: avatar))
        renderer.scale = 2
        return renderer.uiImage
    }

    func startClipboardNarration(saveForLater: Bool = false) async throws {
        clipboardNarrationError = nil
        // Opening the app is intentional: background pasteboard access is not
        // a reliable source of the latest copied text. Never monitor or cache it.
        for _ in 0..<30 {
            if UIApplication.shared.applicationState == .active { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard UIApplication.shared.applicationState == .active else {
            clipboardNarrationError = ClipboardNarrationError.requiresApp.localizedDescription
            throw ClipboardNarrationError.requiresApp
        }
        guard let text = UIPasteboard.general.string,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            clipboardNarrationError = ClipboardNarrationError.noText.localizedDescription
            throw ClipboardNarrationError.noText
        }
        do { try await handleIncomingText(text, saveForLater: saveForLater) }
        catch { clipboardNarrationError = error.localizedDescription; throw error }
    }

    /// All explicit system text actions use the same app-owned playback/library.
    func handleIncomingText(_ text: String, saveForLater: Bool) async throws {
        let intakeID = UUID()
        if !saveForLater { incomingNarrationID = intakeID }
        var content = text
        if let url = NarrasonTerminalClient.webURL(in: text) {
            guard let serviceURL = settings.serverURL else { throw NarrasonError.invalidServerAddress }
            if !saveForLater {
                cancelGeneration(reason: .superseded)
                player.stop(notify: false)
                currentRequest = nil
                state = .idle
                connectionState = .disconnected
            }
            resolvingSharedLinks += 1
            defer { resolvingSharedLinks -= 1 }
            let article = try await NarrasonTerminalClient(serviceURL: serviceURL).resolveWebContent(url: url)
            try Task.checkCancellation()
            content = article.text
        }
        if saveForLater {
            savedForLaterID = try TerminalHistoryStore().saveForLater(content).id
        } else {
            guard incomingNarrationID == intakeID else { throw CancellationError() }
            try await start(text: content)
        }
    }

    func handleIncomingFile(_ file: IntentFile, saveForLater: Bool) async throws {
        let client = settings.serverURL.map { NarrasonTerminalClient(serviceURL: $0) }
        let intakeID = UUID()
        if !saveForLater {
            incomingNarrationID = intakeID
            cancelGeneration(reason: .superseded)
            player.stop(notify: false)
            currentRequest = nil
            state = .idle
        }
        resolvingSharedLinks += 1
        defer { resolvingSharedLinks -= 1 }
        let content = try await TerminalDocumentReader().text(data: file.data, filename: file.filename,
                                                            client: client,
                                                            isCurrent: { @MainActor [weak self] in
                                                                saveForLater || self?.incomingNarrationID == intakeID
                                                            })
        try Task.checkCancellation()
        if saveForLater {
            savedForLaterID = try TerminalHistoryStore().saveForLater(content).id
        } else {
            guard incomingNarrationID == intakeID else { throw CancellationError() }
            try await start(text: content)
        }
    }

    func start(text rawText: String) async throws {
        incomingNarrationID = UUID()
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
        playerIdentity = TerminalPlayerIdentity()
        pendingFavorite = false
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
        let personaID = NarrasonTerminalContract.autoPersonaID
        let compression: Double? = nil
        let speed: Double? = nil
        if let configuration {
            settings.resetRequestOverrides(using: configuration)
        }
        player.updateNowPlayingMetadata(
            title: "正在生成口播稿…",
            artist: playerPersonaLine,
            inputCharacters: text.count,
            artwork: playerAvatarArtwork()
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
                            self.serviceConfigured = true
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
                        onScript: { _ in },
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
                        },
                        onIdentity: { identity in
                            guard self.currentRequest?.id == request.id else { return }
                            self.playerIdentity = identity
                            self.player.updateNowPlayingMetadata(artist: self.playerPersonaLine, artwork: self.playerAvatarArtwork())
                        },
                        isFavorite: { self.pendingFavorite }
                    )
                    guard self.currentRequest?.id == request.id else { throw CancellationError() }
                    self.lastTextStatistics = completion.textStats ?? self.progress?.textStats
                    if let title = completion.displayTitle { self.playbackTitle = title }
                    self.setPlayerPersona(id: completion.personaID, compression: completion.effectiveCompression, speed: completion.effectiveSpeed)
                    self.player.updateNowPlayingMetadata(
                        title: completion.displayTitle,
                        artist: self.playerPersonaLine,
                        inputCharacters: completion.textStats?.inputChars,
                        oralizedCharacters: completion.textStats?.oralizedChars,
                        artwork: self.playerAvatarArtwork()
                    )
                    guard self.player.duration > 0 else {
                        throw NarrasonError.service(code: "AUDIO_FAILED", message: "服务未返回可播放的音频。")
                    }
                    self.player.finishPCMStream()
                    self.selectedHistoryID = completion.historySaveError == nil ? completion.historyID : nil
                    self.historyError = completion.historySaveError
                    self.refreshHistory()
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

    func testConnection(showError: Bool = true) async {
        guard !isTestingConnection else { return }
        isTestingConnection = true
        defer { isTestingConnection = false }
        connectionTestError = nil
        guard let url = settings.serverURL else {
            connectionState = .disconnected
            if showError { connectionTestError = NarrasonError.invalidServerAddress.localizedDescription }
            return
        }
        connectionState = .connecting
        do {
            let client = NarrasonTerminalClient(serviceURL: url)
            let health = try await client.health()
            try await refreshConfiguration(using: client)
            serviceConfigured = health.configured
            connectionState = .connected
        } catch {
            connectionState = .disconnected
            if showError { connectionTestError = error.localizedDescription }
        }
    }

    private var configurationURL: URL?
    private var configurationLibraryPath: String?
    func refreshPersonas() async {
        guard let url = settings.serverURL else { configuration = nil; return }
        let libraryPath = TerminalHistoryStore().directory.standardizedFileURL.path
        if configurationURL != url || configurationLibraryPath != libraryPath {
            configurationURL = url
            configurationLibraryPath = libraryPath
            configuration = TerminalReaderResourceStore(serviceURL: url).cachedConfiguration()?.terminalConfiguration
        }
        try? await refreshConfiguration(using: NarrasonTerminalClient(serviceURL: url))
    }

    func stopPlayback() {
        incomingNarrationID = UUID()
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
        let libraryPath = TerminalHistoryStore().directory.standardizedFileURL.path
        let snapshot = try await client.configuration()
        guard client.serviceURL == settings.serverURL,
              libraryPath == TerminalHistoryStore().directory.standardizedFileURL.path else { return }
        configuration = snapshot
        if player.hasActivePlayback {
            player.updateNowPlayingMetadata(artist: playerPersonaLine, artwork: playerAvatarArtwork())
        }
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
