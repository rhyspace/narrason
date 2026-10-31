import Foundation
import CryptoKit
import NarrasonTerminalCore

/// Mac is the sole writer. Immutable versions plus HEAD-last publication keep
/// partially downloaded iCloud files from replacing a last-known-good snapshot.
public struct SharedConfigurationStore: Sendable {
    public let root: URL
    private let coordinated: Bool
    public init(root: URL) { self.root = root; coordinated = true }
    // Deterministic filesystem tests cannot talk to the host's coordination daemon.
    init(testRoot: URL) { root = testRoot; coordinated = false }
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
        let config = try Self.validated(data)
        let revision = config.revision!
        try access {
            let directory = root.appendingPathComponent("Config/local-v1", isDirectory: true)
            let versions = directory.appendingPathComponent("revisions", isDirectory: true)
            try FileManager.default.createDirectory(at: versions, withIntermediateDirectories: true)
            let file = versions.appendingPathComponent(revision + ".json")
            try coordinate(file, writing: true) { url in
                if FileManager.default.fileExists(atPath: url.path) {
                    guard try Data(contentsOf: url) == data else { throw TerminalReaderError("配置版本冲突，未覆盖共享文件。") }
                } else { try data.write(to: url, options: .atomic) }
            }
            let head = Head(schema: 1, revision: revision, sha256: Self.hash(data))
            try coordinate(directory.appendingPathComponent("HEAD.json"), writing: true) {
                try JSONEncoder().encode(head).write(to: $0, options: .atomic)
            }
        }
        return revision
    }
    public func read() throws -> Data {
        try access {
            let directory = root.appendingPathComponent("Config/local-v1")
            let headData: Data = try coordinate(directory.appendingPathComponent("HEAD.json"), writing: false) { try Data(contentsOf: $0) }
            let head = try JSONDecoder().decode(Head.self, from: headData)
            guard head.schema == 1, UUID(uuidString: head.revision) != nil else { throw TerminalReaderError("共享配置索引无效。") }
            let file = directory.appendingPathComponent("revisions/" + head.revision + ".json")
            if (try? file.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) == true { try? FileManager.default.startDownloadingUbiquitousItem(at: file) }
            let data: Data = try coordinate(file, writing: false) { try Data(contentsOf: $0) }
            guard Self.hash(data) == head.sha256, try Self.validated(data).revision == head.revision else { throw TerminalReaderError("配置尚未完整同步，保留上次可用版本。") }
            return data
        }
    }
    private static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    private func access<T>(_ operation: () throws -> T) rethrows -> T {
        let granted = root.startAccessingSecurityScopedResource()
        defer { if granted { root.stopAccessingSecurityScopedResource() } }
        return try operation()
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
    /// Bookmarks remain private to each app, while the selected Narrason folder is shared.
    public static func selected() throws -> URL {
        let defaults = UserDefaults.standard
        let data = defaults.data(forKey: "NarrasonLocal.runLogs.folder") ?? defaults.data(forKey: "Narrason.history.selectedFolderBookmark")
        guard let data else { throw TerminalReaderError("请选择 Mac 和 iPhone 共用的 iCloud Drive / Narrason 文件夹。") }
        var stale = false
        #if os(macOS)
        let options: URL.BookmarkResolutionOptions = [.withSecurityScope, .withoutUI]
        #else
        let options: URL.BookmarkResolutionOptions = [.withoutUI]
        #endif
        let url = try URL(resolvingBookmarkData: data, options: options, relativeTo: nil, bookmarkDataIsStale: &stale)
        guard !stale else { throw TerminalReaderError("共享文件夹授权已过期，请重新选择。") }
        return url
    }
}
