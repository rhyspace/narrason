import AppIntents
import Foundation

/// A separate, explicitly user-triggered clipboard action. The original text
/// intent remains non-opening for Get Clipboard -> Narrate with Narrason.
struct NarrateClipboardIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "朗读剪贴板"
    static let description = IntentDescription("打开 Narrason，读取刚复制的文字并立即开始朗读。首次使用可能需要允许粘贴。")
    static let openAppWhenRun = true

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground }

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

    var errorDescription: String? {
        switch self {
        case .requiresApp: "请解锁设备并打开 Narrason，以读取剪贴板。"
        case .noText: "剪贴板中没有可朗读的文字，或尚未允许 Narrason 粘贴。请先复制文字并允许粘贴，再试一次。"
        }
    }
}
