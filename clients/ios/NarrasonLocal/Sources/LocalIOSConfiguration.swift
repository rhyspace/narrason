import Foundation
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
    private let cache: URL
    init() {
        cache = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NarrasonLocal/Configuration/last-good.json")
        if let data = try? Data(contentsOf: cache), let config = try? SharedConfigurationStore.validated(data) {
            snapshot = config; status = "使用已缓存配置 · " + String((config.revision ?? "").prefix(8))
        }
        refreshKeyStatus()
    }
    func refresh() async {
        guard !refreshing else { return }
        refreshing = true; defer { refreshing = false }
        await LocalRunLogStore.shared.flush()
        do {
            let root = try LocalSharedFolder.selected()
            let data = try await Task.detached(priority: .utility) { try SharedConfigurationStore(root: root).read() }.value
            let parsed = try SharedConfigurationStore.validated(data)
            try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: cache, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            snapshot = parsed
            status = "已读取 Mac 配置 · " + String((parsed.revision ?? "").prefix(8))
        } catch {
            status = snapshot == nil ? "配置尚不可用：" + error.localizedDescription : "使用上次可用配置；本次同步未完成。"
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
        let requestID = UUID().uuidString
        let started = Date()
        var firstAudioMS: Double?
        var recording = TerminalHistoryRecording()
        func log(status: String, result: NativeNarrationResult? = nil, failure: Error? = nil) async {
            let prompt = snapshot.value["oralization", "rules"].array.isEmpty ? snapshot.value["oralization", "prompt"].string : LocalOralizationRules.prompt(snapshot.value["oralization", "rules"].array)
            var record: TerminalConfigurationValue = .object([
                "id": .string(requestID), "status": .string(status), "source": .string("ios-local"),
                "requestedAt": .string(ISO8601DateFormatter().string(from: started)),
                "completedAt": .string(ISO8601DateFormatter().string(from: Date())),
                "configurationRevision": .string(snapshot.revision ?? ""),
                "ruleIDs": .array(snapshot.value["oralization", "rules"].array.map { $0["id"] }),
                "promptSha256": .string(SHA256.hash(data: Data(prompt.utf8)).map { String(format: "%02x", $0) }.joined()),
                "request": .object(["inputChars": .number(Double(request.input.count))]),
                "totalMs": .number(Date().timeIntervalSince(started) * 1000)
            ])
            if let firstAudioMS { record["firstAudioMs"] = .number(firstAudioMS) }
            if let result {
                record["result"] = .object(["providerModel": .string(result.providerModel), "persona": .string(result.personaID),
                    "textStats": .object(["inputChars": .number(Double(result.statistics.inputChars)), "oralizedChars": .number(Double(result.statistics.oralizedChars)), "targetRatio": .number(result.compression)])])
            }
            if let error = failure as? NativeProviderFailure { record["errorCode"] = .string(error.code) }
            else if failure is DecodingError { record["errorCode"] = .string("invalid_data_format") }
            else if failure != nil { record["errorCode"] = .string(status == "cancelled" ? "cancelled" : "local_error") }
            await LocalRunLogStore.shared.append(record)
        }
        do {
            let result = try await NativeNarrationEngine().synthesize(request: request, configuration: snapshot,
                credentials: LocalIOSConfiguration.shared.credentials(), onAccepted: { rate in
                    // A permitted pre-audio billing retry gets a fresh staging package.
                    recording = TerminalHistoryRecording(); recording.sampleRate = rate
                    try onAccepted(rate)
                }, onAudio: { data in
                    try Task.checkCancellation()
                    try onAudio(data); recording.append(data)
                    if firstAudioMS == nil { firstAudioMS = Date().timeIntervalSince(started) * 1000 }
                }, onScript: onScript, onIdentity: onIdentity, onTitle: onTitle)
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
