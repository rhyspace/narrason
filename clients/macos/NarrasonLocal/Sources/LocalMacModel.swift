import AppKit
import NarrasonLibraryCore
import NarrasonEngineCore
import NarrasonLocalSettings
import NarrasonTerminalCore
import UniformTypeIdentifiers

@MainActor
final class LocalMacModel: ObservableObject {
    @Published var developerDirty = false
    @Published var developerBusy = false
    var saveDeveloper: (() async -> Bool)?
    var discardDeveloper: (() -> Void)?
    @Published var section: LocalApplicationSection = .library
    @Published var configurationSyncStatus = "尚未发布配置"
    @Published var message: String?
    @Published var narrationStatus = "复制文字后，点击 Narrason 图标开始朗读。"
    @Published var liveTitle = "正在讲述"
    @Published var liveIdentity = TerminalPlayerIdentity()
    @Published var liveCounts = ""
    @Published var shortcutMessage: String?
    @Published private(set) var historyEntries: [TerminalHistoryEntry] = []
    @Published private(set) var selectedHistory: TerminalHistoryEntry?
    @Published private(set) var isRequestRunning = false
    let player = AudioPlayerController()
    private var playbackStore: TerminalHistoryStore?
    @Published var playbackConfiguration: TerminalConfiguration?
    @Published private(set) var libraryID = LibrarySelection.selectedID
    var presentLibrary: (() -> Void)?
    var presentPlayer: (() -> Void)?
    @Published var configurationReady = false
    @Published var configuration: TerminalConfiguration?
    @Published var historyError: String?
    @Published var savedForLaterID: UUID?
    @Published private var pendingFavorite = false
    @Published var narrationError: String?
    @Published private var completedHistoryID: UUID?
    var isGenerating: Bool { isRequestRunning }
    var selectedHistoryID: UUID? { selectedHistory?.id ?? completedHistoryID }
    var hasActiveNarration: Bool { isGenerating || player.isLoaded }
    var playerTitle: String { selectedHistory?.readableTitle ?? liveTitle }
    var playerIdentity: TerminalPlayerIdentity { selectedHistory?.playerIdentity ?? liveIdentity }
    var characterCountsText: String { selectedHistory.map { "\($0.inputChars) → \($0.statistics?.oralizedChars ?? $0.script.count) 字" } ?? liveCounts }
    var connectionStatus: TerminalConnectionStatus { configurationReady ? .connected : .checking }
    var connectionDescription: String { "本地讲述" }
    var playerIsFavorite: Bool { (playbackStore?.context?.id == LibrarySelection.selectedID ? historyEntries.first { $0.id == selectedHistoryID }?.isFavorite : nil) ?? pendingFavorite }
    func togglePlayback() { player.togglePlayback() }
    func stopPlayback() { stopNarration() }
    func togglePlayerFavorite() {
        guard let store = playbackStore else { return }
        if let id = selectedHistoryID {
            do {
                guard let entry = try store.entries().first(where: { $0.id == id }) else { return }
                try store.setFavorite(entry, to: !entry.isFavorite)
                pendingFavorite = !entry.isFavorite
                refreshHistory()
            } catch { historyError = error.localizedDescription }
        } else if isGenerating { pendingFavorite.toggle() }
    }
    func toggleFavorite(_ entry: TerminalHistoryEntry) {
        do { try TerminalHistoryStore().setFavorite(entry, to: !entry.isFavorite); refreshHistory() }
        catch { historyError = error.localizedDescription }
    }
    func deleteHistory(_ entry: TerminalHistoryEntry) {
        do {
            try TerminalHistoryStore().delete(entry)
            if playbackStore?.context?.id == LibrarySelection.selectedID, selectedHistoryID == entry.id { stopPlayback(); selectedHistory = nil; completedHistoryID = nil }
            refreshHistory()
        } catch { historyError = error.localizedDescription }
    }
    @Published var historyRefreshID = UUID()
    @Published var historyFolderName = TerminalHistoryStore.selectedFolderName
    @Published var apiKeyInput = ""
    @Published var tokenPlanKeyInput = ""
    @Published private(set) var apiKeyConfigured = false
    @Published private(set) var tokenPlanKeyConfigured = false
    @Published var credentialMessage: String?
    private let credentials = LocalCredentialStore()
    @Published private(set) var clientEnabled: Bool
    @Published private(set) var startShortcut: NarrasonShortcut
    @Published private(set) var playbackShortcut: NarrasonShortcut
    @Published private(set) var recording: ShortcutAction?
    let repository: LocalConfigurationRepository
    let readers: TerminalReaderEditorModel
    private var monitor: GlobalShortcutMonitor?
    private var recordingMonitor: Any?
    private var request: Task<Void, Never>?
    private var runID = UUID()
    var lifecycle: ((AppLifecycle.Intent) -> Void)?

