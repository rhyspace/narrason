import Foundation
import CryptoKit

/// Read-only inventory, retained locally before adding identity metadata. No
/// existing configuration, media or recording package is moved or rewritten.
public struct LibraryInventory: Codable, Equatable, Sendable {
    public struct File: Codable, Equatable, Sendable {
        public let path: String
        public let bytes: Int
        public let sha256: String
    }
    public let files: [File]
    public var totalBytes: Int { files.reduce(0) { $0 + $1.bytes } }
    public static func scan(root: URL) throws -> Self {
        let names = ["Config", "Avatars", "History", "Favorites", "RunLogs", "VoiceOperations"]
        var files: [File] = []
        for name in names {
            let folder = root.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: folder.path) else { continue }
            try walk(folder, relative: name, files: &files)
        }
        return Self(files: files.sorted { $0.path < $1.path })
    }
    private static func walk(_ url: URL, relative: String, files: inout [File]) throws {
        let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        guard values.isSymbolicLink != true else { throw LibraryError("资料库包含符号链接，未自动处理：" + relative) }
        if values.isDirectory == true {
            for child in try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
                try walk(child, relative: relative + "/" + child.lastPathComponent, files: &files)
            }
        } else {
            guard values.isRegularFile == true else { throw LibraryError("资料库包含无法盘点的项目：" + relative) }
            if values.isUbiquitousItem == true && values.ubiquitousItemDownloadingStatus != .current {
                throw LibraryError("请先下载完整资料再启用身份：" + relative)
            }
            let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
            var hash = SHA256(), bytes = 0
            while let data = try handle.read(upToCount: 1024 * 1024), !data.isEmpty { hash.update(data: data); bytes += data.count }
            files.append(File(path: relative, bytes: bytes, sha256: hash.finalize().map { String(format: "%02x", $0) }.joined()))
        }
    }
}

public enum LibraryAdoption {
    /// An explicit user selection/adoption may create an identity. Reads never do.
    /// The saved inventory and selection backup are a recovery record; payload
    /// files themselves remain the original recoverable copy in place.
    public static func adopt(root: URL, inventory: LibraryInventory, reportDirectory: URL,
                             defaults: UserDefaults = .standard) throws -> LibraryContext {
        try adopt(root: root, inventory: inventory, reportDirectory: reportDirectory, defaults: defaults, coordinated: true)
    }
    static func adopt(root: URL, inventory: LibraryInventory, reportDirectory: URL,
                      defaults: UserDefaults, coordinated: Bool) throws -> LibraryContext {
        let access = root.startAccessingSecurityScopedResource()
        defer { if access { root.stopAccessingSecurityScopedResource() } }
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &directory), directory.boolValue,
              try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw LibraryError("请选择真实的资料库文件夹。")
        }
        try FileManager.default.createDirectory(at: reportDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .prettyPrinted]; encoder.dateEncodingStrategy = .iso8601
        // No existing report is overwritten by a repeated or interrupted adoption.
        let report = reportDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: report, withIntermediateDirectories: false)
        try encoder.encode(inventory).write(to: report.appendingPathComponent("inventory.json"), options: .atomic)
        var bookmarks: [String: Data] = [:]
        for key in LibrarySelection.legacyKeys + [LibrarySelection.key] { bookmarks[key] = defaults.data(forKey: key) }
        try encoder.encode(bookmarks).write(to: report.appendingPathComponent("selection-backup.json"), options: .atomic)
        try LibraryIO.coordinate(root, writing: true, enabled: coordinated) { root in
            guard try LibraryInventory.scan(root: root) == inventory else {
                throw LibraryError("盘点后资料发生变化，未启用身份。请重新检查。")
            }
            let file = root.appendingPathComponent(LibraryContext.manifestName)
            if FileManager.default.fileExists(atPath: file.path) {
                _ = try LibraryContext.readManifest(root: root, coordinated: false)
            } else {
                let temporary = root.appendingPathComponent(".library-" + UUID().uuidString + ".tmp")
                defer { try? FileManager.default.removeItem(at: temporary) }
                try encoder.encode(LibraryManifest()).write(to: temporary, options: .atomic)
                // A same-volume rename commits a complete manifest and refuses
                // to replace an identity created by another adopter.
                try FileManager.default.moveItem(at: temporary, to: file)
            }
        }
        let context = try LibraryContext(root: root, coordinated: coordinated)
        try encoder.encode(context.manifest).write(to: report.appendingPathComponent("identity.json"), options: .atomic)
        return context
    }
}
