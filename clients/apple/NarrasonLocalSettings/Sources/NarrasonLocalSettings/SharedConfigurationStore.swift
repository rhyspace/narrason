import Foundation
import CryptoKit
import NarrasonLibraryCore
import NarrasonTerminalCore

/// Mac is the sole writer. Immutable versions plus HEAD-last publication keep
/// partially downloaded iCloud files from replacing a last-known-good snapshot.
public struct SharedConfigurationStore: Sendable {
    public let root: URL
    private let context: LibraryContext?
    private let coordinated: Bool
    public init(root: URL) { self.root = root; coordinated = true; context = nil }
    public init(context: LibraryContext) { self.context = context; root = context.root; coordinated = true }
    // Deterministic filesystem tests cannot talk to the host's coordination daemon.
    init(testRoot: URL) { root = testRoot; coordinated = false; context = nil }
    private struct Head: Codable { let schema: Int; let revision: String; let sha256: String }
    public static func validated(_ data: Data) throws -> TerminalReaderConfiguration {
        guard data.count < 32 * 1024 * 1024 else { throw TerminalReaderError("配置文件过大。") }
        let value = try JSONDecoder().decode(TerminalConfigurationValue.self, from: data)
        try LocalConfigurationRepository.rejectCredentials(value)
        let config = try TerminalReaderConfiguration(responseData: data)
        try config.validate()
        guard value["config", "version"].number == 3,
              let revision = config.revision, UUID(uuidString: revision) != nil,
              !config.value["provider", "llmModel"].string.isEmpty else {
            throw TerminalReaderError("共享配置版本不受支持或缺少模型。")
        }
        let settings = config.value
        guard ["narrason-auto", "qwen-audio-3.0-tts-flash", "qwen-audio-3.1-tts-flash", "qwen-audio-3.0-tts-plus"].contains(settings["engine", "defaultModel"].string),
              ["payg", "token-plan", "auto"].contains(settings["provider", "billingMode"].string),
              [8000.0, 16000, 22050, 24000, 44100, 48000].contains(settings["output", "realtimeSampleRate"].number ?? -1),
              ["duplex", "single-input"].contains(settings["server", "synthesisMode"].string),
              settings["oralization", "rules"].array.count <= 24 else {
            throw TerminalReaderError("共享配置包含不支持的模型、合成参数或规则数量。")
        }
        return config
    }
    public func publish(_ data: Data) throws -> String {
        try access(writing: true) { try publishRaw(data) }
    }
    private func publishRaw(_ data: Data) throws -> String {
        let config = try Self.validated(data), revision = config.revision!
        let directory = root.appendingPathComponent("Config/local-v1", isDirectory: true)
        let versions = directory.appendingPathComponent("revisions", isDirectory: true)
        try FileManager.default.createDirectory(at: versions, withIntermediateDirectories: true)
        let file = versions.appendingPathComponent(revision + ".json")
        if FileManager.default.fileExists(atPath: file.path) {
            guard try Data(contentsOf: file) == data else { throw TerminalReaderError("配置版本冲突，未覆盖共享文件。") }
        } else { try data.write(to: file, options: .atomic) }
        let head = Head(schema: 1, revision: revision, sha256: Self.hash(data))
        try JSONEncoder().encode(head).write(to: directory.appendingPathComponent("HEAD.json"), options: .atomic)
        return revision
    }
    public func saveGlobal(_ config: TerminalConfigurationValue, baselineRevision: String) throws {
        try access(writing: true) {
            let latest = try Self.validated(readRaw())
            guard latest.revision == baselineRevision else { throw TerminalReaderError("资料库或配置已变化，未保存全局设置。") }
            try LocalConfigurationRepository.rejectCredentials(config)
            var next = latest.value
            for key in ["engine", "provider", "oralization", "output", "chunking", "server"] { next[key] = config[key] }
            let value = TerminalConfigurationValue.object(["config": next, "configRevision": .string(UUID().uuidString)])
            _ = try publishRaw(JSONEncoder().encode(value))
        }
    }
    public func readConfiguration() throws -> TerminalReaderConfiguration { try Self.validated(read()) }
    public func read() throws -> Data { try access(writing: false) { try readRaw() } }
    private func readRaw() throws -> Data {
        let directory = root.appendingPathComponent("Config/local-v1")
        let head = try JSONDecoder().decode(Head.self, from: Data(contentsOf: directory.appendingPathComponent("HEAD.json")))
        guard head.schema == 1, UUID(uuidString: head.revision) != nil else { throw TerminalReaderError("共享配置索引无效。") }
        let file = directory.appendingPathComponent("revisions/" + head.revision + ".json")
        if (try? file.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) == true { try? FileManager.default.startDownloadingUbiquitousItem(at: file) }
        let data = try Data(contentsOf: file)
        guard Self.hash(data) == head.sha256, try Self.validated(data).revision == head.revision else { throw TerminalReaderError("配置尚未完整同步，保留上次可用版本。") }
        var base = try Self.validated(data)
        if let context { base.bindLibrary(context.id, base: head.revision) }
        let merged = try SharedReaderStore(root: root, coordinated: false).overlay(base)
        if context == nil, merged.value == base.value { return data }
        return try JSONEncoder().encode(merged.envelope)
    }
    private static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    private func access<T>(writing: Bool, _ operation: () throws -> T) throws -> T {
        if let context { return try context.withAccess(writing: writing) { _ in try operation() } }
        let granted = root.startAccessingSecurityScopedResource()
        defer { if granted { root.stopAccessingSecurityScopedResource() } }
        // First publication may be to a new legacy/test root.
        if writing { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
        return try coordinate(root, writing: writing) { _ in try operation() }
    }

    private func coordinate<T>(_ url: URL, writing: Bool, operation: (URL) throws -> T) throws -> T {
        if !coordinated { return try operation(url) }
        var coordinationError: NSError?
        var result: Result<T, Error>?
        let body: (URL) -> Void = { coordinatedURL in result = Result { try operation(coordinatedURL) } }
        let coordinator = NSFileCoordinator()
        if writing { coordinator.coordinate(writingItemAt: url, options: FileManager.default.fileExists(atPath: url.path) ? .forReplacing : [], error: &coordinationError, byAccessor: body) }
        else { coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError, byAccessor: body) }
        if let coordinationError { throw coordinationError }
        guard let result else { throw TerminalReaderError("无法访问共享配置。") }
        return try result.get()
    }
}

public enum LocalSharedFolder {
    public static func context() throws -> LibraryContext { try LibrarySelection.current() }
    public static func selected() throws -> URL { try context().root }
}