    init() {
        let defaults = UserDefaults.standard
        // A separately installed app must not take the production app's hotkeys on first launch.
        clientEnabled = defaults.object(forKey: "Narrason.clientEnabled") as? Bool ?? false
        startShortcut = Self.shortcut("startNarration") ?? .defaultStartNarration
        playbackShortcut = Self.shortcut("togglePlayback") ?? .defaultTogglePlayback
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NarrasonLocal/Settings", isDirectory: true)
        let repository = LocalConfigurationRepository(directory: root, sharedReaders: true)
        self.repository = repository
        let voiceService = makeLocalVoiceService(repository: repository)
        readers = TerminalReaderEditorModel(serviceURL: LibrarySelection.editorURL,
            cacheRoot: root.appendingPathComponent("EditorCache"), serviceFactory: { _ in voiceService }, onSaved: {})
        if clientEnabled { installMonitor() }
    }

    private var didStart = false
    func start() async {
        guard !didStart else { return }
        didStart = true
        refreshHistory()
        refreshCredentialStatus()
        do {
            configurationReady = await repository.hasConfiguration()
            if configurationReady {
                let data = try await repository.exportConfiguration()
                let envelope = try JSONSerialization.jsonObject(with: data) as! [String: Any]
                configuration = try JSONDecoder().decode(TerminalConfiguration.self, from: JSONSerialization.data(withJSONObject: envelope["config"]!))
            }
            await publishSharedConfiguration()
            if configurationReady, !readers.isDirty { await readers.reload() }
        } catch { message = error.localizedDescription }
    }

    private var publishingConfiguration = false
    private var publishAgain = false
    private var publicationWaiters: [CheckedContinuation<Void, Never>] = []
    func publishSharedConfiguration() async {
        if publishingConfiguration {
            publishAgain = true
            await withCheckedContinuation { publicationWaiters.append($0) }
            return
        }
        publishingConfiguration = true
        defer {
            publishingConfiguration = false
            let waiters = publicationWaiters
            publicationWaiters.removeAll()
            for waiter in waiters { waiter.resume() }
        }
        repeat {
        publishAgain = false
        do {
            let data = try await repository.exportConfiguration()
            let snapshot = try TerminalReaderConfiguration(responseData: data)
            configurationSyncStatus = "资料库配置已同步 · " + String((snapshot.revision ?? "").prefix(8))
        } catch { configurationSyncStatus = "配置未发布：" + error.localizedDescription }
        } while publishAgain
    }

    func refreshPresentationConfiguration() async {
        let expectedID = LibrarySelection.selectedID
        await publishSharedConfiguration()
        do {
            let data = try await repository.exportConfiguration()
            guard expectedID == LibrarySelection.selectedID else { return }
            let envelope = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            configuration = try JSONDecoder().decode(TerminalConfiguration.self, from: JSONSerialization.data(withJSONObject: envelope["config"]!))
        } catch { message = error.localizedDescription }
    }

    func refreshCredentialStatus() {
        let credentials = credentials
        Task {
            let result = await Task.detached {
                Result { (try credentials.contains(.payAsYouGo), try credentials.contains(.tokenPlan)) }
            }.value
            switch result {
            case .success(let status):
                apiKeyConfigured = status.0; tokenPlanKeyConfigured = status.1
            case .failure(let error): credentialMessage = error.localizedDescription
            }
        }
    }

    func saveCredential(_ profile: LocalCredentialStore.Profile) {
        let input = profile == .payAsYouGo ? apiKeyInput : tokenPlanKeyInput
        do {
            try credentials.save(input.trimmingCharacters(in: .whitespacesAndNewlines), profile: profile)
            apiKeyInput = ""; tokenPlanKeyInput = ""
            refreshCredentialStatus()
            credentialMessage = "API Key 已保存到本 App 的钥匙串。"
        } catch { credentialMessage = error.localizedDescription }
    }

