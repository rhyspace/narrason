import AppKit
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
    var presentLibrary: (() -> Void)?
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
    var playerIsFavorite: Bool { historyEntries.first { $0.id == selectedHistoryID }?.isFavorite ?? pendingFavorite }
    func togglePlayback() { player.togglePlayback() }
    func stopPlayback() { stopNarration() }
    func togglePlayerFavorite() { if let entry = historyEntries.first(where: { $0.id == selectedHistoryID }) { toggleFavorite(entry) } else if isGenerating { pendingFavorite.toggle() } }
    func toggleFavorite(_ entry: TerminalHistoryEntry) {
        do { try TerminalHistoryStore().setFavorite(entry, to: !entry.isFavorite); refreshHistory() }
        catch { historyError = error.localizedDescription }
    }
    func deleteHistory(_ entry: TerminalHistoryEntry) {
        do {
            try TerminalHistoryStore().delete(entry)
            if selectedHistoryID == entry.id { stopPlayback(); selectedHistory = nil; completedHistoryID = nil }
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
    private let engine = BundledNarrationEngine()
    private var monitor: GlobalShortcutMonitor?
    private var recordingMonitor: Any?
    private var request: Task<Void, Never>?
    var lifecycle: ((AppLifecycle.Intent) -> Void)?

    init() {
        let defaults = UserDefaults.standard
        // A separately installed app must not take the production app's hotkeys on first launch.
        clientEnabled = defaults.object(forKey: "Narrason.clientEnabled") as? Bool ?? false
        startShortcut = Self.shortcut("startNarration") ?? .defaultStartNarration
        playbackShortcut = Self.shortcut("togglePlayback") ?? .defaultTogglePlayback
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NarrasonLocal/Settings", isDirectory: true)
        let repository = LocalConfigurationRepository(directory: root)
        self.repository = repository
        let voiceService = LocalVoiceService(repository: repository)
        readers = TerminalReaderEditorModel(serviceURL: URL(string: "https://local-settings.invalid")!,
            cacheRoot: root.appendingPathComponent("EditorCache"), serviceFactory: { _ in voiceService }, onSaved: {})
        if clientEnabled { installMonitor() }
    }

    func start() async {
        refreshHistory()
        refreshCredentialStatus()
        do {
            if !(await repository.hasConfiguration()), let url = Bundle.main.url(forResource: "ServerBaseline", withExtension: "json") {
                try await repository.importBaseline(Data(contentsOf: url))
            }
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
            let root = try LocalSharedFolder.selected()
            let revision = try await Task.detached { try SharedConfigurationStore(root: root).publish(data) }.value
            configurationSyncStatus = "已发布 iCloud 配置 · " + String(revision.prefix(8))
        } catch { configurationSyncStatus = "配置未发布：" + error.localizedDescription }
        } while publishAgain
    }

    func refreshPresentationConfiguration() async {
        await publishSharedConfiguration()
        do {
            let data = try await repository.exportConfiguration()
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
        Task {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                try await repository.importBaseline(Data(contentsOf: url))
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
            onStartNarration: { [weak self] in Task { @MainActor in self?.narrateClipboard() } },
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
        do {
            if defaultFolder { try TerminalHistoryStore.selectDefaultICloudFolder() }
            else {
                let panel = NSOpenPanel()
                panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = false
                panel.prompt = "使用此文件夹"; panel.directoryURL = TerminalHistoryStore.historyFolderPickerStartDirectory
                guard panel.runModal() == .OK, let folder = panel.url else { return }
                try TerminalHistoryStore.selectFolder(folder)
                try TerminalHistoryStore().importLocalHistory()
            }
            Task { await publishSharedConfiguration() }
            historyFolderName = TerminalHistoryStore.selectedFolderName
            historyRefreshID = UUID()
            refreshHistory()
        } catch { message = error.localizedDescription }
    }

    func refreshHistory() {
        Task {
            do {
                let entries = try await Task.detached(priority: .utility) { try TerminalHistoryStore().entries() }.value
                historyEntries = entries
            } catch { narrationStatus = "历史读取失败：" + error.localizedDescription }
        }
    }

    func replayHistory(_ entry: TerminalHistoryEntry) {
        if selectedHistory?.id == entry.id, player.isLoaded { player.togglePlayback(); return }
        do {
            try player.load(data: TerminalHistoryStore().wavData(for: entry))
            selectedHistory = entry
            narrationStatus = "正在播放历史录音。"
        } catch { narrationStatus = "历史播放失败：" + error.localizedDescription }
    }

    func toggleHistoryPlayback() {
        guard player.isLoaded else {
            narrationStatus = "请先点击一条历史录音的播放图标。"
            section = .library; presentLibrary?(); return
        }
        player.togglePlayback()
    }

    func stopNarration() { engine.cancel(); request?.cancel(); player.stop() }

    func waitForNarrationToStop() async { await request?.value }

    func saveForLaterFromControl(_ input: String) throws {
        let entry = try TerminalHistoryStore().saveForLater(input)
        savedForLaterID = entry.id
        section = .library
        historyRefreshID = UUID()
    }

    func narrateClipboard() { narrateClipboard(presentApplication: true) }

    func narrateClipboard(presentApplication: Bool) {
        section = .library
        if presentApplication { presentLibrary?() }
        guard !isRequestRunning else { engine.cancel(); request?.cancel(); player.stop(); return }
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
        request = Task {
            defer { isRequestRunning = false; LocalRunLogSync.shared.refresh() }
            var audioStarted = false
            let recording = TerminalHistoryRecording()
            var resolvedPersona: String?
            var resolvedSpeed: Double?
            var resolvedCompression: Double?
            do {
                let configData = try await repository.exportConfiguration()
                let envelope = try JSONSerialization.jsonObject(with: configData) as! [String: Any]
                let credentials = credentials
                let keys = try await Task.detached {
                    var values: [String: String] = [:]
                    for profile in LocalCredentialStore.Profile.allCases {
                        values[profile.rawValue] = try credentials.read(profile, interactive: true) ?? ""
                    }
                    return values
                }.value
                let payload = try JSONSerialization.data(withJSONObject: ["config": envelope["config"]!, "configRevision": envelope["configRevision"] ?? NSNull(), "text": input, "keys": keys, "track": true])
                selectedHistory = nil
                liveCounts = "\(input.count) → — 字"
                try await engine.run(payload: payload) { [self] value in
                    switch value["type"] as? String {
                    case "progress": narrationStatus = ["preparing": "正在准备", "oralizing": "正在改写口播稿", "synthesizing": "正在生成语音", "downloading": "正在接收音频", "merging": "正在完成讲述"][value["stage"] as? String ?? ""] ?? "正在讲述"
                    case "identity":
                        resolvedPersona = value["persona"] as? String
                        resolvedSpeed = value["effective_speed"] as? Double
                        resolvedCompression = value["effective_compression"] as? Double
                        liveIdentity = TerminalPlayerIdentity(personaID: resolvedPersona, compression: resolvedCompression, speed: resolvedSpeed)
                        narrationStatus = "讲述者：" + (resolvedPersona ?? "自动")
                    case "script": recording.script += value["script"] as? String ?? ""; liveCounts = "\(input.count) → \(recording.script.count) 字"
                    case "title": recording.title = value["title"] as? String ?? ""; liveTitle = recording.title
                    case "audio":
                        guard let encoded = value["data"] as? String, let data = Data(base64Encoded: encoded) else { return }
                        if !audioStarted { try player.beginPCMStream(sampleRate: value["sampleRate"] as? Int ?? 24000); audioStarted = true }
                        recording.sampleRate = value["sampleRate"] as? Int ?? 24000
                        recording.append(data)
                        try player.appendPCM(data)
                        narrationStatus = "正在播放"
                    case "completed":
                        guard audioStarted else { throw TerminalReaderError("未收到音频。") }
                        player.finishPCMStream()
                        completedHistoryID = recording.id
                        liveCounts = "\(input.count) → \(recording.script.count) 字"
                        let error = recording.finish(request: TerminalSpeechRequest(input: input, voice: "auto", oralizationRatio: nil, speed: nil, terminalId: "narrason-macos-local"), statistics: nil, resolvedPersonaID: resolvedPersona, effectiveSpeed: resolvedSpeed, effectiveCompression: resolvedCompression, isFavorite: pendingFavorite)
                        narrationStatus = error.map { "音频已生成，历史保存失败：" + $0 } ?? "生成完成，正在播放"
                        refreshHistory()
                    case "error": throw TerminalReaderError(value["message"] as? String ?? "讲述失败")
                    default: break
                    }
                }
            } catch {
                player.stop()
                narrationStatus = Task.isCancelled ? "已取消讲述。" : error.localizedDescription
                if !Task.isCancelled { narrationError = error.localizedDescription }
            }
        }
    }
}
