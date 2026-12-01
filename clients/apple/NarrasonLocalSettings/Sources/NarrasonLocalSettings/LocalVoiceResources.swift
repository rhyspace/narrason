import Foundation
import CryptoKit
import NarrasonLibraryCore
import NarrasonTerminalCore

/// Immutable resource files are published before a configuration HEAD can refer to them.
public struct LocalVoiceResources: Sendable {
    public let root: URL
    private let coordinated: Bool
    private let context: LibraryContext?
    public init(root: URL) { self.root = root; coordinated = true; context = nil }
    public init(context: LibraryContext) { self.context = context; root = context.root; coordinated = true }
    init(testRoot: URL) { root = testRoot; coordinated = false; context = nil }
    private func url(_ reference: String) throws -> URL {
        let parts = reference.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count >= 2, ["Avatars", "VoiceOperations"].contains(String(parts[0])),
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.range(of: "^[A-Za-z0-9_.-]+$", options: .regularExpression) != nil }) else {
            throw TerminalReaderError("声音资源路径无效。")
        }
        let result = root.appendingPathComponent(reference)
        var current = root
        for part in parts {
            current.appendPathComponent(String(part))
            if (try? current.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                throw TerminalReaderError("声音资源不允许符号链接。")
            }
        }
        return result
    }
    public func put(_ data: Data, under prefix: String, extension suffix: String) throws -> String {
        try context?.validate()
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let reference = prefix + "/" + hash + "." + suffix
        let target = try url(reference)
        let granted = root.startAccessingSecurityScopedResource()
        defer { if granted { root.stopAccessingSecurityScopedResource() } }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        var error: NSError?
        var result: Result<Void, Error>?
        let write: (URL) -> Void = { location in
            result = Result {
                if FileManager.default.fileExists(atPath: location.path) {
                    guard try Data(contentsOf: location) == data else { throw TerminalReaderError("声音资源冲突。") }
                } else { try data.write(to: location, options: .atomic) }
            }
        }
        if coordinated {
            NSFileCoordinator().coordinate(writingItemAt: target, options: FileManager.default.fileExists(atPath: target.path) ? .forReplacing : [], error: &error, byAccessor: write)
        } else { write(target) }
        if let error { throw error }
        guard let result else { throw TerminalReaderError("无法写入声音资源。") }
        try result.get()
        return reference
    }
    public func read(_ reference: String) throws -> Data {
        try context?.validate()
        let target = try url(reference)
        let granted = root.startAccessingSecurityScopedResource()
        defer { if granted { root.stopAccessingSecurityScopedResource() } }
        if (try? target.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) == true {
            try? FileManager.default.startDownloadingUbiquitousItem(at: target)
        }
        var error: NSError?
        var result: Result<Data, Error>?
        let read: (URL) -> Void = { location in result = Result { try Data(contentsOf: location) } }
        if coordinated { NSFileCoordinator().coordinate(readingItemAt: target, options: [], error: &error, byAccessor: read) }
        else { read(target) }
        if let error { throw error }
        guard let result else { throw TerminalReaderError("无法读取声音资源。") }
        let data = try result.get()
        let expected = target.deletingPathExtension().lastPathComponent
        if expected.count == 64, expected.range(of: "^[a-f0-9]+$", options: .regularExpression) != nil {
            let actual = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard actual == expected else { throw TerminalReaderError("声音资源校验失败，请等待 iCloud 完整同步后重试。") }
        }
        return data
    }
}
