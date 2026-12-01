import Foundation
import NarrasonTerminalCore
import Testing

@testable import NarrasonEngineCore

private final class StubProtocol: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) static var replies: [(Int, String)] = []
  nonisolated(unsafe) static var requests: [URLRequest] = []
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    Self.requests.append(request)
    let reply = Self.replies.removeFirst()
    client?.urlProtocol(
      self,
      didReceive: HTTPURLResponse(
        url: request.url!, statusCode: reply.0, httpVersion: nil,
        headerFields: [
          "Content-Type": reply.1.hasPrefix("data:") ? "text/event-stream" : "application/json"
        ])!, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(reply.1.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}
@Suite(.serialized) struct NativeTransportTests {
  @MainActor private func fixture(_ replies: [(Int, String)]) -> AlibabaNativeTransport {
    StubProtocol.replies = replies
    StubProtocol.requests = []
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [StubProtocol.self]
    return AlibabaNativeTransport(session: URLSession(configuration: config))
  }
  private static let success =
    "data: {\"type\":\"response.output_text.delta\",\"delta\":\"正常。\"}\n\ndata: {\"type\":\"response.completed\",\"response\":{\"id\":\"resp_test\",\"usage\":{\"input_tokens\":10,\"output_tokens\":2,\"total_tokens\":12}}}\n\n"
  @Test @MainActor func transientStatusRetriesBeforeTextAndExtractsMetadata() async throws {
    let transport = fixture([(503, "{}"), (200, Self.success)])
    var text = ""
    let result = try await transport.response(body: .object([:]), key: "fake", tokenPlan: false) {
      text += $0
    }
    #expect(text == "正常。")
    #expect(result.responseID == "resp_test")
    #expect(result.usage["total_tokens"].number == 12)
    #expect(StubProtocol.requests.count == 2)
    #expect(
      StubProtocol.requests[0].value(forHTTPHeaderField: "x-dashscope-session-cache") == "enable")
  }
  @Test @MainActor func explicitQuotaAndInvalidCredentialsNeverRetry() async throws {
    for status in [401, 429, 403] {
      let payload =
        status == 429
        ? #"{"message":"Allocated quota exceeded"}"#
        : status == 403 ? #"{"code":"AccessDenied.Unpurchased"}"# : #"{"code":"InvalidApiKey"}"#
      let transport = fixture([(status, payload)])
      await #expect(throws: NativeProviderFailure.self) {
        _ = try await transport.response(body: .object([:]), key: "fake", tokenPlan: true) { _ in }
      }
      #expect(StubProtocol.requests.count == 1)
    }
  }
  @Test @MainActor func incompleteStreamAfterTextNeverRetries() async throws {
    let transport = fixture([
      (200, "data: {\"type\":\"response.output_text.delta\",\"delta\":\"已播放。\"}\n\n")
    ])
    var text = ""
    await #expect(throws: NativeProviderFailure.self) {
      _ = try await transport.response(body: .object([:]), key: "fake", tokenPlan: false) {
        text += $0
      }
    }
    #expect(text == "已播放。")
    #expect(StubProtocol.requests.count == 1)
  }
  @Test @MainActor func jsonCompatibilityResponseRetainsUsageAndDetectsIncomplete() async throws {
    let transport = fixture([
      (
        200,
        #"{"id":"json_response","status":"completed","usage":{"total_tokens":8},"output":[{"content":[{"type":"output_text","text":"兼容响应。"}]}]}"#
      )
    ])
    var text = ""
    let result = try await transport.response(body: .object([:]), key: "fake", tokenPlan: false) {
      text += $0
    }
    #expect(text == "兼容响应。")
    #expect(result.responseID == "json_response")
    #expect(result.usage["total_tokens"].number == 8)
    let incomplete = fixture([(200, #"{"status":"incomplete","output":[]}"#)])
    await #expect(throws: NativeProviderFailure.self) {
      _ = try await incomplete.response(body: .object([:]), key: "fake", tokenPlan: false) { _ in
        Issue.record("Incomplete response escaped")
      }
    }
  }

}