    func importConfiguration() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let importingLibraryID = LibrarySelection.selectedID
        Task {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                try await repository.importBaseline(Data(contentsOf: url), expectedLibraryID: importingLibraryID)
                configurationReady = true
                await readers.reload()
                await refreshPresentationConfiguration()
                message = "配置已导入。"
            } catch { message = error.localizedDescription }
        }
    }

    func exportConfiguration() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "NarrasonLocal-config.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        Task {
            do {
                let data = try await repository.exportConfiguration()
                try data.write(to: destination, options: .atomic)
                message = "已导出本地配置，不含密钥。"
            } catch { message = error.localizedDescription }
        }
    }

    func setClientEnabled(_ enabled: Bool) {
        clientEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "Narrason.clientEnabled")
        if enabled { installMonitor() }
        else { finishRecording(); monitor = nil; shortcutMessage = "全局快捷键已关闭；界面按钮仍可使用。" }
    }

    private func installMonitor() {
        monitor = nil
        monitor = GlobalShortcutMonitor(startNarrationShortcut: startShortcut, togglePlaybackShortcut: playbackShortcut,
            onStartNarration: { [weak self] in Task { @MainActor in
                self?.presentPlayer?()
                self?.narrateClipboard(presentApplication: false)
            } },
            onTogglePlayback: { [weak self] in Task { @MainActor in self?.toggleHistoryPlayback() } },
            onShortcutCaptured: { [weak self] shortcut in Task { @MainActor in self?.setShortcut(shortcut) } },
            onRecordingCancelled: { [weak self] in Task { @MainActor in self?.finishRecording() } },
            onInvalidShortcut: { [weak self] in Task { @MainActor in self?.message = "请至少使用一个修饰键。" } })
        if monitor?.update(startNarrationShortcut: startShortcut, togglePlaybackShortcut: playbackShortcut) == false {
            monitor = nil
            clientEnabled = false
            UserDefaults.standard.set(false, forKey: "Narrason.clientEnabled")
            shortcutMessage = "快捷键启用失败：可能被旧 Narrason 或其他 App 占用。请修改组合键后再开启；也可直接点击播客页图标。"
        } else { shortcutMessage = "快捷键已启用：" + startShortcut.displayName }
    }
    func beginRecording(_ action: ShortcutAction) {
        finishRecording()
        recording = action
        if let monitor { monitor.beginRecording(); return }
        // Recording must work even when global registration is disabled or conflicted.
        recordingMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                guard let self, self.recording != nil, !event.isARepeat else { return false }
                if event.keyCode == 53 { self.finishRecording(); return true }
                guard let shortcut = NarrasonShortcut(event: event) else {
                    self.shortcutMessage = "请至少使用一个修饰键。"; return true
                }
                self.setShortcut(shortcut)
                return true
            }
            return handled ? nil : event
        }
    }
    func finishRecording() {
        recording = nil; monitor?.finishRecording()
        if let recordingMonitor { NSEvent.removeMonitor(recordingMonitor) }
        recordingMonitor = nil
    }
    private func setShortcut(_ shortcut: NarrasonShortcut) {
        guard let action = recording else { return }
        let start = action == .startNarration ? shortcut : startShortcut
        let playback = action == .togglePlayback ? shortcut : playbackShortcut
        guard start != playback else { message = "两个快捷键不能相同。"; finishRecording(); return }
        applyShortcuts(start: start, playback: playback)
    }
    private func applyShortcuts(start: NarrasonShortcut, playback: NarrasonShortcut) {
        defer { finishRecording() }
        guard monitor?.update(startNarrationShortcut: start, togglePlaybackShortcut: playback) != false else {
            message = "快捷键已被占用，请换一个组合键。"; return
        }
        startShortcut = start; playbackShortcut = playback
        UserDefaults.standard.set(try? JSONEncoder().encode(start), forKey: "Narrason.shortcut.v2.startNarration")
        UserDefaults.standard.set(try? JSONEncoder().encode(playback), forKey: "Narrason.shortcut.v2.togglePlayback")
        shortcutMessage = "快捷键已保存：" + start.displayName
    }
    func resetShortcuts() { applyShortcuts(start: .defaultStartNarration, playback: .defaultTogglePlayback) }
    private static func shortcut(_ key: String) -> NarrasonShortcut? {
        UserDefaults.standard.data(forKey: "Narrason.shortcut.v2." + key).flatMap { try? JSONDecoder().decode(NarrasonShortcut.self, from: $0) }
    }

    func chooseHistoryFolder(defaultFolder: Bool) {
        guard canChangeLibrary() else { return }
        do {
            if defaultFolder { try TerminalHistoryStore.selectDefaultICloudFolder() }
            else {
                let panel = NSOpenPanel()
                panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = false
                panel.prompt = "使用此文件夹"; panel.directoryURL = TerminalHistoryStore.historyFolderPickerStartDirectory
                guard panel.runModal() == .OK, let folder = panel.url else { return }
                try TerminalHistoryStore.selectFolder(folder)

            }
            Task {
                if let context = try? LibrarySelection.current(), !FileManager.default.fileExists(atPath: context.root.appendingPathComponent("Config/local-v1/HEAD.json").path) {
                    do { try await repository.bootstrapLegacy(into: context) } catch { message = error.localizedDescription }
                }
                await librarySelectionChanged()
            }
            historyFolderName = TerminalHistoryStore.selectedFolderName
            historyRefreshID = UUID()
            refreshHistory()
        } catch { message = error.localizedDescription }
    }

    private static var logDeviceID: UUID {
        let defaults = UserDefaults.standard
        let id = defaults.string(forKey: "NarrasonLocal.runLogs.deviceID").flatMap(UUID.init(uuidString:)) ?? UUID()
        defaults.set(id.uuidString, forKey: "NarrasonLocal.runLogs.deviceID"); return id
    }
    private func canChangeLibrary() -> Bool {
        guard !developerDirty, !developerBusy, !readers.isBusy else {
            message = "请先保存或放弃全局设置草稿，并等待当前人物操作结束，再切换资料库。"; return false
        }
        return true
    }
    func adoptExistingLibrary() {
        guard canChangeLibrary() else { return }
        Task {
            do {
                let root = try LibrarySelection.legacyRoot()
                let context = try await Task.detached(priority: .utility) {
                    let access = root.startAccessingSecurityScopedResource()
                    defer { if access { root.stopAccessingSecurityScopedResource() } }
                    let inventory = try LibraryInventory.scan(root: root)
                    let reports = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Narrason/LibraryMigrations")
                    return try LibraryAdoption.adopt(root: root, inventory: inventory, reportDirectory: reports)
                }.value
                try await repository.bootstrapLegacy(into: context)
                try LibrarySelection.select(context)
                await librarySelectionChanged()
            } catch { message = error.localizedDescription }
        }
    }
    func librarySelectionChanged() async {
        libraryID = LibrarySelection.selectedID
        configuration = nil; configurationReady = false; historyEntries = []
        historyFolderName = TerminalHistoryStore.selectedFolderName
        await readers.connect(to: LibrarySelection.editorURL)
        configurationReady = await repository.hasConfiguration()
        await refreshPresentationConfiguration()
        historyRefreshID = UUID(); refreshHistory(); LocalRunLogSync.shared.refresh()
    }

    func refreshHistory() {
        let store = TerminalHistoryStore()
        let libraryID = LibrarySelection.selectedID
        Task {
            do {
                let entries = try await Task.detached(priority: .utility) { try store.retryPendingRecordings(); return try store.entries() }.value
                guard libraryID == LibrarySelection.selectedID else { return }
                historyEntries = entries
            } catch { narrationStatus = "历史读取失败：" + error.localizedDescription }
        }
    }

    func replayHistory(_ entry: TerminalHistoryEntry) {
        if playbackStore?.context?.id == LibrarySelection.selectedID, selectedHistory?.id == entry.id, player.isLoaded { player.togglePlayback(); return }
        stopNarration()
        do {
            let store = TerminalHistoryStore()
            try player.load(data: store.wavData(for: entry))
            playbackStore = store; playbackConfiguration = configuration; pendingFavorite = entry.isFavorite
            selectedHistory = entry
            narrationStatus = "正在播放历史录音。"
        } catch { narrationStatus = "历史播放失败：" + error.localizedDescription }
    }

    func toggleHistoryPlayback() {
        presentPlayer?()
        guard player.isLoaded else {
            narrationError = "尚无可播放的录音，请点击播放按钮朗读剪贴板。"
            return
        }
        player.togglePlayback()
    }

    func stopNarration() { runID = UUID(); request?.cancel(); isRequestRunning = false; player.stop() }

    func waitForNarrationToStop() async { await request?.value }

    func saveForLaterFromControl(_ input: String) throws {
        let entry = try TerminalHistoryStore(context: LibrarySelection.current()).saveForLater(input)
        savedForLaterID = entry.id
        section = .library
        historyRefreshID = UUID()
    }

    func narrateClipboard() { narrateClipboard(presentApplication: true) }

    func narrateClipboard(presentApplication: Bool) {
        section = .library
        if presentApplication { presentLibrary?() }
        guard !isRequestRunning else { request?.cancel(); player.stop(); return }
        guard let input = NSPasteboard.general.string(forType: .string),
              !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            narrationStatus = "剪贴板中没有可朗读的文字，请先复制文字。"
            narrationError = narrationStatus
            return
        }
        narrateText(input)
    }

    func narrateText(_ input: String) {
        guard !isRequestRunning else { return }
        section = .library
        player.stop()
        completedHistoryID = nil
        pendingFavorite = false
        narrationError = nil
        narrationStatus = "正在准备本地讲述…"
        isRequestRunning = true
        let currentRun = UUID(); runID = currentRun
        request = Task {
            defer { if runID == currentRun { isRequestRunning = false; request = nil }; LocalRunLogSync.shared.refresh() }
            var recording = TerminalHistoryRecording()
            let started = Date(), logID = UUID()
            let speech = TerminalSpeechRequest(input: input, voice: "auto", oralizationRatio: nil, speed: nil, terminalId: NarrasonTerminalContract.macOSTerminalID)
            var snapshot: TerminalReaderConfiguration?
            var requestContext: LibraryContext?
            do {
                let context = try LibrarySelection.current(); requestContext = context
                let history = TerminalHistoryStore(context: context)
                let configData = try await repository.exportConfiguration()
                let config = try TerminalReaderConfiguration(responseData: configData); snapshot = config
                guard config.libraryID == context.id else { throw TerminalReaderError("资料库已切换，请重试。") }
                let terminalConfig = try JSONDecoder().decode(TerminalConfiguration.self, from: JSONEncoder().encode(config.value))
                playbackStore = history; playbackConfiguration = terminalConfig
                if LibrarySelection.selectedID == context.id { configuration = terminalConfig; configurationReady = true }
                let credentials = credentials
                let keys = try await Task.detached {
                    try NativeEngineCredentials(payAsYouGo: credentials.read(.payAsYouGo, interactive: true) ?? "", tokenPlan: credentials.read(.tokenPlan, interactive: true) ?? "")
                }.value
                try Task.checkCancellation()
                guard runID == currentRun else { throw CancellationError() }
                try context.validate()
                selectedHistory = nil
                liveCounts = "\(input.utf16.count) → — 字"
                let result = try await NativeNarrationEngine().synthesize(request: speech, configuration: config, credentials: keys,
                    onAccepted: { [self] rate in
                        guard runID == currentRun else { throw CancellationError() }
                        recording = TerminalHistoryRecording(store: history); recording.sampleRate = rate
                        try player.beginPCMStream(sampleRate: rate)
                    }, onAudio: { [self] data in
                        guard runID == currentRun else { throw CancellationError() }
                        try player.appendPCM(data); recording.append(data); narrationStatus = "正在播放"
                    }, onScript: { [self] script in
                        guard runID == currentRun else { return }; recording.script = script
                        liveCounts = "\(input.utf16.count) → \(script.utf16.count) 字"
                    }, onIdentity: { [self] identity in
                        guard runID == currentRun else { return }; liveIdentity = identity
                    }, onTitle: { [self] title in
                        guard runID == currentRun else { return }; liveTitle = title; recording.title = title
                    }, onProgress: { [self] progress in
                        guard runID == currentRun, !player.isPlaying else { return }
                        narrationStatus = ["preparing": "正在准备", "oralizing": "正在改写口播稿", "synthesizing": "正在生成语音", "downloading": "正在接收音频"][progress.stage] ?? "正在讲述"
                    })
                try Task.checkCancellation()
                guard runID == currentRun else { throw CancellationError() }
                player.finishPCMStream(); recording.script = result.script; recording.title = result.title
                completedHistoryID = recording.id
                let error = recording.finish(request: speech, statistics: result.statistics, resolvedPersonaID: result.personaID, effectiveSpeed: result.speed, effectiveCompression: result.compression, isFavorite: pendingFavorite)
                narrationStatus = error.map { "音频已生成，历史保存失败：" + $0 } ?? "生成完成，正在播放"
                let log = NativeNarrationLog.record(id: logID, started: started, source: "Mac", request: speech, configuration: config, result: result)
                try? LibraryRunLogs(context: context, deviceID: Self.logDeviceID).append(log)
                refreshHistory()
            } catch {
                if runID == currentRun {
                    player.stop(); narrationStatus = Task.isCancelled ? "已取消讲述。" : error.localizedDescription
                    if !Task.isCancelled { narrationError = error.localizedDescription }
                }
                if let snapshot {
                    let log = NativeNarrationLog.record(id: logID, started: started, source: "Mac", request: speech, configuration: snapshot, failure: Task.isCancelled ? CancellationError() : error)
                        if let context = requestContext { try? LibraryRunLogs(context: context, deviceID: Self.logDeviceID).append(log) }
                }
            }
        }
    }
}
