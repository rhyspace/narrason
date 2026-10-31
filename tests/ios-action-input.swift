// Run on macOS without a simulator:
// swiftc -parse-as-library -module-cache-path /tmp/narrason-action-module-cache \
//   clients/ios/NarrasonLocal/Sources/SharedTextActionError.swift \
//   clients/apple/NarrasonLocalShared/IOS/SharedTextInput.swift tests/ios-action-input.swift \
//   -o /tmp/narrason-action-input-tests && /tmp/narrason-action-input-tests
import Foundation
import UniformTypeIdentifiers

@main
struct ActionInputChecks {
    @MainActor
    static func main() async throws {
        func item(_ values: [(NSSecureCoding, String)]) -> NSExtensionItem {
            let item = NSExtensionItem()
            item.attachments = values.map { NSItemProvider(item: $0.0, typeIdentifier: $0.1) }
            return item
        }
        func text(_ value: String) -> NSExtensionItem {
            item([(value as NSString, UTType.plainText.identifier)])
        }
        func expectError(_ items: [Any], _ expected: SharedTextActionError) async throws {
            do {
                _ = try await SharedTextInput.read(from: items)
                fatalError("Expected \(expected)")
            } catch let error as SharedTextActionError {
                precondition(String(describing: error) == String(describing: expected), "Unexpected error: \(error)")
            }
        }

        let markdown = "# 标题\n\n保留段落、链接 https://example.com 和原文。"
        let plain = try await SharedTextInput.read(from: [text(" \n" + markdown + "\n ")])
        precondition(plain == markdown)
        let multiple = try await SharedTextInput.read(from: [text("第一段"), text("第二段")])
        precondition(multiple == "第一段\n\n第二段")
        let attributed = NSExtensionItem()
        attributed.attributedContentText = NSAttributedString(string: "选中的文字")
        let attributedText = try await SharedTextInput.read(from: [attributed])
        precondition(attributedText == "选中的文字")

        let url = item([(URL(string: "https://example.com/article")! as NSURL, UTType.url.identifier)])
        let sharedURL = try await SharedTextInput.read(from: [url])
        precondition(sharedURL == "https://example.com/article")
        let pastedURL = try await SharedTextInput.read(from: [text("https://example.com/article")])
        precondition(pastedURL == "https://example.com/article")
        let mixed = try await SharedTextInput.read(from: [url, attributed])
        precondition(mixed == "选中的文字")
        let file = item([(URL(fileURLWithPath: "/tmp/article.txt") as NSURL, UTType.fileURL.identifier)])
        try await expectError([file], .fileNotSupported)
        try await expectError([], .noText)
        try await expectError([text(" \n ")], .noText)
        try await expectError([text(String(repeating: "字", count: 200_001))], .tooLong)
        let maximum = try await SharedTextInput.read(from: [text(String(repeating: "字", count: 200_000))])
        precondition(maximum.count == 200_000)
        print("11 Action input checks passed")
    }
}
