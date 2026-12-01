import ActivityKit
import Foundation

/// No article text or library paths leave the app through the activity state.
struct ListenLaterActivityAttributes: ActivityAttributes, Sendable {
    enum Phase: String, Codable, Hashable, Sendable {
        case saving, saved, failed

        var title: String {
            switch self {
            case .saving: "正在保存到稍后读"
            case .saved: "已保存到稍后读"
            case .failed: "稍后读保存失败"
            }
        }

        var symbol: String {
            switch self {
            case .saving: "clock"
            case .saved: "checkmark.circle.fill"
            case .failed: "exclamationmark.circle.fill"
            }
        }
    }

    struct ContentState: Codable, Hashable, Sendable {
        var phase: Phase
        var failureHint: String? = nil
    }

    var requestID: UUID
}
