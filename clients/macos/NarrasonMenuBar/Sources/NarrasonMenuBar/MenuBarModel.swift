import AppKit
import Foundation
import NarrasonTerminalCore

enum ServiceState: Equatable {
    case checking
    case restarting
    case online(configured: Bool)
    case offline
    case restartFailed

    var menuBarOpacity: Double {
        switch self {
        case .checking: 0.55
        case .restarting: 0.72
        case .online(true): 1
        case .online(false): 0.82
        case .offline: 0.55
        case .restartFailed: 0.55
        }
    }
}

struct ClipboardEntry: Identifiable, Equatable {
    let id: UUID
    let text: String
    let capturedAt: Date
}

struct ClipboardHistory {
    let maximumEntries: Int
    private(set) var entries: [ClipboardEntry] = []
    private(set) var selectedEntryId: ClipboardEntry.ID?

    var selectedEntry: ClipboardEntry? {
        guard let selectedEntryId else { return entries.first }
        return entries.first(where: { $0.id == selectedEntryId }) ?? entries.first
    }

    mutating func record(_ text: String, capturedAt: Date = Date()) {
        let existing = entries.first(where: { $0.text == text })
        entries.removeAll(where: { $0.text == text })
        let entry = ClipboardEntry(id: existing?.id ?? UUID(), text: text, capturedAt: capturedAt)
        entries.insert(entry, at: 0)
        if entries.count > maximumEntries {
            entries.removeLast(entries.count - maximumEntries)
        }
        selectedEntryId = entry.id
    }

    mutating func select(_ entry: ClipboardEntry) {
        guard entries.contains(where: { $0.id == entry.id }) else { return }
        selectedEntryId = entry.id
    }
}

