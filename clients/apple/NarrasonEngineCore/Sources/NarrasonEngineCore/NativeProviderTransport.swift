import Foundation
import NarrasonTerminalCore

public struct NativeProviderFailure: LocalizedError, Sendable {
    public let code: String
    public let status: Int
    public init(code: String, status: Int = 0) { self.code = code; self.status = status }
    public var errorDescription: String? { "阿里云请求失败（\(status) · \(code)）。" }
    public var allowsPaidFallback: Bool {
        (status == 429 && code == "Allocated quota exceeded") || (status == 403 && code == "AccessDenied.Unpurchased")
    }
    static func parse(_ data: Data, status: Int = 0) -> Self {
        let json = (try? JSONDecoder().decode(TerminalConfigurationValue.self, from: data)) ?? .null
        let code = json["code"].string.isEmpty ? json["error", "code"].string : json["code"].string
        let message = json["message"].string.isEmpty ? json["error", "message"].string : json["message"].string
        if (code == "AccessDenied.Unpurchased" || message.contains("AccessDenied.Unpurchased")) && (status == 0 || status == 403) { return .init(code: "AccessDenied.Unpurchased", status: status == 0 ? 403 : status) }
        if message.localizedCaseInsensitiveContains("Allocated quota exceeded") && (status == 0 || status == 429) {
            return .init(code: "Allocated quota exceeded", status: status == 0 ? 429 : status)
        }
        // Never echo provider payloads, prompts, authorization or arbitrary messages.
        let safe = code.range(of: "^[A-Za-z0-9_.-]{1,100}$", options: .regularExpression) != nil ? code : "ProviderError"
        return .init(code: safe, status: status)
    }
}

public enum NativeProviderFrame: Sendable { case audio(Data), event(TerminalConfigurationValue) }

@MainActor public protocol NativeSynthesisConnection: AnyObject, Sendable {
    func send(_ value: TerminalConfigurationValue) async throws
    func receive() async throws -> NativeProviderFrame
    func close()
}
@MainActor public protocol NativeProviderTransport: Sendable {
    func text(body: TerminalConfigurationValue, key: String, tokenPlan: Bool,
              onDelta: @MainActor (String) async throws -> Void) async throws
    func connect(key: String, tokenPlan: Bool) -> any NativeSynthesisConnection
}

@MainActor public struct AlibabaNativeTransport: NativeProviderTransport {
    public init() {}
    public func text(body: TerminalConfigurationValue, key: String, tokenPlan: Bool,
                     onDelta: @MainActor (String) async throws -> Void) async throws {
        let host = tokenPlan ? "token-plan.cn-beijing.maas.aliyuncs.com" : "dashscope.aliyuncs.com"
        var request = URLRequest(url: URL(string: "https://\(host)/compatible-mode/v1/responses")!, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(body)
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let response = response as? HTTPURLResponse else { throw NativeProviderFailure(code: "InvalidResponse") }
        guard (200..<300).contains(response.statusCode) else {
            var data = Data()
            for try await byte in bytes { if data.count < 65536 { data.append(byte) } else { break } }
            throw NativeProviderFailure.parse(data, status: response.statusCode)
        }
        var complete = false
        var extracted = false
        var payload = ""
        func consume() async throws {
            guard !payload.isEmpty, payload != "[DONE]" else { payload = ""; return }
            let value: TerminalConfigurationValue
            do { value = try JSONDecoder().decode(TerminalConfigurationValue.self, from: Data(payload.utf8)) }
            catch { throw NativeProviderFailure(code: "InvalidTextStreamEvent") }
            payload = ""
            switch value["type"].string {
            case "response.output_text.delta": try await onDelta(value["delta"].string)
            case "response.completed":
                complete = true
                let response = value["response"]
                extracted = extracted || (response["usage", "x_tools", "web_extractor", "count"].number ?? 0) > 0 || response["output"].array.contains { $0["type"].string == "web_extractor_call" }
            case "response.output_item.added", "response.output_item.done":
                extracted = extracted || value["item", "type"].string == "web_extractor_call"
            case "response.failed", "error": throw NativeProviderFailure.parse(try JSONEncoder().encode(value["response", "error"] == .null ? value : value["response"]))
            default: break
            }
        }
        // AsyncLineSequence drops empty lines, which are the SSE event delimiter.
        // Parse bytes so events remain separate and deltas reach TTS immediately.
        var events = NativeSSEParser()
        for try await byte in bytes {
            try Task.checkCancellation()
            if let event = try events.append(byte) { payload = event; try await consume() }
        }
        if let event = try events.finish() { payload = event; try await consume() }
        guard complete else { throw NativeProviderFailure(code: "IncompleteTextStream") }
        if body["tools"].array.contains(where: { $0["type"].string == "web_extractor" }), !extracted { throw NativeProviderFailure(code: "WebExtractionNotConfirmed") }
    }
    public func connect(key: String, tokenPlan: Bool) -> any NativeSynthesisConnection {
        let host = tokenPlan ? "token-plan.cn-beijing.maas.aliyuncs.com" : "dashscope.aliyuncs.com"
        var request = URLRequest(url: URL(string: "wss://\(host)/api-ws/v1/inference")!, timeoutInterval: 45)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        return AlibabaConnection(request: request)
    }
}
@MainActor private final class AlibabaConnection: NativeSynthesisConnection {
    let socket: URLSessionWebSocketTask
    private var started = false
    init(request: URLRequest) { socket = URLSession.shared.webSocketTask(with: request); socket.resume() }
    func send(_ value: TerminalConfigurationValue) async throws {
        try Task.checkCancellation()
        try await socket.send(.string(String(decoding: JSONEncoder().encode(value), as: UTF8.self)))
    }
    func receive() async throws -> NativeProviderFrame {
        let deadline = started ? 180 : 45
        let timeout = Task { @MainActor [socket] in
            do { try await Task.sleep(for: .seconds(deadline)) } catch { return }
            socket.cancel(with: .goingAway, reason: nil)
        }
        defer { timeout.cancel() }
        return try await withTaskCancellationHandler {
            switch try await socket.receive() {
            case .data(let data): return .audio(data)
            case .string(let text):
                let value = try JSONDecoder().decode(TerminalConfigurationValue.self, from: Data(text.utf8))
                if value["header", "event"].string == "task-started" { started = true }
                return .event(value)
            @unknown default: throw NativeProviderFailure(code: "InvalidFrame")
            }
        } onCancel: { [socket] in socket.cancel(with: .goingAway, reason: nil) }
    }
    func close() { socket.cancel(with: .normalClosure, reason: nil) }
}
