import AppIntents
import AppKit

@available(macOS 26.0, *)
struct NarrateClipboardControlIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "现在读"
    static let description = IntentDescription("读取刚复制的文字并在后台开始朗读。")
    static let openAppWhenRun = false
    static var supportedModes: IntentModes { .background }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if NARRASON_CONTROLS_EXTENSION
        throw NSError(domain: "NarrasonControl", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "请打开 Narrason 后重试。"])
        #else
        guard let delegate = NSApp.delegate as? LocalMacAppDelegate else {
            throw NSError(domain: "NarrasonControl", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Narrason 尚未准备好，请稍后重试。"])
        }
        try await delegate.narrateClipboardFromControl()
        #endif
        return .result()
    }
}

/// Compile the same identity into the host and its control extension. The system
/// executes AudioPlaybackIntent in the host, which owns library access and UI.
@available(macOS 26.0, *)
struct SaveClipboardForLaterControlIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "稍后读"
    static let description = IntentDescription("将剪贴板文字保存到 Narrason 的稍后读列表，不播放。")
    static let openAppWhenRun = true
    static var supportedModes: IntentModes { .foreground }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        do { try saveInApp() }
        catch {
            let failure = error as NSError
            UserDefaults.standard.set([
                "domain": failure.domain, "code": String(failure.code),
                "message": failure.localizedDescription,
                "time": ISO8601DateFormatter().string(from: Date())
            ], forKey: "Narrason.listenLater.lastFailure")
            throw error
        }
        UserDefaults.standard.removeObject(forKey: "Narrason.listenLater.lastFailure")
        return .result(dialog: "已保存到稍后读")
    }

    @MainActor
    private func saveInApp() throws {
        #if NARRASON_CONTROLS_EXTENSION
        throw NSError(domain: "NarrasonControl", code: 1,
            userInfo: [NSLocalizedDescriptionKey: "请打开 Narrason 后重试。"])
        #else
        guard let delegate = NSApp.delegate as? LocalMacAppDelegate else {
            throw NSError(domain: "NarrasonControl", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Narrason 尚未准备好，请稍后重试。"])
        }
        try delegate.saveClipboardForLaterFromControl()
        #endif
    }
}
