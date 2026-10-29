import Foundation

/// Explicit future adapter only. No endpoint, credentials or automatic fallback.
public struct LegacyRemoteBackend: NarrationBackend {
    public let kind = NarrationBackendKind.legacyRemote
    public init() {}

    public func events(for request: NarrationRequestSnapshot) async -> AsyncStream<NarrationEvent> {
        AsyncStream { continuation in
            continuation.yield(.init(requestID: request.requestID, payload: .error(.init(
                code: .legacyRemoteNotImplemented, message: "旧远端适配器尚未实现；未连接 Node 服务。"
            ))))
            continuation.finish()
        }
    }

    public func cancel(requestID: UUID) async {}
}
