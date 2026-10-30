import Foundation
import NarrasonTerminalCore

/// An isolated v1 staging copy, not a Config/v2 shared-library writer.
/// The complete original global configuration is retained, while the native
/// editor may change only personas and their default/order.
public actor LocalConfigurationRepository: TerminalReaderConfigurationService {
    public let directory: URL
    private let file: URL

    public init(directory: URL) {
        self.directory = directory
        file = directory.appendingPathComponent("configuration.json")
    }

    public func hasConfiguration() -> Bool { FileManager.default.fileExists(atPath: file.path) }

    /// Import once. Later imports are refused so a baseline cannot erase local edits.
    public func importBaseline(_ data: Data) throws {
        guard !hasConfiguration() else { throw TerminalReaderError("已有本地配置，未覆盖当前设置。") }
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
        try TerminalReaderConfiguration(responseData: Data(contentsOf: file))
    }
    public func availableConfiguration() throws -> TerminalReaderConfiguration { try configuration() }

    public func save(_ draft: TerminalReaderConfiguration, baseline: TerminalReaderConfiguration) throws -> TerminalReaderConfiguration {
        try draft.validate()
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

    /// Caller validates with the bundled authoritative configSchema before committing.
    public func saveGlobalConfiguration(_ config: TerminalConfigurationValue, baselineRevision: String, replacePeople: Bool = false) throws {
        var state = try JSONDecoder().decode(TerminalConfigurationValue.self, from: Data(contentsOf: file))
        guard state["configRevision"].string == baselineRevision else { throw TerminalReaderError("配置已变化，请重新载入后再保存。") }
        try Self.rejectCredentials(config)
        try TerminalReaderConfiguration(value: config).validate()
        try Data(contentsOf: file).write(to: directory.appendingPathComponent("configuration.previous.json"), options: .atomic)
        if replacePeople { state["config"] = config }
        else { for key in ["engine", "provider", "oralization", "output", "chunking", "server"] { state["config", key] = config[key] } }
        state["configRevision"] = .string(UUID().uuidString)
        try write(state)
    }

    public func exportConfiguration() throws -> Data { try Data(contentsOf: file) }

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
