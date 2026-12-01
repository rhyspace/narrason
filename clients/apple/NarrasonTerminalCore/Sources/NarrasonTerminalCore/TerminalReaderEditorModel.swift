import Combine
import Foundation

/// Shared editor state: drafts, ordering, service operations and audition survive page switches.
@MainActor
public final class TerminalReaderEditorModel: ObservableObject {
    @Published public private(set) var draft: TerminalReaderConfiguration? { didSet { rememberDraft() } }
    @Published public private(set) var baseline: TerminalReaderConfiguration? { didSet { rememberDraft() } }
    @Published public var selection: Int? = 0 { didSet { rememberDraft() } }
    @Published public private(set) var operation: String?
    @Published public private(set) var cloudVoiceDeletion = TerminalCloudVoiceDeletion()
    @Published public var error: String?
    @Published public private(set) var message: String?
    @Published public private(set) var previewKey: String?
    @Published public private(set) var previewTitle = ""
    public let previewPlayer = TerminalReaderPreviewPlayer()
    private var service: any TerminalReaderConfigurationService
    private let serviceFactory: @Sendable (URL) -> any TerminalReaderConfigurationService
    private var auditionRevision = 0
    private var serviceURL: URL
    private var savedDrafts: [URL: (TerminalReaderConfiguration, TerminalReaderConfiguration, Int?)] = [:]
    private let onSaved: () -> Void
    private let session: URLSession
    private let cacheRoot: URL?
    private var applyingSnapshot = false
    private var isRefreshingFiles = false
    private var resources: TerminalReaderResourceStore
    private var resourceLibraryPath: String
    private func rememberDraft() {
        guard !applyingSnapshot else { return }
        resources.rememberDraft(draft, baseline: baseline, selection: selection)
    }
    private func restoreLocal() {
        applyingSnapshot = true
        defer { applyingSnapshot = false }
        if let saved = resources.cachedDraft() {
            baseline = TerminalReaderConfiguration(value: saved.baseline)
            draft = TerminalReaderConfiguration(value: saved.value)
            baseline?.libraryID = saved.libraryID; draft?.libraryID = saved.libraryID
            selection = saved.selection
        } else if let cached = resources.cachedConfiguration() {
            draft = cached; baseline = cached
            selection = cached.readers.isEmpty ? nil : 0
        }
    }

    public init(serviceURL: URL, session: URLSession = .shared, cacheRoot: URL? = nil,
                serviceFactory: (@Sendable (URL) -> any TerminalReaderConfigurationService)? = nil,
                onSaved: @escaping () -> Void) {
        self.serviceURL = serviceURL
        self.session = session
        self.cacheRoot = cacheRoot
        resources = TerminalReaderResourceStore(serviceURL: serviceURL, cacheRoot: cacheRoot)
        resourceLibraryPath = TerminalHistoryStore().cacheNamespace
        let factory = serviceFactory ?? { TerminalReaderService(serviceURL: $0, session: session, cacheRoot: cacheRoot) }
        self.serviceFactory = factory
        service = factory(serviceURL)
        self.onSaved = onSaved
        restoreLocal()
    }
    public var readers: [TerminalEditableReader] { draft?.readers ?? [] }
    public var reader: TerminalEditableReader? {
        guard let selection, readers.indices.contains(selection) else { return nil }
        return readers[selection]
    }
    public var isDirty: Bool { draft != baseline }
    public var isBusy: Bool { operation != nil }

