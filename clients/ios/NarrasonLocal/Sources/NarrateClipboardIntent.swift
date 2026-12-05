import AppIntents
import Foundation
import OSLog
import SwiftUI

/// User-triggered background playback. Clipboard access remains subject to
/// system paste authorization; Get Clipboard -> Narrate remains available.
struct NarrateClipboardIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "现在读"
    static let description = IntentDescription("读取刚复制的文字并在后台开始朗读。首次使用可能需要允许粘贴。")
    static let openAppWhenRun = false

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        ClipboardControlDiagnostics.record("现在读：已收到系统操作")
        do {
            try await startNarrationInApp()
            ClipboardControlDiagnostics.record("现在读：已开始播放")
        } catch {
            ClipboardControlDiagnostics.failure("现在读", error: error)
            throw error
        }
        // Declare system output explicitly. An App-only alert is invisible when
        // Control Center invokes this action without presenting our scene.
        return .result(dialog: "已开始朗读", view: Text("已开始朗读").font(.headline))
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
        case .requiresApp: "系统未将操作交给 Narrason 后台。请在控制中心使用“快捷指令”，选择“获取剪贴板 → 现在读”或“获取剪贴板 → 稍后读”的工作流。"
        case .pasteUnavailable: "系统未向 Narrason 提供剪贴板内容，无法据此判断是空内容、后台限制还是粘贴授权问题。设置中没有“从其他 App 粘贴”这一项也不代表已拒绝授权。可在控制中心添加“快捷指令”，选择包含“获取剪贴板 → 现在读”或“获取剪贴板 → 稍后读”的工作流。无需切入 Narrason。"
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
    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        ClipboardControlDiagnostics.record("稍后读：已收到系统操作")
        do {
            try await saveInApp()
            ClipboardControlDiagnostics.record("稍后读：已保存")
        } catch {
            ClipboardControlDiagnostics.failure("稍后读", error: error)
            throw error
        }
        return .result(dialog: "已保存到稍后读", view: Text("已保存到稍后读").font(.headline))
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

/// Latest execution checkpoint only. Never retain clipboard text or credentials.
/// The settings page reads the containing app's checkpoint. Extension-side
/// routing failures are available in the unified log under the same category.
enum ClipboardControlDiagnostics {
    static let resultKey = "Narrason.clipboardControl.lastResult"
    private static let logger = Logger(subsystem: "com.narrason.ios.local", category: "ClipboardControl")

    static func record(_ stage: String) {
        let time = Date.now.formatted(date: .numeric, time: .standard)
        UserDefaults.standard.set("\(time) · \(stage)", forKey: resultKey)
        logger.notice("\(stage, privacy: .public)")
    }

    static func failure(_ action: String, error: Error) {
        let reason: String
        switch error {
        case ClipboardNarrationError.requiresApp: reason = "系统未交给 Narrason 后台执行"
        case ClipboardNarrationError.pasteUnavailable: reason = "系统未提供剪贴板内容"
        case ClipboardNarrationError.noText: reason = "剪贴板没有文字"
        case is CancellationError: reason = "操作已取消"
        default: reason = "执行失败（\((error as NSError).domain) / \((error as NSError).code)）"
        }
        record("\(action)：\(reason)")
    }
}
