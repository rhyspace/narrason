import Foundation
import UniformTypeIdentifiers

/// A short-lived document passed by iOS Open In, never a library or credential store.
/// The OS copies it into the receiving app and grants access to that copy.
struct SharedNarrationDocument: Codable, Sendable {
    static let typeIdentifier = "com.narrason.shared-input"
    static let pathExtension = "narrasoninput"
    static let maximumFileBytes = 10 * 1024 * 1024
    static let maximumEnvelopeBytes = maximumFileBytes + 1024 * 1024

    enum Action: String, Codable, Sendable { case narrate, listenLater }
    enum Content: Codable, Sendable {
        case text(String)
        case file(data: Data, filename: String)
    }

    let version: Int
    let action: Action
    let content: Content

    init(action: Action, content: Content) throws {
        self.version = 1
        self.action = action
        self.content = content
        try validate()
    }

    func validate() throws {
        guard version == 1 else { throw Failure("此分享文件版本不受支持，请更新 Narrason。") }
        switch content {
        case .text(let text):
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  text.count <= 200_000 else { throw Failure("分享文字为空或超过 200,000 字。") }
        case .file(let data, let filename):
            guard !data.isEmpty, data.count <= Self.maximumFileBytes else { throw Failure("文件为空或超过 10 MB。") }
            guard !filename.isEmpty, filename == (filename as NSString).lastPathComponent else { throw Failure("分享文件名无效。") }
        }
    }

    func encoded() throws -> Data {
        try validate()
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(self)
        guard data.count <= Self.maximumEnvelopeBytes else { throw Failure("分享文件过大。") }
        return data
    }

    static func decode(_ data: Data) throws -> Self {
        guard !data.isEmpty, data.count <= maximumEnvelopeBytes else { throw Failure("分享文件为空或过大。") }
        let document: Self
        do { document = try PropertyListDecoder().decode(Self.self, from: data) }
        catch { throw Failure("分享文件已损坏，请从原文件重新分享。") }
        try document.validate()
        return document
    }

    static func read(at url: URL, allowSourceFile: Bool = false) throws -> Self {
        guard url.isFileURL else { throw Failure("只接受本地分享文件。") }
        let isEnvelope = url.pathExtension.lowercased() == pathExtension
        if !isEnvelope {
            let suffix = url.pathExtension.lowercased()
            guard allowSourceFile,
                  ["pdf", "txt", "md", "markdown"].contains(suffix) || UTType(filenameExtension: suffix)?.conforms(to: .image) == true else {
                throw Failure("暂支持 PDF、UTF-8 TXT / Markdown 和单张静态图片。")
            }
        }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var result: Result<Self, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { coordinated in
            result = Result {
                let size = try coordinated.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size > 0, size <= (isEnvelope ? maximumEnvelopeBytes : maximumFileBytes) else { throw Failure("分享文件为空或过大。") }
                let data = try Data(contentsOf: coordinated)
                if isEnvelope { return try decode(data) }
                return try Self(action: .narrate, content: .file(data: data, filename: coordinated.lastPathComponent))
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw Failure("无法接收分享文件，请重试。") }
        return try result.get()
    }

    struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
}
