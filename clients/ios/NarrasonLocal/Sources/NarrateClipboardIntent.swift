import AppIntents
import Foundation

/// User-triggered background playback. Clipboard access remains subject to
/// system paste authorization; Get Clipboard -> Narrate remains available.
struct NarrateClipboardIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "现在读"
    static let description = IntentDescription("读取刚复制的文字并在后台开始朗读。首次使用可能需要允许粘贴。")
    static let openAppWhenRun = false

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await startNarrationInApp()
        return .result()
    }

    @MainActor
    private func startNarrationInApp() async throws {
        // AudioPlaybackIntent executes in the containing app. Include this type
        // in both targets so WidgetKit and the app register the same action.
        #if NARRASON_CONTROLS_EXTENSION
        throw ClipboardNarrationError.requiresApp
        #else
        try await NarrationManager.shared.startClipboardNarration()
        #endif
    }
}

enum ClipboardNarrationError: LocalizedError {
    case requiresApp
    case noText
    case pasteUnavailable

    var errorDescription: String? {
        switch self {
        case .requiresApp: "请解锁设备并打开 Narrason，以读取剪贴板。"
        case .pasteUnavailable: "控制中心未能取得剪贴板文字或链接。若已允许粘贴，请使用“获取剪贴板 → 稍后读”的快捷指令传入内容。"
        case .noText: "剪贴板中没有可保存的文字，请先复制文字后重试。"
        }
    }
}

/// Runs in the containing app without presenting its UI or starting audio.
struct SaveClipboardForLaterIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "稍后读"
    static let description = IntentDescription("在后台将剪贴板文字保存到稍后读，通过灵动岛显示结果，不播放。")
    static let openAppWhenRun = false

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await saveInApp()
        return .result()
    }

    @MainActor
    private func saveInApp() async throws {
        #if NARRASON_CONTROLS_EXTENSION
        throw ClipboardNarrationError.requiresApp
        #else
        // Capture before ActivityKit changes the system presentation. Preserve
        // an error until the activity can report it, without claiming a save.
        let input: Result<String, Error>
        do { input = .success(try await NarrationManager.shared.clipboardTextForSaving()) }
        catch { input = .failure(error) }
        try await ListenLaterActivity.perform {
            try await NarrationManager.shared.handleIncomingText(input.get(), saveForLater: true)
        }
        #endif
    }
}
