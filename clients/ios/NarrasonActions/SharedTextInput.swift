import AppIntents
import Foundation
import UniformTypeIdentifiers

/// Read only the representations explicitly shared by the source app. Never
/// inspect the clipboard or treat a URL/file path as article body text.
@MainActor
enum SharedTextInput {
    enum Content {
        case text(String)
        case file(IntentFile)
    }

    static func readContent(from items: [Any]) async throws -> Content {
        let providers = items.compactMap { $0 as? NSExtensionItem }.flatMap { $0.attachments ?? [] }
        let files = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) ||
            $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) ||
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }
        guard files.count <= 1 else { throw SharedTextActionError.multipleFiles }
        guard let provider = files.first else { return .text(try await read(from: items)) }
        let type = provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) ? UTType.pdf.identifier
            : provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) ? UTType.image.identifier : UTType.fileURL.identifier
        if type == UTType.fileURL.identifier {
            let item = try await provider.loadItem(forTypeIdentifier: type)
            guard let url = item as? URL, url.isFileURL else { throw SharedTextActionError.fileNotSupported }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            return .file(try file(at: url))
        }
        let file: IntentFile = try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                do {
                    if let error { throw error }
                    guard let url else { throw SharedTextActionError.fileNotSupported }
                    // The provider's temporary URL expires when this callback returns.
                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size > 0, size <= 10 * 1024 * 1024 else { throw SharedTextActionError.fileTooLarge }
                    let data = try Data(contentsOf: url)
                    let filename = type == UTType.pdf.identifier && url.pathExtension.lowercased() != "pdf" ? url.lastPathComponent + ".pdf" : url.lastPathComponent
                    continuation.resume(returning: IntentFile(data: data, filename: filename, type: UTType(type)))
                } catch { continuation.resume(throwing: error) }
            }
        }
        return .file(file)
    }

    private static func file(at url: URL) throws -> IntentFile {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
        let suffix = url.pathExtension.lowercased()
        guard ["pdf", "txt", "md"].contains(suffix) || values.contentType?.conforms(to: .image) == true else { throw SharedTextActionError.fileNotSupported }
        guard let size = values.fileSize, size > 0, size <= 10 * 1024 * 1024 else { throw SharedTextActionError.fileTooLarge }
        return IntentFile(data: try Data(contentsOf: url), filename: url.lastPathComponent, type: values.contentType)
    }

    static func read(from items: [Any]) async throws -> String {
        var parts: [String] = []
        var urls: [URL] = []
        var sawFile = false
        for case let item as NSExtensionItem in items {
            var itemParts: [String] = []
            var itemHasNonTextContent = false
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    sawFile = true
                    itemHasNonTextContent = true
                    continue
                }
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    itemHasNonTextContent = true
                    let value = try await provider.loadItem(forTypeIdentifier: UTType.url.identifier)
                    let url = (value as? URL) ?? (value as? String).flatMap(URL.init(string:))
                    if let url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil {
                        if !urls.contains(url) { urls.append(url) }
                    } else { throw SharedTextActionError.linkNotSupported }
                    // A provider can offer a URL and its title as text. That
                    // title is not the article, so don't silently narrate it.
                    continue
                }
                let type = provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier)
                    ? UTType.plainText.identifier : UTType.text.identifier
                guard provider.hasItemConformingToTypeIdentifier(type) else { continue }
                let value = try await provider.loadItem(forTypeIdentifier: type)
                if let text = value as? String { itemParts.append(text) }
                else if let text = value as? NSAttributedString { itemParts.append(text.string) }
                else if let data = value as? Data, let text = String(data: data, encoding: .utf8) { itemParts.append(text) }
            }
            if itemParts.isEmpty, !itemHasNonTextContent, let text = item.attributedContentText?.string {
                itemParts.append(text)
            }
            parts.append(contentsOf: itemParts)
        }
        let text = parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
        guard !text.isEmpty else {
            if sawFile { throw SharedTextActionError.fileNotSupported }
            if urls.count == 1 { return urls[0].absoluteString }
            if urls.count > 1 { throw SharedTextActionError.multipleLinks }
            throw SharedTextActionError.noText
        }
        guard text.count <= 200_000 else { throw SharedTextActionError.tooLong }
        return text
    }
}
