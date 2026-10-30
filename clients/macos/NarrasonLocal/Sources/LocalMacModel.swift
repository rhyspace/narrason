import AppKit
import NarrasonEngineCore
import NarrasonLocalSettings
import NarrasonTerminalCore
import UniformTypeIdentifiers

@MainActor
final class LocalMacModel: ObservableObject {
    @Published var section: TerminalApplicationSection = .settings
    @Published var message: String?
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
        do {
            apiKeyConfigured = try credentials.contains(.payAsYouGo)
            tokenPlanKeyConfigured = try credentials.contains(.tokenPlan)
            credentialMessage = nil
        } catch { credentialMessage = error.localizedDescription }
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
        else { finishRecording(); monitor = nil; request?.cancel(); readers.stopPreview() }
    }

    private func installMonitor() {
        monitor = GlobalShortcutMonitor(startNarrationShortcut: startShortcut, togglePlaybackShortcut: playbackShortcut,
            onStartNarration: { [weak self] in Task { @MainActor in self?.checkEngine() } },
            onTogglePlayback: { [weak self] in Task { @MainActor in self?.readers.previewPlayer.togglePlayback() } },
            onShortcutCaptured: { [weak self] shortcut in Task { @MainActor in self?.setShortcut(shortcut) } },
            onRecordingCancelled: { [weak self] in Task { @MainActor in self?.finishRecording() } },
            onInvalidShortcut: { [weak self] in Task { @MainActor in self?.message = "请至少使用一个修饰键。" } })
        if monitor?.update(startNarrationShortcut: startShortcut, togglePlaybackShortcut: playbackShortcut) == false {
            message = "快捷键已被系统或其他 App 占用，请换一个组合键。"
        }
    }
    func beginRecording(_ action: ShortcutAction) { recording = action; monitor?.beginRecording() }
    func finishRecording() { recording = nil; monitor?.finishRecording() }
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
        message = "快捷键已保存。"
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
        } catch { message = error.localizedDescription }
    }

    func checkEngine() {
        request?.cancel()
        request = Task {
            let snapshot = NarrationRequestSnapshot(libraryID: UUID(), configuration: .init(
                revision: "settings-stage", defaultPersonaID: "fixture", personaCandidates: [],
                textModelID: "unconfigured", speechModelID: "unconfigured", routing: .payAsYouGo, credentials: []),
                input: "本地引擎检查。")
            for await event in await backend.events(for: snapshot) {
                guard !Task.isCancelled else { await backend.cancel(requestID: snapshot.requestID); return }
                if case .error(let error) = event.payload { message = error.message }
            }
        }
    }
}
