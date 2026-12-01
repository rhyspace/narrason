import Foundation
import Testing
import NarrasonTerminalCore
@testable import NarrasonEngineCore

private func nativeFixture(single: Bool = false, automatic: Bool = false) -> TerminalReaderConfiguration {
    var reader = TerminalEditableReader(value: .object([:])).copyAsNewReader().value
    reader["name"] = .string("卓克")
    reader["language", "targetRatio"] = .number(0.8)
    reader["language", "emotionTagsEnabled"] = .bool(single)
    reader["language", "vocalizationTagsEnabled"] = .bool(false)
    var sounds = reader["voice", "identities"].array
    sounds[0]["flashVoiceId"] = .string("fixture-flash")
    sounds[0]["plusVoiceId"] = .string("fixture-plus")
    reader["voice", "identities"] = .array(sounds)
    return .init(value: .object([
        "version": .number(3), "activePersonaId": reader["id"], "personas": .array([reader]),
        "engine": .object(["defaultModel": .string(automatic ? "narrason-auto" : "qwen-audio-3.0-tts-flash")]),
        "provider": .object(["billingMode": .string(automatic ? "auto" : "payg"), "llmModel": .string("fixture-model"), "llmThinking": .bool(false)]),
        "output": .object(["realtimeSampleRate": .number(24000)]), "server": .object(["synthesisMode": .string("duplex")]),
        "oralization": .object(["rules": .array([.object(["id": .string("first-person"), "subject": .string("第一人称"), "handling": .string("以第一人称说，并介绍自己名字")])])])
    ]))
}
@MainActor private final class FakeSocket: NativeSynthesisConnection {
    var commands: [TerminalConfigurationValue] = []
    var queue: [NativeProviderFrame] = []
    var waiting: CheckedContinuation<NativeProviderFrame, Error>?
    var closed = false
    var id = ""
    func emit(_ frame: NativeProviderFrame) { if let waiting { self.waiting = nil; waiting.resume(returning: frame) } else { queue.append(frame) } }
    func event(_ name: String) { emit(.event(.object(["header": .object(["task_id": .string(id), "event": .string(name)])]))) }
    func send(_ value: TerminalConfigurationValue) async throws {
        try Task.checkCancellation()
        commands.append(value); id = value["header", "task_id"].string
        switch value["header", "action"].string {
        case "run-task": event("task-started")
        case "continue-task": emit(.audio(Data([0, 0, 1, 0]))); await Task.yield()
        case "finish-task": event("task-finished")
        default: break
        }
    }
    func receive() async throws -> NativeProviderFrame {
        if !queue.isEmpty { return queue.removeFirst() }
        if closed { throw CancellationError() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiting = $0 }
        } onCancel: { Task { @MainActor in self.close() } }
    }
    func close() { closed = true; waiting?.resume(throwing: CancellationError()); waiting = nil }
}
@MainActor private final class FakeTransport: NativeProviderTransport {
    var sockets: [FakeSocket] = []
    var bodies: [TerminalConfigurationValue] = []
    var routes: [Bool] = []
    var failFirst: NativeProviderFailure?
    var failAfterFirstDelta: NativeProviderFailure?
    var classification: String?
    var textFinished = false
    var suspended = false
    func connect(key: String, tokenPlan: Bool) -> any NativeSynthesisConnection { let socket = FakeSocket(); sockets.append(socket); return socket }
    func text(body: TerminalConfigurationValue, key: String, tokenPlan: Bool, onDelta: @MainActor (String) async throws -> Void) async throws {
        bodies.append(body); routes.append(tokenPlan)
        if body["input"].array[0]["content"].string.contains("根据全文内容仅使用"), let classification { try await onDelta(classification); return }
        if suspended { try await Task.sleep(for: .seconds(60)) }
        if bodies.count == 1, let failFirst { throw failFirst }
        try await onDelta("我是卓克。")
        for _ in 0..<10 { await Task.yield() }
        if let failAfterFirstDelta { throw failAfterFirstDelta }
        try await onDelta("这是本次讲述。")
        textFinished = true
    }
}
private func nativeRequest(_ text: String = "【卓克】请用第一人称讲述这篇文章。") -> TerminalSpeechRequest {
    .init(input: text, voice: "auto", oralizationRatio: nil, speed: nil, terminalId: "ios-local-test")
}

@Test @MainActor func auditExplicitPersonaShouldBeatMarker() async throws {
    var config = nativeFixture()
    let first = config.readers[0]
    var second = first.copyAsNewReader()
    second.id = "explicit-reader"
    second.setText(.name, "明确选择的人物")
    second.sounds = first.sounds
    second.activeSoundID = first.activeSoundID
    config.readers = [first, second]
    let request = TerminalSpeechRequest(input: "【卓克】测试正文。", voice: second.id, oralizationRatio: nil, speed: nil, terminalId: "audit")
    let result = try await NativeNarrationEngine(transport: FakeTransport()).synthesize(request: request, configuration: config, credentials: .init(payAsYouGo: "dummy", tokenPlan: "dummy"), onAccepted: { _ in }, onAudio: { _ in })
    #expect(result.personaID == second.id)
}
@Test @MainActor func auditMarkerInFirst100CharactersShouldRoute() async throws {
    var config = nativeFixture()
    let first = config.readers[0]
    var second = first.copyAsNewReader()
    second.id = "default-reader"
    second.setText(.name, "默认人物")
    second.sounds = first.sounds
    second.activeSoundID = first.activeSoundID
    config.readers = [first, second]
    config.defaultReaderID = second.id
    let result = try await NativeNarrationEngine(transport: FakeTransport()).synthesize(request: nativeRequest("文章说明：【卓克】测试正文。"), configuration: config, credentials: .init(payAsYouGo: "dummy", tokenPlan: "dummy"), onAccepted: { _ in }, onAudio: { _ in })
    #expect(result.personaID == first.id)
}
@Test @MainActor func auditDisabledModelMustBeRejectedBeforeNetwork() async throws {
    var config = nativeFixture()
    config.value["provider", "enabledModels"] = .array([.string("qwen-audio-3.0-tts-plus")])
    let transport = FakeTransport()
    do {
        _ = try await NativeNarrationEngine(transport: transport).synthesize(request: nativeRequest(), configuration: config, credentials: .init(payAsYouGo: "dummy", tokenPlan: "dummy"), onAccepted: { _ in }, onAudio: { _ in })
    } catch { }
    #expect(transport.sockets.isEmpty)
}