    public func connect(to url: URL) async {
        while isBusy {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
        guard !Task.isCancelled else { return }
        if url != serviceURL {
            if let draft, let baseline, isDirty { savedDrafts[serviceURL] = (draft, baseline, selection) }
            previewPlayer.stop()
            previewKey = nil
            applyingSnapshot = true
            serviceURL = url
            resources = TerminalReaderResourceStore(serviceURL: url, cacheRoot: cacheRoot)
            resourceLibraryPath = TerminalHistoryStore().cacheNamespace
            service = serviceFactory(url)
            if let saved = savedDrafts.removeValue(forKey: url) {
                draft = saved.0; baseline = saved.1; selection = saved.2
                cloudVoiceDeletion = saved.0.cloudVoiceDeletion
                applyingSnapshot = false
                return
            }
            draft = nil; baseline = nil
            cloudVoiceDeletion = TerminalCloudVoiceDeletion()
            applyingSnapshot = false
            restoreLocal()
        }
        if !isDirty { await refreshFromFiles() }
    }
    public func refreshFromFiles() async {
        guard !isBusy, !isDirty, !isRefreshingFiles else { return }
        let currentPath = TerminalHistoryStore().cacheNamespace
        if resourceLibraryPath != currentPath {
            applyingSnapshot = true
            draft = nil; baseline = nil
            resources = TerminalReaderResourceStore(serviceURL: serviceURL, cacheRoot: cacheRoot)
            resourceLibraryPath = currentPath
            service = serviceFactory(serviceURL)
            applyingSnapshot = false
            restoreLocal()
            if isDirty { return }
        }
        isRefreshingFiles = true
        defer { isRefreshingFiles = false }
        let requestedURL = serviceURL
        do {
            let configuration = try await service.availableConfiguration()
            guard requestedURL == serviceURL, currentPath == TerminalHistoryStore().cacheNamespace,
                  !isBusy, !isDirty else { return }
            if let latest = baseline?.catalogUpdatedAt, (configuration.catalogUpdatedAt ?? "") < latest { return }
            if baseline?.readers != configuration.readers || baseline?.value["previewRevision"] != configuration.value["previewRevision"] {
                stopPreview()
            }
            if baseline?.value != configuration.value { accept(configuration, remember: false) }
        } catch { if draft == nil { self.error = error.localizedDescription } }
    }
    public func reload() async {
        guard !isBusy else { return }
        operation = "正在载入朗读者"
        defer { operation = nil }
        do {
            accept(try await service.configuration())
            message = nil
        } catch { self.error = error.localizedDescription }
    }
    private func accept(_ configuration: TerminalReaderConfiguration, remember: Bool = true) {
        applyingSnapshot = true
        defer { applyingSnapshot = false; rememberDraft() }
        if remember { resources.remember(configuration) }
        let selectedID = reader?.id
        draft = configuration
        draft?.placeDefaultReaderFirst()
        baseline = configuration
        cloudVoiceDeletion = configuration.cloudVoiceDeletion
        selection = readers.firstIndex { $0.id == selectedID } ?? (readers.isEmpty ? nil : 0)
        onSaved()
    }
    public func update(_ change: (inout TerminalEditableReader) -> Void) {
        guard !isBusy, var draft, let selection, draft.readers.indices.contains(selection) else { return }
        stopPreview()
        var entries = draft.readers
        let previousID = entries[selection].id
        change(&entries[selection])
        entries[selection].touch()
        if draft.defaultReaderID == previousID { draft.defaultReaderID = entries[selection].id }
        draft.readers = entries
        self.draft = draft
        message = nil
    }
    public func updateSound(_ id: String, _ change: (inout TerminalReaderSound) -> Void) {
        update { reader in
            var sounds = reader.sounds
            guard let index = sounds.firstIndex(where: { $0.id == id }) else { return }
            change(&sounds[index])
            reader.sounds = sounds
        }
    }
    public func moveReaders(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        guard !isBusy, var draft else { return }
        let selectedID = reader?.id
        draft.moveReaders(fromOffsets: offsets, toOffset: destination)
        self.draft = draft
        selection = draft.readers.firstIndex { $0.id == selectedID }
        message = nil
    }
    public func addReader() {
        guard !isBusy, let reader, var draft else { return }
        var readers = draft.readers
        var copy = reader.copyAsNewReader()
        var name = "新朗读者", suffix = 2
        while readers.contains(where: { $0.orderedNames.contains(name) }) { name = "新朗读者 \(suffix)"; suffix += 1 }
        copy.setText(.name, name)
        readers.append(copy)
        draft.readers = readers
        self.draft = draft
        selection = readers.count - 1
    }
    public func deleteReader() {
        guard !isBusy, var draft, let selection, draft.readers.indices.contains(selection), draft.readers.count > 1 else { return }
        var readers = draft.readers
        readers.remove(at: selection)
        draft.defaultReaderID = readers[0].id
        draft.readers = readers
        self.draft = draft
        self.selection = min(selection, readers.count - 1)
        previewPlayer.stop(); previewKey = nil
    }
    public func addName(_ text: String) -> Bool {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        guard name.utf16.count <= 40, !name.contains("【"), !name.contains("】"), (reader?.orderedNames.count ?? 0) < 25,
              !readers.contains(where: { $0.orderedNames.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) }) else {
            error = "名称最多 40 字，不能包含【】，须全局唯一；每位朗读者最多 25 个。"
            return false
        }
        update { $0.orderedNames.append(name) }
        return true
    }
    public func addTag(_ text: String) -> Bool {
        let tag = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tag.isEmpty else { return false }
        guard tag.count <= 40, !["auto", "自动"].contains(tag.lowercased()), reader?.tags.count ?? 0 < 24,
              !readers.contains(where: { $0.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) }) else {
            error = "标签最多 40 字，须全局唯一，且不能是“自动”；每位朗读者最多 24 个。"
            return false
        }
        update { $0.tags.append(tag) }
        return true
    }
    public func addSound() {
        update { reader in
            var sounds = reader.sounds
            sounds.append(.new(index: sounds.count + 1))
            reader.sounds = sounds
        }
    }
    public func deleteSound(_ id: String) {
        guard (reader?.sounds.count ?? 0) > 1 else { return }
        update { reader in
            reader.sounds = reader.sounds.filter { $0.id != id }
            if reader.activeSoundID == id { reader.activeSoundID = reader.sounds[0].id }
        }
        if previewKey?.contains(id) == true { previewPlayer.stop(); previewKey = nil }
    }
    public func randomizePrompt(_ id: String) {
        if previewKey?.contains(id) == true { previewPlayer.stop(); previewKey = nil }
        updateSound(id) { sound in
            sound.previewPrompt = TerminalReaderSound.prompts.filter { $0 != sound.previewPrompt }.randomElement() ?? TerminalReaderSound.prompts[0]
        }
    }
    @discardableResult
    public func save() async -> Bool {
        guard !isBusy else { return false }
        operation = "正在保存"
        defer { operation = nil }
        do { try await persist(); message = "朗读者已保存"; return true }
        catch { self.error = error.localizedDescription; return false }
    }
    private func persist() async throws {
        guard let draft, let baseline else { throw TerminalReaderError("请先连接服务。") }
        if draft != baseline {
            accept(try await service.save(draft, baseline: baseline))
            if cloudVoiceDeletion.pendingCount > 0 { throw TerminalReaderError(cloudVoiceDeletion.message) }
        }
    }
    public func retryCloudVoiceDeletion() async {
        guard !isBusy else { return }
        operation = "正在重试百炼音色删除"
        defer { operation = nil }
        do {
            cloudVoiceDeletion = try await service.retryCloudVoiceDeletion()
            if cloudVoiceDeletion.pendingCount > 0 { throw TerminalReaderError(cloudVoiceDeletion.message) }
            message = "待删百炼音色已全部删除"
        } catch { self.error = error.localizedDescription }
    }
    private func perform(_ title: String, action: () async throws -> Void) async {
        guard !isBusy else { return }
        operation = title
        message = nil
        defer { operation = nil }
        do { try await action() }
        catch { self.error = error.localizedDescription }
    }

    public func setAvatarJPEG(_ data: Data) throws {
        let avatar = "data:image/jpeg;base64," + data.base64EncodedString()
        guard avatar.count <= NarrasonTerminalContract.avatarMaxCharacters else { throw TerminalReaderError("图片过于复杂，请使用较小的图片。") }
        update { $0.setText(.avatar, avatar) }
    }
    public func uploadMaster(_ url: URL, soundID: String) async {
        await perform("正在上传模板录音") {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let values = try url.resourceValues(forKeys: [.fileSizeKey])
            guard (values.fileSize ?? 0) <= 20 * 1024 * 1024 else { throw TerminalReaderError("模板录音不能超过 20 MB。") }
            let data = try await Task.detached { try Data(contentsOf: url) }.value
            try await persist()
            guard let reader else { return }
            guard let mime = ["wav": "audio/wav", "mp3": "audio/mpeg", "m4a": "audio/mp4"][url.pathExtension.lowercased()] else { throw TerminalReaderError("模板录音仅支持 WAV、MP3 或 M4A。") }
            accept(try await service.upload(readerID: reader.id, soundID: soundID, name: url.lastPathComponent, mimeType: mime, data: data))
            message = "模板录音已上传"
        }
    }
    public func clone(_ soundID: String, model: TerminalReaderVoiceModel) async {
        await perform("正在复刻 \(model.title) 声音") {
            try await persist()
            guard let reader, let sound = reader.sounds.first(where: { $0.id == soundID }), sound.hasMaster else { throw TerminalReaderError("请先上传模板录音。") }
            previewPlayer.stop(); previewKey = nil
            accept(try await service.clone(readerID: reader.id, soundID: soundID, model: model, normalizeVolume: sound.normalizeVolume))
            message = "\(model.title) 复刻完成，可以试听"
        }
    }
    public func playMaster(_ soundID: String) async {
        let revision = auditionRevision
        let key = "master:\(reader?.id ?? ""):\(soundID)"
        if previewKey == key, previewPlayer.isLoaded { previewPlayer.togglePlayback(); return }
        await perform("正在读取模板录音") {
            guard let reader, let sound = reader.sounds.first(where: { $0.id == soundID }) else { return }
            let resources = resources
            let reference = sound.value["masterFile"].string
            let local = await Task.detached(priority: .utility) { try? resources.asset(reference) }.value
            let data: Data
            if let local { data = local }
            else {
                try await persist()
                data = try await service.master(readerID: reader.id, soundID: soundID)
                if reference.hasPrefix("Avatars/") { resources.rememberAsset(data, reference: reference) }
            }
            guard revision == auditionRevision else { return }
            try play(data, key: key, title: "模板 · " + sound.name)
        }
    }
    public func previewSound(_ soundID: String, model: TerminalReaderVoiceModel) async {
        let revision = auditionRevision
        let key = "\(reader?.id ?? ""):\(soundID):\(model.rawValue)"
        if previewKey == key, previewPlayer.isLoaded { previewPlayer.togglePlayback(); return }
        await perform("正在生成 \(model.title) 试听") {
            guard let reader, let sound = reader.sounds.first(where: { $0.id == soundID }) else { return }
            let cacheKey = try resources.auditionKey(reader: reader, sound: sound, model: model.rawValue, executionRevision: baseline?.value["previewRevision"].string ?? "")
            let data: Data
            let resources = resources
            let cached = await Task.detached(priority: .utility) { resources.audition(cacheKey, readerID: reader.id) }.value
            if let cached { data = cached }
            else {
                try await persist()
                data = try await service.preview(readerID: reader.id, soundID: soundID, model: model, text: sound.previewPrompt)
                await Task.detached(priority: .utility) { resources.rememberAudition(data, key: cacheKey, readerID: reader.id) }.value
            }
            guard revision == auditionRevision else { return }
            try play(data, key: key, title: "\(sound.name) · \(model.title)")
        }
    }
    public func previewReader() async {
        let revision = auditionRevision
        await perform("正在生成完整人物预览") {
            guard let reader else { return }
            let cacheKey = try resources.auditionKey(reader: reader, sound: nil, model: "narrason-auto", executionRevision: baseline?.value["previewRevision"].string ?? "")
            let data: Data
            let resources = resources
            let cached = await Task.detached(priority: .utility) { resources.audition(cacheKey, readerID: reader.id) }.value
            if let cached { data = cached }
            else {
                try await persist()
                data = try await service.previewReader(reader.id)
                await Task.detached(priority: .utility) { resources.rememberAudition(data, key: cacheKey, readerID: reader.id) }.value
            }
            guard revision == auditionRevision else { return }
            try play(data, key: "reader:" + reader.id, title: reader.name + " · 完整预览")
        }
    }
    private func play(_ data: Data, key: String, title: String) throws {
        previewPlayer.stop()
        try previewPlayer.load(data: data)
        previewKey = key; previewTitle = title
    }
    public func stopPreview() { auditionRevision += 1; previewPlayer.stop(); previewKey = nil }
    public func discardChanges() { draft = baseline; draft?.placeDefaultReaderFirst() }
}
