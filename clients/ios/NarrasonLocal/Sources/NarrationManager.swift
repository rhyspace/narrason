import AppIntents
import Combine
import Foundation
import NarrasonLibraryCore
import NarrasonTerminalCore
import NarrasonLocalSettings
import NarrasonEngineCore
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
    @Published var sharedDocumentError: String?
    @Published private(set) var sharedDocumentStatus: String?
    private var sharedDocumentTasks: [UUID: Task<Void, Never>] = [:]
    private var sharedDocumentOrder = 0
    private var latestSharedNarrationOrder = 0
    @Published private(set) var savedForLaterID: UUID?
    private var incomingNarrationID = UUID()
    @Published private(set) var resolvingSharedLinks = 0
    @Published private(set) var isTestingConnection = false
    @Published private(set) var historyEntries: [TerminalHistoryEntry] = TerminalHistoryStore().cachedEntries()
    @Published var historyError: String?
    @Published private(set) var playbackTitle = "还没有正在播放的讲述"
    @Published private(set) var selectedHistoryID: UUID?
    private var playbackStore: TerminalHistoryStore?
    @Published private(set) var playbackConfiguration: TerminalConfiguration?

    @Published private(set) var pendingFavorite = false
    var playerIsFavorite: Bool {
        if let selectedHistoryID, playbackStore?.context?.id == LibrarySelection.selectedID { return historyEntries.first { $0.id == selectedHistoryID }?.isFavorite ?? pendingFavorite }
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
        guard let store = playbackStore else { return }
        if let id = selectedHistoryID {
            do {
                guard let entry = try store.entries().first(where: { $0.id == id }) else { return }
                try store.setFavorite(entry, to: !entry.isFavorite)
                pendingFavorite = !entry.isFavorite
                refreshHistory()
            } catch { historyError = error.localizedDescription }
        } else if currentRequest != nil { pendingFavorite.toggle() }
    }

    private var historyRefreshTask: Task<Void, Never>?

    func refreshHistory() {
        historyEntries = TerminalHistoryStore().cachedEntries()
        Task { await refreshPersonas() }
        guard historyRefreshTask == nil else { return }
        let store = TerminalHistoryStore()
        let libraryID = LibrarySelection.selectedID
        let protectedIDs = Set((state == .idle ? [] : [selectedHistoryID]).compactMap { $0 })
        historyRefreshTask = Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                Result { () throws -> [TerminalHistoryEntry] in
                    try store.retryPendingRecordings()
                    try store.enforceRetention(protecting: protectedIDs)
                    return try store.entries()
                }
            }.value
            guard let self else { return }
            defer { self.historyRefreshTask = nil; if libraryID != LibrarySelection.selectedID { self.refreshHistory() } }
            guard libraryID == LibrarySelection.selectedID else { return }
            switch result {
            case .success(let entries): self.historyEntries = entries
            case .failure(let error): self.historyError = error.localizedDescription
            }
        }
    }

    func replayHistory(_ entry: TerminalHistoryEntry) {
        if playbackStore?.context?.id == LibrarySelection.selectedID, selectedHistoryID == entry.id, player.isLoaded {
            togglePlayback()
            return
        }
        do {
            let store = TerminalHistoryStore()
            let data = try store.wavData(for: entry)
            stopPlayback()
            try player.loadHistory(data: data)
            playbackStore = store; playbackConfiguration = configuration; pendingFavorite = entry.isFavorite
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
            if playbackStore?.context?.id == LibrarySelection.selectedID, selectedHistoryID == entry.id {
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
        configuration = LocalIOSConfiguration.shared.snapshot?.terminalConfiguration
        player.onStopRequested = { [weak self] in self?.stopPlayback() }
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
        playerIdentity.displayLine(in: playbackConfiguration)
    }

    private func setPlayerPersona(id: String?, compression: Double?, speed: Double?) {
        playerIdentity = TerminalPlayerIdentity(personaID: id, compression: compression, speed: speed)
    }

    private func playerAvatarArtwork() -> UIImage? {
        let avatar = playerIdentity.avatar(in: playbackConfiguration)
        // System media controls apply their own cover shape; preserve the source image.
        if let data = avatar.imageData, let image = UIImage(data: data) {
            return image
        }
        let renderer = ImageRenderer(content: TerminalPlayerArtwork(avatar: avatar))
        renderer.scale = 2
        return renderer.uiImage
    }

    /// Read only during an explicit action. Control Center can still be closing
    /// when the app receives its intent; capture before presenting an activity.
    func clipboardTextForSaving() async throws -> String {
        let board = UIPasteboard.general
        for attempt in 0..<12 {
            let candidates = [board.string, board.url?.absoluteString,
                board.data(forPasteboardType: "public.utf8-plain-text").flatMap { String(data: $0, encoding: .utf8) }]
            if let text = candidates.compactMap({ $0 }).first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                return text
            }
            if attempt < 11 { try await Task.sleep(for: .milliseconds(100)) }
        }
        // An inaccessible background pasteboard can hide even its type flags.
        // Do not tell the user that their clipboard is empty based on those flags.
        throw ClipboardNarrationError.pasteUnavailable
    }

    func startClipboardNarration(saveForLater: Bool = false) async throws {
        clipboardNarrationError = nil
        // Preserve the existing immediate-playback path. Save-for-later is a
        // user-invoked background action; read once without activating the app.
        if !saveForLater {
            for _ in 0..<30 {
                if UIApplication.shared.applicationState == .active { break }
                try await Task.sleep(for: .milliseconds(100))
            }
            guard UIApplication.shared.applicationState == .active else {
                clipboardNarrationError = ClipboardNarrationError.requiresApp.localizedDescription
                throw ClipboardNarrationError.requiresApp
            }
        }
        guard let text = UIPasteboard.general.string,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            let error: ClipboardNarrationError = UIPasteboard.general.hasStrings ? .pasteUnavailable : .noText
            clipboardNarrationError = error.localizedDescription
            throw error
        }
        do { try await handleIncomingText(text, saveForLater: saveForLater) }
        catch { clipboardNarrationError = error.localizedDescription; throw error }
    }

    /// All explicit system text actions use the same app-owned playback/library.
    func handleIncomingText(_ text: String, saveForLater: Bool) async throws {
        let context = try LibrarySelection.current()
        let store = TerminalHistoryStore(context: context)
        let intakeID = UUID()
        if !saveForLater { incomingNarrationID = intakeID }
        var content = text
        if let url = NarrasonTerminalClient.webURL(in: text) {
            if !saveForLater {
                cancelGeneration(reason: .superseded)
                player.stop(notify: false)
                currentRequest = nil
                state = .idle
                connectionState = .disconnected
            }
            resolvingSharedLinks += 1
            defer { resolvingSharedLinks -= 1 }
            content = try await LocalIOSConfiguration.shared.resolveWeb(url)
            try Task.checkCancellation()
        }
        if saveForLater {
            savedForLaterID = try store.saveForLater(content).id
        } else {
            guard incomingNarrationID == intakeID else { throw CancellationError() }
            guard context.id == LibrarySelection.selectedID else { throw TerminalReaderError("资料库已切换，请重新提交内容。") }
            try await start(text: content)
        }
    }

    /// Open In launches the app with a security-scoped document, including cold launch.
    /// The extension never owns synthesis, playback, credentials or library access.
    func receiveSharedDocument(_ url: URL) {
        guard url.isFileURL else { return }
        let id = UUID()
        sharedDocumentOrder += 1
        let order = sharedDocumentOrder
        let libraryID = LibrarySelection.selectedID
        sharedDocumentError = nil
        sharedDocumentStatus = "正在接收分享内容…"
        let background = UIApplication.shared.beginBackgroundTask(withName: "Narrason shared document") { [weak self] in
            self?.sharedDocumentError = "iOS 已暂停文件准备，请保持 Narrason 在前台直到开始播放后再切换 App。"
            self?.sharedDocumentTasks[id]?.cancel()
        }
        sharedDocumentTasks[id] = Task { [weak self] in
            guard let self else { return }
            defer {
                self.sharedDocumentTasks[id] = nil
                if self.sharedDocumentTasks.isEmpty { self.sharedDocumentStatus = nil }
                if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
            }
            do {
                let document = try await Task.detached(priority: .userInitiated) {
                    try SharedNarrationDocument.read(at: url, allowSourceFile: true)
                }.value
                // Delete only the system-delivered Inbox copy; never remove the
                // provider's source file or an arbitrary security-scoped URL.
                if let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                    let inbox = documents.appendingPathComponent("Inbox").standardizedFileURL.resolvingSymlinksInPath()
                    if url.standardizedFileURL.resolvingSymlinksInPath().deletingLastPathComponent() == inbox {
                        try? FileManager.default.removeItem(at: url)
                    }
                }
                try Task.checkCancellation()
                guard LibrarySelection.selectedID == libraryID else {
                    throw TerminalReaderError("资料库已切换，请重新分享文件。")
                }
                let saveForLater = document.action == .listenLater
                if !saveForLater {
                    guard order > self.latestSharedNarrationOrder else { return }
                    self.latestSharedNarrationOrder = order
                }
                self.sharedDocumentStatus = "正在提取正文…"
                switch document.content {
                case .text(let text):
                    try await self.handleIncomingText(text, saveForLater: saveForLater)
                case .file(let data, let filename):
                    try await self.handleIncomingFile(IntentFile(data: data, filename: filename), saveForLater: saveForLater)
                }
            } catch is CancellationError {
                // A newer narration supersedes the old one without a stale error alert.
            } catch {
                self.sharedDocumentError = error.localizedDescription
            }
        }
    }

    func handleIncomingFile(_ file: IntentFile, saveForLater: Bool) async throws {
        let context = try LibrarySelection.current()
        let store = TerminalHistoryStore(context: context)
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
        let content = try await LocalDocumentReader().text(data: file.data, filename: file.filename,
                                                            isCurrent: { @MainActor [weak self] in
                                                                saveForLater || self?.incomingNarrationID == intakeID
                                                            })
        try Task.checkCancellation()
        if saveForLater {
            savedForLaterID = try store.saveForLater(content).id
        } else {
            guard incomingNarrationID == intakeID else { throw CancellationError() }
            guard context.id == LibrarySelection.selectedID else { throw TerminalReaderError("资料库已切换，请重新提交内容。") }
            try await start(text: content)
        }
    }

    func start(text rawText: String) async throws {
        incomingNarrationID = UUID()
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw NarrasonError.emptyText }
        cancelGeneration(reason: .superseded)
        player.stop(notify: false)
        currentRequest = nil
        state = .processing
        let intakeID = incomingNarrationID
        let libraryID = LibrarySelection.selectedID
        await refreshPersonas()
        guard libraryID == LibrarySelection.selectedID else { state = .failed("资料库已变化"); throw TerminalReaderError("资料库已变化，请重试讲述。") }
        guard incomingNarrationID == intakeID else { throw CancellationError() }
        guard let snapshot = LocalIOSConfiguration.shared.snapshot else {
            state = .failed("尚未取得 Mac 配置")
            throw TerminalReaderError("请先在设置中选择 Mac 发布配置的 iCloud 文件夹。")
        }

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

        guard let context = LocalIOSConfiguration.shared.context, snapshot.libraryID == context.id,
              context.id == LibrarySelection.selectedID else { throw TerminalReaderError("资料库已变化，请重试讲述。") }
        playbackStore = TerminalHistoryStore(context: context)
        playbackConfiguration = snapshot.terminalConfiguration
        let client = NativeLocalClient(snapshot: snapshot, context: context)
        guard currentRequest?.id == request.id else { throw CancellationError() }
        let personaID = resolvedPersonaID
        let compression = settings.compressionRatio
        let speed = settings.speed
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
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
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
                                if !self.player.isPlaying { self.state = progress.stage == "synthesizing" || progress.stage == "downloading" ? .generatingAudio : .processing }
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
                            throw NarrasonError.service(code: "AUDIO_FAILED", message: "本次讲述未收到可播放音频。")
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
        } onCancel: { [weak self] in
            Task { @MainActor in
                guard let self, self.currentRequest?.id == request.id else { return }
                self.stopPlayback()
            }
        }
    }

    private func resolveStartup(_ result: Result<Void, Error>) {
        let continuation = startupContinuation
        startupContinuation = nil
        continuation?.resume(with: result)
    }

    func testConnection(showError: Bool = true) async {
        await refreshPersonas()
    }

    func refreshPersonas() async {
        await LocalIOSConfiguration.shared.refresh()
        configuration = LocalIOSConfiguration.shared.snapshot?.terminalConfiguration
        serviceConfigured = configuration != nil
        if currentRequest == nil { connectionState = serviceConfigured ? .connected : .disconnected }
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
            // Release the idle synthesis task, but retain received audio for resume.
            self.player.finishPCMStream()
            self.connectionState = .disconnected
        }
    }

    private var resolvedPersonaID: String {
        if settings.selectedPersonaId == NarrasonTerminalContract.autoPersonaID { return NarrasonTerminalContract.autoPersonaID }
        if personas.contains(where: { $0.id == settings.selectedPersonaId }) { return settings.selectedPersonaId }
        return configuration?.defaultPersonaID ?? settings.selectedPersonaId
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
