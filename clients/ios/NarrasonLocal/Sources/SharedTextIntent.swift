import AppIntents
import Foundation

/// Shared by the app and its two Action extensions. The system hands playback
/// to the containing app, which owns the existing streaming task and player.
struct NarrateSharedTextIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "朗读"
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
        #if NARRASON_ACTION_EXTENSION
        throw SharedTextActionError.requiresApp
        #else
        try await NarrationManager.shared.handleIncomingText(text, saveForLater: false)
        #endif
    }
}

struct SaveSharedTextForLaterIntent: AppIntent {
    static let title: LocalizedStringResource = "稍后听"
    static let openAppWhenRun = true
    static let isDiscoverable = false

    @Parameter(title: "文字") var text: String

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }

    init() {}
    init(text: String) { self.text = text }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await runInApp()
        return .result(dialog: "已保存到稍后听")
    }

    @MainActor
    private func runInApp() async throws {
        #if NARRASON_ACTION_EXTENSION
        throw SharedTextActionError.requiresApp
        #else
        try await NarrationManager.shared.handleIncomingText(text, saveForLater: true)
        #endif
    }
}


struct NarrateSharedFileIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "朗读文件"
    static let openAppWhenRun = false
    static let isDiscoverable = false
    @Parameter(title: "文件") var file: IntentFile
    @available(iOS 26.0, *) static var supportedModes: IntentModes { .background }
    init() {}
    init(file: IntentFile) { self.file = file }
    @MainActor func perform() async throws -> some IntentResult {
        try await runInApp()
        return .result()
    }
    @MainActor private func runInApp() async throws {
        #if NARRASON_ACTION_EXTENSION
        throw SharedTextActionError.requiresApp
        #else
        try await NarrationManager.shared.handleIncomingFile(file, saveForLater: false)
        #endif
    }
}

struct SaveSharedFileForLaterIntent: AppIntent {
    static let title: LocalizedStringResource = "文件稍后听"
    static let openAppWhenRun = true
    static let isDiscoverable = false
    @Parameter(title: "文件") var file: IntentFile
    @available(iOS 26.0, *) static var supportedModes: IntentModes { .foreground }
    init() {}
    init(file: IntentFile) { self.file = file }
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        try await runInApp()
        return .result(dialog: "已保存到稍后听")
    }
    @MainActor private func runInApp() async throws {
        #if NARRASON_ACTION_EXTENSION
        throw SharedTextActionError.requiresApp
        #else
        try await NarrationManager.shared.handleIncomingFile(file, saveForLater: true)
        #endif
    }
}
