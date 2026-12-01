import Foundation
import CryptoKit

public struct LibraryError: LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// A library is a data identity, never a login, device, path or provider account.
/// Future account memberships can reference this ID without renaming the data.
public struct LibraryManifest: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let libraryID: UUID
    public let createdAt: Date
    public init(libraryID: UUID = UUID(), createdAt: Date = Date()) {
        schemaVersion = 1; self.libraryID = libraryID; self.createdAt = createdAt
    }
}

/// Immutable, request-scoped access. Retaining the context retains its security
/// scope; changing the active selection cannot redirect an in-flight write.
public final class LibraryContext: @unchecked Sendable {
    public let root: URL
    public let manifest: LibraryManifest
    public var id: UUID { manifest.libraryID }
    public var cacheNamespace: String { "library-" + id.uuidString.lowercased() }
    private let scope: URL
    private let accessed: Bool
    let coordinated: Bool
    public static let manifestName = "library.json"

    public convenience init(root: URL, expectedID: UUID? = nil) throws {
        try self.init(root: root, expectedID: expectedID, coordinated: true)
    }
    init(root: URL, expectedID: UUID? = nil, coordinated: Bool) throws {
        guard root.isFileURL else { throw LibraryError("资料库必须是文件夹。") }
        self.root = root.standardizedFileURL
        scope = root; accessed = root.startAccessingSecurityScopedResource()
        self.coordinated = coordinated
        do {
            manifest = try Self.readManifest(root: root, coordinated: coordinated)
            if let expectedID, expectedID != manifest.libraryID {
                throw LibraryError("资料库身份已变化，已停止访问。请重新选择正确的资料库。")
            }
        } catch {
            if accessed { root.stopAccessingSecurityScopedResource() }
            throw error
        }
    }
    deinit { if accessed { scope.stopAccessingSecurityScopedResource() } }

    public var history: URL { root.appendingPathComponent("History", isDirectory: true) }
    public var favorites: URL { root.appendingPathComponent("Favorites", isDirectory: true) }
    public var runLogs: URL { root.appendingPathComponent("RunLogs", isDirectory: true) }
    public func validate() throws {
        guard try Self.readManifest(root: root, coordinated: coordinated) == manifest else {
            throw LibraryError("资料库身份或格式已变化，未写入数据。")
        }
    }
    /// One coordination boundary for a whole transaction. Callers must not
    /// acquire a second coordinator inside the closure (parent/child locks can
    /// deadlock). Identity is checked after the access grant is acquired.
    public func withAccess<T>(writing: Bool, _ operation: (URL) throws -> T) throws -> T {
        try LibraryIO.coordinate(root, writing: writing, enabled: coordinated) { root in
            guard try Self.readManifest(root: root, coordinated: false) == manifest else {
                throw LibraryError("资料库身份或格式已变化，未访问数据。")
            }
            return try operation(root)
        }
    }
    public func localDirectory(_ component: String, base: URL? = nil) -> URL {
        let base = base ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Narrason/Libraries", isDirectory: true)
        return base.appendingPathComponent(id.uuidString.lowercased(), isDirectory: true)
            .appendingPathComponent(component, isDirectory: true)
    }
    static func readManifest(root: URL, coordinated: Bool) throws -> LibraryManifest {
        try LibraryIO.coordinate(root, writing: false, enabled: coordinated) { root in
            let file = root.appendingPathComponent(manifestName)
            guard FileManager.default.fileExists(atPath: file.path) else {
                throw LibraryError("此文件夹尚未启用资料库身份，请先在设置中检查并启用统一资料库。")
            }
            let values = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .fileSizeKey])
            guard values.isSymbolicLink != true, (values.fileSize ?? Int.max) <= 65536,
                  NSFileVersion.unresolvedConflictVersionsOfItem(at: file)?.isEmpty != false else {
                throw LibraryError("资料库身份文件无效或存在 iCloud 冲突，未修改资料。")
            }
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
            let value = try decoder.decode(LibraryManifest.self, from: Data(contentsOf: file))
            guard value.schemaVersion == 1 else { throw LibraryError("资料库版本不受支持，请使用兼容版本的 App。") }
            return value
        }
    }
}

enum LibraryIO {
    static func coordinate<T>(_ root: URL, writing: Bool, enabled: Bool, _ body: (URL) throws -> T) throws -> T {
        if !enabled { return try body(root) }
        var error: NSError?, result: Result<T, Error>?
        let work: (URL) -> Void = { url in result = Result { try body(url) } }
        let coordinator = NSFileCoordinator()
        if writing { coordinator.coordinate(writingItemAt: root, options: [], error: &error, byAccessor: work) }
        else { coordinator.coordinate(readingItemAt: root, options: [], error: &error, byAccessor: work) }
        if let error { throw error }
        guard let result else { throw LibraryError("无法访问资料库。") }
        return try result.get()
    }
    static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}

/// Both component revisions identify an execution snapshot. Neither account nor
/// filesystem location participates; moving a library preserves this identity.
public enum LibraryRevision {
    public static func combined(libraryID: UUID, base: String, readers: String?) -> String {
        let digest = Array(SHA256.hash(data: Data("\(libraryID.uuidString.lowercased())\n\(base)\n\(readers ?? "")".utf8)))
        return UUID(uuid: (digest[0],digest[1],digest[2],digest[3],digest[4],digest[5],digest[6],digest[7],digest[8],digest[9],digest[10],digest[11],digest[12],digest[13],digest[14],digest[15])).uuidString
    }
}