@MainActor
final class MenuBarModel: ObservableObject {
    @Published var savedForLaterID: UUID?
    @Published private(set) var serviceState: ServiceState = .checking
    @Published private(set) var health: HealthSnapshot?
    @Published private(set) var configuration: ConfigurationSnapshot?
    @Published private(set) var isGenerating = false
    @Published var selectedPersonaId = NarrasonTerminalContract.defaultSelectedPersonaID
    @Published var selectedCompressionRatio: Double? = NarrasonTerminalContract.defaultSelectedCompression
    @Published var selectedSpeed: Double? = NarrasonTerminalContract.defaultSelectedSpeed
    @Published private(set) var startNarrationShortcut = NarrasonShortcut.defaultStartNarration
    @Published private(set) var togglePlaybackShortcut = NarrasonShortcut.defaultTogglePlayback
    @Published private(set) var shortcutMessage: String?
    @Published private(set) var activeShortcutAction: ShortcutAction?
    @Published private(set) var clipboardHistory = ClipboardHistory(maximumEntries: 5)
    @Published private(set) var historyEntries = TerminalHistoryStore().cachedEntries()
    @Published var historyError: String?
    @Published private(set) var historyStatistics: TerminalTextStatistics?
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
        } else if isGenerating {
            pendingFavorite.toggle()
        }
    }

    private var historyRefreshTask: Task<Void, Never>?
    func refreshHistory() {
        Task { await refresh() }
        historyEntries = TerminalHistoryStore().cachedEntries()
        guard historyRefreshTask == nil else { return }
        let protectedIDs = Set([selectedHistoryID].compactMap { $0 })
        historyRefreshTask = Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                Result {
                    let store = TerminalHistoryStore()
                    try store.enforceRetention(protecting: protectedIDs)
                    return try store.entries()
                }
            }.value
            guard let self else { return }
            self.historyRefreshTask = nil
            switch result {
            case .success(let entries): self.historyEntries = entries
            case .failure(let error): self.historyError = "播客库读取或清理失败：" + error.localizedDescription
            }
        }
    }
    @Published private(set) var selectedHistoryID: UUID?

    func deleteHistory(_ entry: TerminalHistoryEntry) {
        do {
            try TerminalHistoryStore().delete(entry)
            if selectedHistoryID == entry.id { stopPlayback() }
            refreshHistory()
        } catch { historyError = "历史删除失败：" + error.localizedDescription }
    }

    func replayHistory(_ entry: TerminalHistoryEntry) {
        guard clientEnabled, !isGenerating else { return }
        if selectedHistoryID == entry.id, player.isLoaded { player.togglePlayback(); return }
        do {
            try player.load(data: TerminalHistoryStore().wavData(for: entry))
            selectedHistoryID = entry.id
            playerTitle = entry.readableTitle
            playerIdentity = entry.playerIdentity
            historyStatistics = entry.statistics
            pendingInputChars = entry.inputChars
            message = "正在播放历史录音"
        } catch { historyError = "历史播放失败：" + error.localizedDescription }
    }
    @Published var message: String?
    @Published private(set) var playerTitle = "还没有正在播放的讲述"
    @Published private(set) var playerIdentity = TerminalPlayerIdentity()

    private func setPlayerPersona(id: String?, compression: Double?, speed: Double?) {
        playerIdentity = TerminalPlayerIdentity(personaID: id, compression: compression, speed: speed)
    }
    @Published private(set) var requestProgress: PipelineProgressSnapshot?

    let player = AudioPlayerController()
    @Published private(set) var clientInstalled = UserDefaults.standard.object(forKey: "Narrason.clientInstalled") as? Bool ?? true
    @Published private(set) var clientEnabled = UserDefaults.standard.object(forKey: "Narrason.clientEnabled") as? Bool ?? true
    @Published private(set) var serverRunning = false
    @Published private(set) var serverInstalled = false
    @Published private(set) var serverLegacy = false
    @Published var settingsMessage: String?
    @Published var serverBusy = false
    @Published var serverAddress = UserDefaults.standard.string(forKey: "Narrason.serverAddress") ?? "http://127.0.0.1:17831"
    @Published private(set) var serviceURL = URL(string: UserDefaults.standard.string(forKey: "Narrason.serverAddress") ?? "http://127.0.0.1:17831") ?? URL(string: "http://127.0.0.1:17831")!

    private var client: NarrasonClient
    private let pasteboard: NSPasteboard
    private let launchAgent: NarrasonLaunchAgent
    private var monitoringTask: Task<Void, Never>?
    private var configurationRefreshTask: Task<Void, Never>?
    private var configurationRefreshID: UUID?
    private var configurationLibraryPath = TerminalHistoryStore().directory.standardizedFileURL.path
    private var clipboardMonitoringTask: Task<Void, Never>?
    private var generationTask: Task<Void, Never>?
    private var generationCancellation: TerminalCancellation?
    private var pauseTimeoutTask: Task<Void, Never>?
    private var restartTask: Task<Void, Never>?
    private var shortcutMonitor: GlobalShortcutMonitor?
    private var hasInitializedSelections = false
    private var lastPasteboardChangeCount: Int
    private var pendingInputChars: Int?

    private static let maximumInputCharacters = 200_000

    let compressionRatios = NarrasonTerminalContract.compressionOptions.map(\.value)
    let speeds = NarrasonTerminalContract.speedOptions.map(\.value)

    init(
        client: NarrasonClient? = nil,
        pasteboard: NSPasteboard = .general,
        launchAgent: NarrasonLaunchAgent = NarrasonLaunchAgent()
    ) {
        self.client = client ?? NarrasonClient()
        self.pasteboard = pasteboard
        self.launchAgent = launchAgent
        serverRunning = launchAgent.isRunning
        serverInstalled = launchAgent.isInstalled
        serverLegacy = launchAgent.isLegacyInstallation
        lastPasteboardChangeCount = pasteboard.changeCount
        self.client = client ?? NarrasonClient(baseURL: serviceURL)
        configuration = TerminalReaderResourceStore(serviceURL: serviceURL).cachedConfiguration()?.terminalConfiguration
        startNarrationShortcut = Self.loadShortcut(forKey: "startNarration") ?? .defaultStartNarration
        togglePlaybackShortcut = Self.loadShortcut(forKey: "togglePlayback") ?? .defaultTogglePlayback
        if clientEnabled { captureCurrentClipboard() }
        player.onPaused = { [weak self] in self?.schedulePauseTimeoutIfStreaming() }
        player.onResumed = { [weak self] in self?.pauseTimeoutTask?.cancel(); self?.pauseTimeoutTask = nil }
        startMonitoring()
        if clientEnabled { startClipboardMonitoring(); installShortcuts() }
    }

    private func installShortcuts() {
        shortcutMonitor = GlobalShortcutMonitor(
            startNarrationShortcut: startNarrationShortcut,
            togglePlaybackShortcut: togglePlaybackShortcut,
            onStartNarration: { [weak self] in
                Task { @MainActor [weak self] in self?.performPrimaryAction() }
            },
            onTogglePlayback: { [weak self] in
                Task { @MainActor [weak self] in self?.togglePlayback() }
            },
            onShortcutCaptured: { [weak self] shortcut in
                Task { @MainActor [weak self] in
                    guard let self, let action = self.activeShortcutAction else { return }
                    self.setShortcut(action, to: shortcut)
                }
            },
            onRecordingCancelled: { [weak self] in
                Task { @MainActor [weak self] in self?.finishShortcutRecording() }
            },
            onInvalidShortcut: { [weak self] in
                Task { @MainActor [weak self] in self?.shortcutRecordingDidReceiveInvalidKey() }
            }
        )
    }

    deinit {
        monitoringTask?.cancel()
        configurationRefreshTask?.cancel()
        clipboardMonitoringTask?.cancel()
        generationTask?.cancel()
        restartTask?.cancel()
    }

    func startMonitoring() {
        guard monitoringTask == nil else { return }
        monitoringTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let seconds = self?.isGenerating == true ? 1.0 : 5.0
                try? await Task.sleep(for: .seconds(seconds))
            }
        }
    }

    func startClipboardMonitoring() {
        guard clipboardMonitoringTask == nil else { return }
        clipboardMonitoringTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                self?.captureClipboardIfChanged()
            }
        }
    }

    var selectedClipboardEntry: ClipboardEntry? {
        clipboardHistory.selectedEntry
    }

    var isRestarting: Bool {
        serviceState == .restarting
    }

    var clipboardEntries: [ClipboardEntry] {
        clipboardHistory.entries
    }

    var selectedClipboardEntryId: ClipboardEntry.ID? {
        clipboardHistory.selectedEntryId
    }

    var selectedClipboardPosition: Int? {
        guard let selectedClipboardEntry,
              let index = clipboardEntries.firstIndex(where: { $0.id == selectedClipboardEntry.id }) else { return nil }
        return index + 1
    }

    func selectClipboardEntry(_ entry: ClipboardEntry) {
        clipboardHistory.select(entry)
    }

    var liveProgressText: String? {
        guard isGenerating, let progress = requestProgress else { return nil }
        let elapsed = Self.duration(progress.elapsedMs)
        switch progress.stage {
        case "preparing":
            return "正在整理输入 · 已用 \(elapsed)"
        case "oralizing":
            return "正在改写口播稿 \(progress.current)/\(progress.total) · 已用 \(elapsed)"
        case "synthesizing":
            return "正在生成语音 \(progress.current)/\(progress.total) · 已用 \(elapsed)"
        case "downloading":
            return "正在接收音频 \(progress.current)/\(progress.total) · 已用 \(elapsed)"
        case "merging":
            return "正在合并 \(progress.total) 段音频 · 已用 \(elapsed)"
        default:
            return "正在生成讲述 · 已用 \(elapsed)"
        }
    }

    var lastTimingHeadline: String? {
        guard let timings = health?.pipeline?.lastRun?.timings else { return nil }
        return "上次总耗时 \(Self.duration(timings.totalMs)) · \(timings.segments) 段"
    }

    var fallbackStatusText: String? {
        switch health?.pipeline?.lastRun?.fallbackReason {
        case "token-plan-quota":
            return "7天流量用尽，已自动启用流量接入点"
        case "token-plan-unpurchased":
            return "Token Plan 无模型权限，已自动启用流量接入点"
        default:
            return nil
        }
    }

    var lastTimingBreakdown: String? {
        guard let timings = health?.pipeline?.lastRun?.timings else { return nil }
        return [
            "排队 \(Self.duration(timings.queueWaitMs))",
            "改写 \(Self.duration(timings.oralizeMs))",
            "TTS \(Self.duration(timings.ttsMs))",
            "音频接收 \(Self.duration(timings.downloadMs))",
            "合并 \(Self.duration(timings.mergeMs))",
        ].joined(separator: " · ")
    }

    var displayedTextStats: TextStatisticsSnapshot? {
        if isGenerating, let active = requestProgress?.textStats {
            return active
        }
        return historyStatistics ?? health?.pipeline?.lastRun?.textStats
    }

    var characterCountsText: String {
        TerminalInformationFormatter.characterCounts(
            statistics: displayedTextStats,
            pendingInputChars: pendingInputChars
        )
    }

    func refresh() async {
        serverRunning = launchAgent.isRunning
        serverInstalled = launchAgent.isInstalled
        serverLegacy = launchAgent.isLegacyInstallation
        guard !isRestarting, clientEnabled else { return }
        let requestedURL = serviceURL
        let libraryPath = TerminalHistoryStore().directory.standardizedFileURL.path
        if configurationLibraryPath != libraryPath {
            configurationLibraryPath = libraryPath
            configurationRefreshTask?.cancel()
            configurationRefreshTask = nil
            configuration = TerminalReaderResourceStore(serviceURL: serviceURL).cachedConfiguration()?.terminalConfiguration
        }
        if configurationRefreshTask == nil {
            let refreshID = UUID()
            configurationRefreshID = refreshID
            let readerClient = client
            configurationRefreshTask = Task { [weak self] in
                defer { if self?.configurationRefreshID == refreshID { self?.configurationRefreshTask = nil } }
                guard let snapshot = try? await readerClient.configuration(), let self,
                      configurationRefreshID == refreshID, clientEnabled, requestedURL == serviceURL,
                      libraryPath == TerminalHistoryStore().directory.standardizedFileURL.path, !Task.isCancelled else { return }
                configuration = snapshot
                synchronizeSelections(with: snapshot)
            }
        }
        do {
            let snapshot = try await client.health()
            guard clientEnabled, requestedURL == serviceURL, !Task.isCancelled else { return }
            self.health = snapshot
            serviceState = .online(configured: snapshot.configured)
            if message == "无法连接 Narrason 服务。" {
                message = nil
            }
        } catch is CancellationError {
            return
        } catch {
            guard clientEnabled, requestedURL == serviceURL, !Task.isCancelled else { return }
            health = nil
            serviceState = .offline
            if !isGenerating {
                message = "无法连接 Narrason 服务。"
            }
        }
    }

    func narrateSelectedClipboard() {
        narrateText(nil)
    }

    func narrateText(_ savedText: String?) {
        guard clientEnabled, generationTask == nil else { return }
        guard case .online(let configured) = serviceState, configured else {
            message = serviceState == .offline ? "服务未运行，暂时不能讲述。" : "请先在网页中完成服务配置。"
            return
        }
        if savedText == nil { captureClipboardIfChanged() }
        guard let clipboard = savedText ?? selectedClipboardEntry?.text else {
            message = "最近复制中没有可讲述的文字。"
            return
        }
        guard clipboard.count <= Self.maximumInputCharacters else {
            message = "剪贴板文字超过 20 万字符，请缩短后再试。"
            return
        }

        let voice = NarrasonTerminalContract.autoPersonaID
        guard !voice.isEmpty else {
            message = "服务没有可用的讲述人格。"
            return
        }
        let ratio: Double? = nil
        let speed: Double? = nil
        if let configuration {
            resetRequestSelections(with: configuration)
        }
        player.stop()
        selectedHistoryID = nil
        historyStatistics = nil
        pendingInputChars = clipboard.count
        pendingFavorite = false
        playerTitle = "正在生成新的讲述"
        playerIdentity = TerminalPlayerIdentity()
        requestProgress = nil
        isGenerating = true
        message = "正在生成讲述…"
        restartMonitoring()
        let cancellation = TerminalCancellation()
        generationCancellation = cancellation
        generationTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.isGenerating = false
                self.requestProgress = nil
                self.generationTask = nil
                self.restartMonitoring()
            }
            do {
                let completion = try await self.client.synthesizeStreaming(
                    text: clipboard,
                    voice: voice,
                    oralizationRatio: ratio,
                    speed: speed,
                    cancellation: cancellation,
                    onAccepted: { sampleRate in
                        try Task.checkCancellation()
                        try self.player.beginPCMStream(sampleRate: sampleRate)
                        self.message = "等待首帧音频…"
                    },
                    onProgress: { progress in
                        guard !Task.isCancelled else { return }
                        self.requestProgress = progress
                    },
                    onScript: { _ in },
                    onAudio: { data in
                        try Task.checkCancellation()
                        try self.player.appendPCM(data)
                        self.message = "正在实时播放"
                    },
                    onIdentity: { identity in
                        guard !Task.isCancelled else { return }
                        self.playerIdentity = identity
                    },
                    isFavorite: { self.pendingFavorite }
                )
                try Task.checkCancellation()
                self.player.finishPCMStream()
                self.selectedHistoryID = completion.historySaveError == nil ? completion.historyID : nil
                self.historyError = completion.historySaveError
                self.refreshHistory()
                self.historyStatistics = completion.textStats
                self.setPlayerPersona(id: completion.personaID, compression: completion.effectiveCompression, speed: completion.effectiveSpeed)
                if let title = completion.displayTitle { self.playerTitle = title }
                self.message = completion.historySaveError.map { "已生成，但历史保存失败：" + $0 } ?? "讲述已保存到历史"
                await self.refresh()
            } catch is CancellationError {
                self.player.stop()
                self.playerIdentity = TerminalPlayerIdentity()
                self.playerTitle = "本次讲述已取消"
                self.message = "已取消生成"
            } catch {
                self.player.stop()
                self.playerIdentity = TerminalPlayerIdentity()
                self.playerTitle = "本次讲述未能完成"
                self.message = error.localizedDescription
            }
        }
    }

    func cancelGeneration() {
        generationCancellation?.cancel(.userCancelled)
        generationTask?.cancel()
    }

    var hasActiveNarration: Bool {
        isGenerating || player.isLoaded && (player.isPlaying || player.currentTime < player.duration)
    }

    func stopPlayback() {
        cancelGeneration()
        pauseTimeoutTask?.cancel()
        pauseTimeoutTask = nil
        player.stop()
        selectedHistoryID = nil
        playerIdentity = TerminalPlayerIdentity()
        playerTitle = "还没有正在播放的讲述"
        message = nil
    }

    func togglePlayback() { if clientEnabled { player.togglePlayback() } }

    func beginShortcutRecording(for action: ShortcutAction) {
        activeShortcutAction = action
        shortcutMessage = nil
        shortcutMonitor?.beginRecording()
    }

    func finishShortcutRecording() {
        activeShortcutAction = nil
        shortcutMonitor?.finishRecording()
    }

    func shortcutRecordingDidReceiveInvalidKey() {
        shortcutMessage = "请至少使用一个修饰键，例如 ⌘。或 ⌘,。"
    }

    func setShortcut(_ action: ShortcutAction, to shortcut: NarrasonShortcut) {
        guard shortcut != startNarrationShortcut || action != .togglePlayback,
              shortcut != togglePlaybackShortcut || action != .startNarration else {
            shortcutMessage = "两个快捷键不能相同。"
            finishShortcutRecording()
            return
        }

        var nextStartShortcut = startNarrationShortcut
        var nextToggleShortcut = togglePlaybackShortcut
        switch action {
        case .startNarration:
            nextStartShortcut = shortcut
        case .togglePlayback:
            nextToggleShortcut = shortcut
        }
        if shortcutMonitor?.update(
            startNarrationShortcut: nextStartShortcut,
            togglePlaybackShortcut: nextToggleShortcut
        ) == false {
            shortcutMessage = "该快捷键已被系统或其他 App 占用，请换一个组合键。"
            finishShortcutRecording()
            return
        }

        startNarrationShortcut = nextStartShortcut
        togglePlaybackShortcut = nextToggleShortcut
        Self.saveShortcut(startNarrationShortcut, forKey: "startNarration")
        Self.saveShortcut(togglePlaybackShortcut, forKey: "togglePlayback")
        activeShortcutAction = nil
        shortcutMessage = "快捷键已保存。"
        finishShortcutRecording()
    }

    func resetShortcuts() {
        let defaultStartShortcut = NarrasonShortcut.defaultStartNarration
        let defaultToggleShortcut = NarrasonShortcut.defaultTogglePlayback
        if shortcutMonitor?.update(
            startNarrationShortcut: defaultStartShortcut,
            togglePlaybackShortcut: defaultToggleShortcut
        ) == false {
            shortcutMessage = "默认快捷键已被系统或其他 App 占用。"
            finishShortcutRecording()
            return
        }
        startNarrationShortcut = defaultStartShortcut
        togglePlaybackShortcut = defaultToggleShortcut
        Self.saveShortcut(startNarrationShortcut, forKey: "startNarration")
        Self.saveShortcut(togglePlaybackShortcut, forKey: "togglePlayback")
        shortcutMessage = "已恢复默认快捷键。"
        finishShortcutRecording()
    }

    private func schedulePauseTimeoutIfStreaming() {
        guard generationTask != nil else { return }
        pauseTimeoutTask?.cancel()
        pauseTimeoutTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(NarrasonTerminalContract.pauseTimeoutMs)) }
            catch { return }
            guard let self, !self.player.isPlaying, self.generationTask != nil else { return }
            self.generationCancellation?.cancel(.pauseTimeout)
            self.generationTask?.cancel()
            self.player.stop()
            self.message = "暂停超时，已停止讲述"
        }
    }

    func performPrimaryAction() {
        if isGenerating {
            stopPlayback()
        } else {
            narrateSelectedClipboard()
        }
    }

    func openConfiguration() {
        NSWorkspace.shared.open(serviceURL)
    }

    func restartService() {
        guard restartTask == nil, !serverBusy else { return }
        guard !isGenerating else {
            message = "请先取消当前讲述，再重启服务。"
            return
        }
        do {
            try launchAgent.restart()
            serviceState = .restarting
            health = nil
            message = "正在重启服务…"
            settingsMessage = "正在重启本地服务…"
            restartTask = Task { [weak self] in
                await self?.waitForRestartRecovery()
            }
        } catch {
            serviceState = .restartFailed
            message = "无法发起服务重启：\(error.localizedDescription)"
            settingsMessage = message
        }
    }

    func installClient() {
        clientInstalled = true
        UserDefaults.standard.set(true, forKey: "Narrason.clientInstalled")
        setClientEnabled(true)
    }

    func uninstallClient() {
        setClientEnabled(false)
        clientInstalled = false
        UserDefaults.standard.set(false, forKey: "Narrason.clientInstalled")
        for key in ["Narrason.serverAddress", "Narrason.shortcut.v2.startNarration", "Narrason.shortcut.v2.togglePlayback"] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        startNarrationShortcut = .defaultStartNarration
        togglePlaybackShortcut = .defaultTogglePlayback
        serverAddress = "http://127.0.0.1:17831"
        serviceURL = URL(string: serverAddress)!
        client = NarrasonClient()
        configuration = nil
        health = nil
        hasInitializedSelections = false
        selectedPersonaId = NarrasonTerminalContract.defaultSelectedPersonaID
        selectedCompressionRatio = NarrasonTerminalContract.defaultSelectedCompression
        selectedSpeed = NarrasonTerminalContract.defaultSelectedSpeed
        playerTitle = "客户端尚未安装"
        pendingInputChars = nil
        settingsMessage = "客户端已卸载，快捷键与连接设置已清除。"
    }

    func setClientEnabled(_ enabled: Bool) {
        guard !enabled || clientInstalled else { return }
        clientEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "Narrason.clientEnabled")
        if enabled {
            captureCurrentClipboard()
            startClipboardMonitoring()
            installShortcuts()
        } else {
            finishShortcutRecording()
            shortcutMonitor = nil
            clipboardMonitoringTask?.cancel()
            clipboardMonitoringTask = nil
            pauseTimeoutTask?.cancel()
            stopPlayback()
            clipboardHistory = ClipboardHistory(maximumEntries: 5)
        }
    }

    func saveServerAddress() {
        guard let url = URL(string: serverAddress.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(url.scheme ?? ""), url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else {
            settingsMessage = "请输入有效的 HTTP 或 HTTPS 服务地址。"
            return
        }
        guard !isGenerating else { settingsMessage = "请先停止当前讲述。"; return }
        serverAddress = url.absoluteString
        serviceURL = url
        UserDefaults.standard.set(serverAddress, forKey: "Narrason.serverAddress")
        client = NarrasonClient(baseURL: url)
        configurationRefreshTask?.cancel()
        configurationRefreshTask = nil
        configuration = TerminalReaderResourceStore(serviceURL: url).cachedConfiguration()?.terminalConfiguration
        health = nil
        hasInitializedSelections = false
        restartMonitoring()
        settingsMessage = "连接地址已保存。"
    }

    func manageServer(_ action: ServerAction) {
        guard !serverBusy else { return }
        serverBusy = true
        settingsMessage = nil
        Task {
            defer { serverBusy = false }
            do {
                let agent = launchAgent
                try await Task.detached {
                    switch action {
                    case .install: try agent.install()
                    case .start: try agent.start()
                    case .stop: try agent.stop()
                    case .uninstall: try agent.uninstall()
                    }
                }.value
                if action == .start {
                    let localClient = NarrasonClient()
                    var recovered = false
                    for _ in 0..<24 {
                        if (try? await localClient.health()) != nil { recovered = true; break }
                        try await Task.sleep(for: .milliseconds(500))
                    }
                    guard recovered else {
                        settingsMessage = "启动命令已提交，但本机服务尚未恢复，请检查服务日志。"
                        await refresh()
                        return
                    }
                }
                settingsMessage = action == .uninstall ? "服务端已卸载。" : "服务操作已完成。"
            } catch { settingsMessage = error.localizedDescription }
            await refresh()
        }
    }

    enum ServerAction: Sendable { case install, start, stop, uninstall }

    var requestAppLifecycle: ((AppLifecycle.Intent) -> Void)?

    func quit() { requestAppLifecycle?(.quit) }
    func restartApp() { requestAppLifecycle?(.restart) }

    private func restartMonitoring() {
        monitoringTask?.cancel()
        monitoringTask = nil
        startMonitoring()
    }

    private func waitForRestartRecovery() async {
        defer { restartTask = nil }
        let localClient = NarrasonClient()
        for _ in 0..<24 {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            do {
                async let health = localClient.health()
                async let configuration = localClient.configuration()
                let snapshot = try await (health, configuration)
                self.health = snapshot.0
                self.configuration = snapshot.1
                synchronizeSelections(with: snapshot.1)
                serviceState = .online(configured: snapshot.0.configured)
                message = "服务已恢复"
                settingsMessage = "本地服务已恢复。"
                return
            } catch is CancellationError {
                return
            } catch {
                continue
            }
        }
        serviceState = .restartFailed
        message = "服务在 12 秒内未恢复"
        settingsMessage = "重启失败：本地服务在 12 秒内未恢复。"
    }

    private func captureClipboardIfChanged() {
        guard clientEnabled else { return }
        let changeCount = pasteboard.changeCount
        guard changeCount != lastPasteboardChangeCount else { return }
        lastPasteboardChangeCount = changeCount
        captureCurrentClipboard()
    }

    private func captureCurrentClipboard() {
        guard let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty,
              text.count <= Self.maximumInputCharacters else { return }

        clipboardHistory.record(text)
    }

    private func synchronizeSelections(with configuration: ConfigurationSnapshot) {
        if !hasInitializedSelections {
            resetRequestSelections(with: configuration)
            hasInitializedSelections = true
            return
        }
        if selectedPersonaId != NarrasonTerminalContract.autoPersonaID && !configuration.personas.contains(where: { $0.id == selectedPersonaId }) {
            resetRequestSelections(with: configuration)
        }
    }

    private func resetRequestSelections(with configuration: ConfigurationSnapshot) {
        selectedPersonaId = NarrasonTerminalContract.defaultSelectedPersonaID
        selectedCompressionRatio = NarrasonTerminalContract.defaultSelectedCompression
        selectedSpeed = NarrasonTerminalContract.defaultSelectedSpeed
    }

    private static func duration(_ milliseconds: Int) -> String {
        if milliseconds < 1_000 { return "\(milliseconds)ms" }
        return String(format: "%.1f秒", Double(milliseconds) / 1_000)
    }

    private static func loadShortcut(forKey key: String) -> NarrasonShortcut? {
        guard let data = UserDefaults.standard.data(forKey: "Narrason.shortcut.v2.\(key)") else { return nil }
        return try? JSONDecoder().decode(NarrasonShortcut.self, from: data)
    }

    private static func saveShortcut(_ shortcut: NarrasonShortcut, forKey key: String) {
        guard let data = try? JSONEncoder().encode(shortcut) else { return }
        UserDefaults.standard.set(data, forKey: "Narrason.shortcut.v2.\(key)")
    }
}
