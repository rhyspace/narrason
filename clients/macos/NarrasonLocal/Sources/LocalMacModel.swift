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
    @Published var serverAddress: String
    @Published private(set) var connecting = false
    @Published private(set) var clientInstalled: Bool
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
        serverAddress = defaults.string(forKey: "Narrason.serverAddress") ?? "http://127.0.0.1:17831"
        clientInstalled = defaults.object(forKey: "Narrason.clientInstalled") as? Bool ?? true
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
        do {
            if !(await repository.hasConfiguration()), let url = Bundle.main.url(forResource: "ServerBaseline", withExtension: "json") {
                try await repository.importBaseline(Data(contentsOf: url))
            }
            configurationReady = await repository.hasConfiguration()
            if configurationReady, !readers.isDirty { await readers.reload() }
        } catch { message = error.localizedDescription }
    }

    func saveAndConnect() async {
        guard let url = Self.validAddress(serverAddress) else { message = "请输入有效的 HTTP 或 HTTPS 服务地址。"; return }
        serverAddress = url.absoluteString
        UserDefaults.standard.set(serverAddress, forKey: "Narrason.serverAddress")
        connecting = true
        defer { connecting = false }
        do {
            let health = try await NarrasonTerminalClient(serviceURL: url).health()
            message = health.configured ? "地址已保存，服务器连接正常；本地配置副本保持不变。" : "地址已保存，服务器可连接但尚未配置完成。"
        } catch { message = "地址已保存，但连接失败：" + error.localizedDescription }
    }

    static func validAddress(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(url.scheme ?? ""), url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }
        return url
    }

    func captureServerBaseline() async {
        guard !configurationReady else { message = "已保存服务器基线；不会用旧配置覆盖本地修改。"; return }
        guard let base = Self.validAddress(serverAddress) else { message = "服务地址无效。"; return }
        do {
            let url = base.appendingPathComponent("api/config")
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            // The repository rejects any credential-bearing response before writing.
            try await repository.importBaseline(data)
            configurationReady = true
            await readers.reload()
            message = "服务器配置已保存为独立副本；原服务器未修改。"
        } catch { message = "保存基线失败：" + error.localizedDescription }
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

    func openWebSettings() {
        guard let url = Self.validAddress(serverAddress) else { message = "服务地址无效。"; return }
        NSWorkspace.shared.open(url)
    }

    func setClientEnabled(_ enabled: Bool) {
        guard !enabled || clientInstalled else { return }
        clientEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "Narrason.clientEnabled")
        if enabled { installMonitor() }
        else { finishRecording(); monitor = nil; request?.cancel(); readers.stopPreview() }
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
        serverAddress = "http://127.0.0.1:17831"
        startShortcut = .defaultStartNarration; playbackShortcut = .defaultTogglePlayback
        message = "本 App 客户端已卸载，连接和快捷键设置已清除；配置副本与资料库保留。"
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
