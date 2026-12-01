import Foundation
import NarrasonLibraryCore
import CryptoKit
import Combine
import NarrasonTerminalCore
import NarrasonLocalSettings
import NarrasonEngineCore

@MainActor final class LocalIOSConfiguration: ObservableObject {
    static let shared = LocalIOSConfiguration()
    @Published private(set) var snapshot: TerminalReaderConfiguration?
    @Published private(set) var status = "请选择 Mac 共用的 iCloud Drive / Narrason 文件夹。"
    @Published private(set) var refreshing = false
    @Published var credentialStatus = ""
    @Published var paygPresent = false
    @Published var tokenPresent = false
    private(set) var context: LibraryContext?
    init() { loadSelectedCache(); refreshKeyStatus() }
    private func loadSelectedCache() {
        snapshot = nil; context = nil
        guard let context = try? LibrarySelection.current() else { return }
        self.context = context
        let cache = context.localDirectory("Configuration").appendingPathComponent("last-good.json")
        if let data = try? Data(contentsOf: cache), let config = try? SharedConfigurationStore.validated(data), config.libraryID == context.id {
            snapshot = config; status = "使用此资料库已缓存配置 · " + String((config.revision ?? "").prefix(8))
        }
    }
    func refresh() async {
        if snapshot?.libraryID != LibrarySelection.selectedID { loadSelectedCache() }
        guard !refreshing else { return }
        let expectedID = LibrarySelection.selectedID
        refreshing = true
        defer {
            refreshing = false
            if expectedID != LibrarySelection.selectedID { Task { await refresh() } }
        }
        await LocalRunLogStore.shared.flush()
        do {
            let context = try LibrarySelection.current()
            let data = try await Task.detached(priority: .utility) { try SharedConfigurationStore(context: context).read() }.value
            let parsed = try SharedConfigurationStore.validated(data)
            guard LibrarySelection.selectedID == context.id, parsed.libraryID == context.id else { return }
            let cache = context.localDirectory("Configuration").appendingPathComponent("last-good.json")
            try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: cache, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            self.context = context; snapshot = parsed
            status = "已读取资料库配置 · " + String((parsed.revision ?? "").prefix(8))
        } catch {
            if snapshot?.libraryID != LibrarySelection.selectedID { snapshot = nil; context = nil }
            status = snapshot == nil ? "配置尚不可用：" + error.localizedDescription : "使用此库上次可用配置；本次同步未完成。"
        }
    }
    func saveKey(_ value: String, profile: LocalCredentialStore.Profile) {
        do { try LocalCredentialStore().save(value, profile: profile); credentialStatus = "已保存在本设备。"; refreshKeyStatus() }
        catch { credentialStatus = error.localizedDescription }
    }
    func refreshKeyStatus() {
        paygPresent = (try? LocalCredentialStore().contains(.payAsYouGo)) == true
        tokenPresent = (try? LocalCredentialStore().contains(.tokenPlan)) == true
    }
    func credentials() throws -> NativeEngineCredentials {
        let store = LocalCredentialStore()
        return try .init(payAsYouGo: store.read(.payAsYouGo) ?? "", tokenPlan: store.read(.tokenPlan) ?? "")
    }
    func resolveWeb(_ url: URL) async throws -> String {
        await refresh()
        guard let snapshot else { throw TerminalReaderError("尚未取得 Mac 配置。") }
        return try await NativeNarrationEngine().extractWeb(url: url, configuration: snapshot, credentials: credentials())
    }
}

@MainActor struct NativeLocalClient {
    let snapshot: TerminalReaderConfiguration
    let context: LibraryContext
    struct Completion {
        let historyID: UUID
        let historySaveError: String?
        let textStats: TerminalTextStatistics?
        let displayTitle: String?
        let personaID: String?
        let effectiveSpeed: Double?
        let effectiveCompression: Double?
    }
    func synthesizeStreaming(request: TerminalSpeechRequest, cancellation: TerminalCancellation,
        onAccepted: @escaping @MainActor (Int) throws -> Void, onProgress: @escaping @MainActor (TerminalProgress) -> Void,
        onScript: @escaping @MainActor (String) -> Void, onAudio: @escaping @MainActor (Data) throws -> Void,
        onTitle: @escaping @MainActor (String) -> Void, onIdentity: @escaping @MainActor (TerminalPlayerIdentity) -> Void,
        isFavorite: @escaping @MainActor () -> Bool) async throws -> Completion {
        try context.validate()
        let requestID = UUID().uuidString
        let started = Date()
        let history = TerminalHistoryStore(context: context)
        var recording = TerminalHistoryRecording(store: history)
        func log(status: String, result: NativeNarrationResult? = nil, failure: Error? = nil) async {
            await LocalRunLogStore.shared.append(NativeNarrationLog.record(id: UUID(uuidString: requestID)!, started: started,
                source: "iOS", request: request, configuration: snapshot, result: result, failure: status == "cancelled" ? CancellationError() : failure), context: context)
        }
        do {
            let result = try await NativeNarrationEngine().synthesize(request: request, configuration: snapshot,
                credentials: LocalIOSConfiguration.shared.credentials(), onAccepted: { rate in
                    // A permitted pre-audio billing retry gets a fresh staging package.
                    recording = TerminalHistoryRecording(store: history); recording.sampleRate = rate
                    try onAccepted(rate)
                }, onAudio: { data in
                    try Task.checkCancellation()
                    try onAudio(data); recording.append(data)
                }, onScript: onScript, onIdentity: onIdentity, onTitle: onTitle, onProgress: onProgress)
            try Task.checkCancellation()
            recording.script = result.script; recording.title = result.title
            onTitle(result.title)
            let error = recording.finish(request: request, statistics: result.statistics, resolvedPersonaID: result.personaID,
                effectiveSpeed: result.speed, effectiveCompression: result.compression, isFavorite: isFavorite())
            await log(status: "succeeded", result: result)
            return Completion(historyID: recording.id, historySaveError: error, textStats: result.statistics, displayTitle: result.title,
                              personaID: result.personaID, effectiveSpeed: result.speed, effectiveCompression: result.compression)
        } catch {
            await log(status: error is CancellationError || Task.isCancelled ? "cancelled" : "failed", failure: error)
            throw error
        }
    }
}
