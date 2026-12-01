import ActivityKit
import Foundation

@MainActor
enum ListenLaterActivity {
    /// Called from LiveActivityIntent so iOS permits starting in the background.
    /// Keep this invocation alive through the result display, then end explicitly.
    static func perform(_ operation: () async throws -> Void) async throws {
        let activity = try? Activity<ListenLaterActivityAttributes>.request(
            attributes: .init(requestID: UUID()),
            content: .init(state: .init(phase: .saving), staleDate: Date().addingTimeInterval(120)),
            pushType: nil
        )
        do {
            try await operation()
        } catch {
            let failure = error as NSError
            UserDefaults.standard.set([
                "domain": failure.domain, "code": String(failure.code),
                "message": failure.localizedDescription,
                "time": ISO8601DateFormatter().string(from: Date())
            ], forKey: "Narrason.listenLater.lastFailure")
            await finish(activity, phase: .failed, hint: error is ClipboardNarrationError ? error.localizedDescription : "保存未完成，请查看系统错误提示")
            throw error
        }
        UserDefaults.standard.removeObject(forKey: "Narrason.listenLater.lastFailure")
        await finish(activity, phase: .saved)
    }

    nonisolated private static func finish(_ activity: sending Activity<ListenLaterActivityAttributes>?,
                               phase: ListenLaterActivityAttributes.Phase, hint: String? = nil) async {
        guard let activity else { return }
        let content = ActivityContent<ListenLaterActivityAttributes.ContentState>(
            state: .init(phase: phase, failureHint: hint), staleDate: nil
        )
        await activity.update(content)
        // An ended activity leaves Dynamic Island immediately. Allow time to
        // read the result before ending, without a detached cleanup task.
        try? await Task.sleep(for: .seconds(3))
        await activity.end(content, dismissalPolicy: .after(Date().addingTimeInterval(10)))
    }
}
