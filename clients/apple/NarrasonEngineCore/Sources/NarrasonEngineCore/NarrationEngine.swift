import Foundation

public protocol NarrationEngine: Sendable {
    func events(for request: NarrationRequestSnapshot) async -> AsyncStream<NarrationEvent>
    func cancel(requestID: UUID) async
}

/// Select once before starting a request. Implementations must never silently
/// switch to a remote backend or repeat a paid generation on transport failure.
public protocol NarrationBackend: NarrationEngine {
    var kind: NarrationBackendKind { get }
}
