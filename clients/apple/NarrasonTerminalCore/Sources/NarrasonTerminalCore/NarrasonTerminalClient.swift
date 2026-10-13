import Foundation

public enum TerminalCancellationReason: String, Sendable {
    case userCancelled = "user_cancelled"
    case pauseTimeout = "pause_timeout"
    case superseded
    case clientDisconnected = "client_disconnected"
}

public final class TerminalCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var storedReason: TerminalCancellationReason = .clientDisconnected

    public init() {}

    public func cancel(_ reason: TerminalCancellationReason) {
        lock.lock()
        storedReason = reason
        lock.unlock()
    }

    fileprivate var reason: TerminalCancellationReason {
        lock.lock()
        defer { lock.unlock() }
        return storedReason
    }
}

public struct NarrasonTerminalClient: Sendable {
    public let serviceURL: URL

    public init(serviceURL: URL) {
        self.serviceURL = Self.normalizedServiceURL(serviceURL)
    }

    public func health() async throws -> TerminalHealth {
        try await get(path: NarrasonTerminalContract.healthPath, as: TerminalHealth.self)
    }

    public func configuration() async throws -> TerminalConfiguration {
        let readers = try await TerminalReaderService(serviceURL: serviceURL).availableConfiguration()
        guard let snapshot = readers.terminalConfiguration else { throw NarrasonTerminalError.invalidResponse }
        return snapshot
    }

    @MainActor
    public func synthesizeStreaming(
        request: TerminalSpeechRequest,
        cancellation: TerminalCancellation = TerminalCancellation(),
        onAccepted: (Int) throws -> Void,
        onProgress: (TerminalProgress) -> Void,
        onScript: (String) -> Void,
        onAudio: (Data) throws -> Void,
        onTitle: (String) -> Void = { _ in },
        onIdentity: (TerminalPlayerIdentity) -> Void = { _ in },
        isFavorite: () -> Bool = { false }
    ) async throws -> TerminalStreamingCompletion {
        let recording = TerminalHistoryRecording()
        let task = URLSession.shared.webSocketTask(with: try streamURL())
        task.resume()
        guard let requestText = String(data: try JSONEncoder().encode(request), encoding: .utf8) else {
            throw NarrasonTerminalError.invalidResponse
        }
        return try await withTaskCancellationHandler {
            do {
                try Task.checkCancellation()
                try await task.send(.string(requestText))
                while true {
                    try Task.checkCancellation()
                    switch try await task.receive() {
                case .data(let data):
                    recording.append(data)
                    try onAudio(data)
                case .string(let text):
                    let envelope = try JSONDecoder().decode(TerminalStreamEnvelope.self, from: Data(text.utf8))
                    switch envelope.type {
                    case "accepted":
                        guard envelope.format == NarrasonTerminalContract.audioFormat,
                              let sampleRate = envelope.sampleRate,
                              sampleRate > 0 else {
                            throw NarrasonTerminalError.service("服务没有接受 PCM 实时音频。")
                        }
                        recording.sampleRate = sampleRate
                        try onAccepted(sampleRate)
                    case "progress":
                        if let stage = envelope.stage,
                           let current = envelope.current,
                           let total = envelope.total,
                           let elapsedMs = envelope.elapsedMs {
                            onProgress(TerminalProgress(
                                stage: stage,
                                current: current,
                                total: total,
                                elapsedMs: elapsedMs,
                                textStats: envelope.progressTextStats ?? envelope.textStats
                            ))
                        }
                    case "script":
                        if let text = envelope.text { recording.script += text; onScript(text) }
                    case "metadata", "title":
                        if let identity = envelope.playerIdentity { onIdentity(identity) }
                        if let title = envelope.displayTitle, !title.isEmpty { recording.title = title; onTitle(title) }
                    case "completed":
                        try Task.checkCancellation()
                        task.cancel(with: .normalClosure, reason: nil)
                        if let title = envelope.displayTitle { recording.title = title }
                        var completion = TerminalStreamingCompletion(historyID: recording.id, iconName: envelope.iconName, timings: envelope.timings, textStats: envelope.textStats, displayTitle: envelope.displayTitle, personaID: envelope.persona, effectiveSpeed: envelope.effectiveSpeed, effectiveCompression: envelope.effectiveCompression)
                        completion.historySaveError = recording.finish(request: request, statistics: envelope.textStats, resolvedPersonaID: envelope.persona, effectiveSpeed: envelope.effectiveSpeed, effectiveCompression: envelope.effectiveCompression, iconName: envelope.iconName, isFavorite: isFavorite())
                        return completion
                    case "error":
                        throw NarrasonTerminalError.service(envelope.error?.message ?? "实时语音生成失败。")
                    default:
                        continue
                    }
                @unknown default:
                    throw NarrasonTerminalError.invalidResponse
                    }
                }
            } catch {
                // URLSession reports a raw NSError when receive() is unblocked by
                // close/cancel. The terminal contract treats that as cancellation.
                if Task.isCancelled { throw CancellationError() }
                throw error
            }
        } onCancel: {
            task.cancel(with: .goingAway, reason: Data(cancellation.reason.rawValue.utf8))
        }
    }

    public static func normalizedServiceURL(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        if components.scheme == "ws" { components.scheme = "http" }
        if components.scheme == "wss" { components.scheme = "https" }
        if components.path == "/ws" || components.path == NarrasonTerminalContract.streamPath {
            components.path = ""
        }
        components.query = nil
        components.fragment = nil
        return components.url ?? url
    }

    private func streamURL() throws -> URL {
        guard var components = URLComponents(url: serviceURL, resolvingAgainstBaseURL: false) else {
            throw NarrasonTerminalError.invalidResponse
        }
        components.scheme = components.scheme == "https" ? "wss" : "ws"
        components.path = NarrasonTerminalContract.streamPath
        guard let url = components.url else { throw NarrasonTerminalError.invalidResponse }
        return url
    }

    private func get<Value: Decodable>(path: String, as type: Value.Type) async throws -> Value {
        var request = URLRequest(url: serviceURL.appending(path: path))
        request.timeoutInterval = 5
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NarrasonTerminalError.service("Narrason 服务连接失败。")
        }
        return try JSONDecoder().decode(Value.self, from: data)
    }
}

public enum NarrasonTerminalError: LocalizedError, Sendable {
    case invalidResponse
    case service(String)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse: "服务返回了无法识别的响应。"
        case .service(let message): message
        }
    }
}
