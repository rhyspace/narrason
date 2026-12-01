import Foundation
import CryptoKit
import NarrasonLibraryCore
import NarrasonTerminalCore

/// The library owns configuration. Device-local configuration is read only for
/// explicit legacy adoption, and retained for recovery. Tests/legacy consumers
/// may opt out of shared mode.
public actor LocalConfigurationRepository: TerminalReaderConfigurationService {
    public let directory: URL
    private let file: URL
    private let sharedReaders: Bool

    public init(directory: URL, sharedReaders: Bool = false) {
        self.sharedReaders = sharedReaders
        self.directory = directory
        file = directory.appendingPathComponent("configuration.json")
    }

    public func hasConfiguration() -> Bool {
        if sharedReaders { return (try? configuration()) != nil }
        return FileManager.default.fileExists(atPath: file.path)
    }
    /// Explicit adoption only. An unrelated new library never inherits this file.
    public func bootstrapLegacy(into context: LibraryContext) throws {
        try context.validate()
        let head = context.root.appendingPathComponent("Config/local-v1/HEAD.json")
        guard !FileManager.default.fileExists(atPath: head.path) else { return }
        guard try LibrarySelection.legacyRoot().resolvingSymlinksInPath() == context.root.resolvingSymlinksInPath() else {
            throw TerminalReaderError("新资料库没有配置，请显式导入该库的配置。")
        }
        let data = try Data(contentsOf: file)
        _ = try SharedConfigurationStore(context: context).publish(data)
    }

    /// Import once. Later imports are refused so a baseline cannot erase local edits.
    public func importBaseline(_ data: Data, expectedLibraryID: UUID? = nil) throws {
        if sharedReaders {
            let context = try LibrarySelection.current()
            if let expectedLibraryID, expectedLibraryID != context.id { throw TerminalReaderError("资料库已切换，未导入配置。") }
            let store = SharedConfigurationStore(context: context)
            guard !FileManager.default.fileExists(atPath: context.root.appendingPathComponent("Config/local-v1/HEAD.json").path) else {
                throw TerminalReaderError("资料库已有配置，未覆盖。")
            }
            _ = try store.publish(data)
            return
        }
        guard !FileManager.default.fileExists(atPath: file.path) else { throw TerminalReaderError("已有本地配置，未覆盖当前设置。") }
        let source = try JSONDecoder().decode(TerminalConfigurationValue.self, from: data)
        let config = source["config"]
        try Self.rejectCredentials(source)
        let parsed = TerminalReaderConfiguration(value: config)
        try parsed.validate()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let baseline = directory.appendingPathComponent("server-baseline.json")
        // Preserve the original envelope and revision independently of mutable settings.
        if !FileManager.default.fileExists(atPath: baseline.path) { try data.write(to: baseline, options: .atomic) }
        var state = source
        state["configRevision"] = .string(UUID().uuidString)
        state["cloudVoiceDeletion"] = .null
        try write(state)
    }

    public func configuration() throws -> TerminalReaderConfiguration {
        if sharedReaders { return try SharedConfigurationStore(context: LibrarySelection.current()).readConfiguration() }
        return try TerminalReaderConfiguration(responseData: Data(contentsOf: file))
    }
    public func availableConfiguration() throws -> TerminalReaderConfiguration { try configuration() }

    public func save(_ draft: TerminalReaderConfiguration, baseline: TerminalReaderConfiguration) throws -> TerminalReaderConfiguration {
        try draft.validate()
        if sharedReaders {
            let context = try LibrarySelection.current()
            let latest = try SharedConfigurationStore(context: context).readConfiguration()
            return try SharedReaderStore(context: context).save(draft, baseline: baseline, base: latest)
        }
        var state = try JSONDecoder().decode(TerminalConfigurationValue.self, from: Data(contentsOf: file))
        let latest = try configuration()
        // The existing editor's restored draft cache carries baseline values,
        // without its envelope revision. Compare owned values in that case.
        guard (baseline.revision == nil || latest.revision == baseline.revision), latest.readers == baseline.readers,
              latest.defaultReaderID == baseline.defaultReaderID else {
            throw TerminalReaderError("本地配置已变化，请保留草稿并重新载入。")
        }
        // Preserve every server-owned and unknown field byte-for-value in JSON.
        state["config", "personas"] = .array(draft.readers.map(\.value))
        state["config", "activePersonaId"] = .string(draft.defaultReaderID)
        state["configRevision"] = .string(UUID().uuidString)
        try Self.rejectCredentials(state["config"])
        try write(state)
        return try configuration()
    }

    /// The native developer editor validates with NativeEngineConfiguration before committing.
    public func saveGlobalConfiguration(_ config: TerminalConfigurationValue, baselineRevision: String, replacePeople: Bool = false) throws {
        if sharedReaders {
            try SharedConfigurationStore(context: LibrarySelection.current()).saveGlobal(config, baselineRevision: baselineRevision)
            return
        }
        var state = try JSONDecoder().decode(TerminalConfigurationValue.self, from: Data(contentsOf: file))
        let currentRevision = state["configRevision"].string
        guard currentRevision == baselineRevision else { throw TerminalReaderError("配置已变化，请重新载入后再保存。") }
        try Self.rejectCredentials(config)
        try TerminalReaderConfiguration(value: config).validate()
        try Data(contentsOf: file).write(to: directory.appendingPathComponent("configuration.previous.json"), options: .atomic)
        if replacePeople { state["config"] = config }
        else { for key in ["engine", "provider", "oralization", "output", "chunking", "server"] { state["config", key] = config[key] } }
        state["configRevision"] = .string(UUID().uuidString)
        try write(state)
    }

    public func exportConfiguration() throws -> Data {
        if !sharedReaders { return try Data(contentsOf: file) }
        return try JSONEncoder().encode(configuration().envelope)
    }

    private func write(_ state: TerminalConfigurationValue) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(state).write(to: file, options: .atomic)
    }

    public static func rejectCredentials(_ value: TerminalConfigurationValue) throws {
        switch value {
        case .object(let object):
            for (key, child) in object {
                let normalized = key.lowercased().replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "")
                guard !["apikey", "dashscopeapikey", "tokenplanapikey", "secrets", "authorization", "password", "accesstoken"].contains(normalized) else {
                    throw TerminalReaderError("配置包含凭据字段，拒绝导入。请使用公开配置导出。")
                }
                try rejectCredentials(child)
            }
        case .array(let values): for child in values { try rejectCredentials(child) }
        case .string(let text):
            guard !text.hasPrefix("sk-") else { throw TerminalReaderError("配置包含疑似密钥，拒绝导入。") }
        default: break
        }
    }

    private func providerDeferred() -> TerminalReaderError {
        .init("本轮仅保存设置副本；模板资源、复刻与试听将在引擎迁移后接入，未调用旧服务或云端。")
    }
    public func retryCloudVoiceDeletion() throws -> TerminalCloudVoiceDeletion { throw providerDeferred() }
    public func upload(readerID: String, soundID: String, name: String, mimeType: String, data: Data) throws -> TerminalReaderConfiguration { throw providerDeferred() }
    public func clone(readerID: String, soundID: String, model: TerminalReaderVoiceModel, normalizeVolume: Bool) throws -> TerminalReaderConfiguration { throw providerDeferred() }
    public func master(readerID: String, soundID: String) throws -> Data { throw providerDeferred() }
    public func preview(readerID: String, soundID: String, model: TerminalReaderVoiceModel, text: String) throws -> Data { throw providerDeferred() }
    public func previewReader(_ readerID: String) throws -> Data { throw providerDeferred() }
}
