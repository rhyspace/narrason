import AppKit
import NarrasonEngineCore
import NarrasonLocalSettings
import NarrasonTerminalCore
import UniformTypeIdentifiers

@MainActor
final class LocalMacModel: ObservableObject {
    @Published var section: TerminalApplicationSection = .library
    @Published var message: String?
    @Published var narrationStatus = "复制文字后，点击 Narrason 图标开始朗读。当前版本尚未接入新内容生成。"
    @Published var shortcutMessage: String?
    @Published private(set) var historyEntries: [TerminalHistoryEntry] = []
    @Published private(set) var selectedHistory: TerminalHistoryEntry?
    @Published private(set) var isRequestRunning = false
    let player = AudioPlayerController()
    var presentLibrary: (() -> Void)?
    @Published var configurationReady = false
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
    private let backend = LocalEngineBackend()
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
        readers = TerminalReaderEditorModel(serviceURL: URL(string: "https://local-settings.invalid")!,
            cacheRoot: root.appendingPathComponent("EditorCache"), serviceFactory: { _ in repository }, onSaved: {})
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
            if configurationReady, !readers.isDirty { await readers.reload() }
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

    func narrateClipboard() {
        section = .library
        presentLibrary?()
        guard !isRequestRunning else { return }
        guard let input = NSPasteboard.general.string(forType: .string),
              !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            narrationStatus = "剪贴板中没有可朗读的文字，请先复制文字。"; return
        }
        narrationStatus = "已收到朗读操作，正在检查本地引擎…"
        isRequestRunning = true
        request = Task {
            defer { isRequestRunning = false }
            let snapshot = NarrationRequestSnapshot(libraryID: UUID(), configuration: .init(
                revision: "settings-stage", defaultPersonaID: "fixture", personaCandidates: [],
                textModelID: "unconfigured", speechModelID: "unconfigured", routing: .payAsYouGo, credentials: []),
                input: input)
            for await event in await backend.events(for: snapshot) {
                guard !Task.isCancelled else { await backend.cancel(requestID: snapshot.requestID); return }
                if case .error(let error) = event.payload { narrationStatus = error.message }
            }
        }
    }
}
