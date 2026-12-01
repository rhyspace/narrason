import AppIntents
import Foundation
import UniformTypeIdentifiers

/// System-invoked intents run in the app. Action extensions use the explicit
/// Open In document handoff instead of assuming widget-style intent routing.
struct NarrateSharedTextIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "现在读"
    static let openAppWhenRun = false
    static let isDiscoverable = false

    @Parameter(title: "文字") var text: String

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    init() {}
    init(text: String) { self.text = text }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await runInApp()
        return .result()
    }

    @MainActor
    private func runInApp() async throws {
        try await NarrationManager.shared.handleIncomingText(text, saveForLater: false)
    }
}

struct SaveSharedTextForLaterIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "稍后读"
    static let openAppWhenRun = false
    static let isDiscoverable = true

    @Parameter(title: "文字") var text: String
    static var parameterSummary: some ParameterSummary {
        Summary("稍后读 \(\.$text)")
    }

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    init() {}
    init(text: String) { self.text = text }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await ListenLaterActivity.perform { try await runInApp() }
        return .result()
    }

    @MainActor
    private func runInApp() async throws {
        try await NarrationManager.shared.handleIncomingText(text, saveForLater: true)
    }
}


struct NarrateSharedFileIntent: AppIntent {
    static let title: LocalizedStringResource = "现在读文件"
    static let openAppWhenRun = true
    static let isDiscoverable = true
    @Parameter(title: "文件") var file: IntentFile
    @available(iOS 26.0, *) static var supportedModes: IntentModes { .foreground }
    init() {}
    init(file: IntentFile) { self.file = file }
    @MainActor func perform() async throws -> some IntentResult {
        try await runInApp()
        return .result()
    }
    @MainActor private func runInApp() async throws {
        try await SharedShortcutInput.receive(file, saveForLater: false)
    }
}

struct SaveSharedFileForLaterIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "稍后读文件"
    static let openAppWhenRun = false
    static let isDiscoverable = true
    @Parameter(title: "文件") var file: IntentFile
    @available(iOS 26.0, *) static var supportedModes: IntentModes { .background }
    init() {}
    init(file: IntentFile) { self.file = file }
    @MainActor func perform() async throws -> some IntentResult {
        try await ListenLaterActivity.perform { try await runInApp() }
        return .result()
    }
    @MainActor private func runInApp() async throws {
        try await SharedShortcutInput.receive(file, saveForLater: true)
    }
}

/// Shortcuts coerces selected text and URLs into UTF-8 files. Preserve webpage
/// extraction by routing those representations through the text intake path.
@MainActor
private enum SharedShortcutInput {
    static func receive(_ file: IntentFile, saveForLater: Bool) async throws {
        guard !file.data.isEmpty, file.data.count <= SharedNarrationDocument.maximumFileBytes else {
            throw SharedTextActionError.fileTooLarge
        }
        let suffix = (file.filename as NSString).pathExtension.lowercased()
        let isText = ["txt", "md", "markdown", "url", "webloc"].contains(suffix)
            || file.type?.conforms(to: .text) == true || suffix.isEmpty
        if suffix == "webloc",
           let value = try? PropertyListSerialization.propertyList(from: file.data, format: nil) as? [String: Any],
           let url = value["URL"] as? String {
            try await NarrationManager.shared.handleIncomingText(url, saveForLater: saveForLater)
        } else if isText, let text = String(data: file.data, encoding: .utf8) {
            guard text.count <= 200_000 else { throw SharedTextActionError.tooLong }
            try await NarrationManager.shared.handleIncomingText(text, saveForLater: saveForLater)
        } else {
            try await NarrationManager.shared.handleIncomingFile(file, saveForLater: saveForLater)
        }
    }
}
