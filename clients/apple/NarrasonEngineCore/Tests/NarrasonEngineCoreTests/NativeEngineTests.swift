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
@Test @MainActor func nativeStreamsBeforeRewriteFinishesAndUsesLatestRules() async throws {
    let transport = FakeTransport(); var earlyAudio = false; var resolved = ""
    let result = try await NativeNarrationEngine(transport: transport).synthesize(request: nativeRequest(), configuration: nativeFixture(), credentials: .init(payAsYouGo: "dummy", tokenPlan: "dummy"), onAccepted: { #expect($0 == 24000) }, onAudio: { _ in earlyAudio = earlyAudio || !transport.textFinished }, onIdentity: { resolved = $0.personaID ?? "" })
    #expect(earlyAudio)
    #expect(result.script == "我是卓克。这是本次讲述。")
    #expect(result.personaID == resolved)
    let body = transport.bodies[0]
    #expect(body["enable_thinking"] == .bool(false))
    #expect(body["input"].array[0]["content"].string.contains("第一人称"))
    #expect(body["input"].array[0]["content"].string.contains("卓克"))
    #expect(!body["input"].array[1]["content"].string.contains("【卓克】"))
    #expect(transport.sockets[0].commands.filter { $0["header", "action"].string == "run-task" }.count == 1)
    #expect(transport.sockets[0].commands.filter { $0["header", "action"].string == "continue-task" }.count == 2)
}
@Test @MainActor func richTagsForceExactlyOneInputWithSSMLFlag() async throws {
    let transport = FakeTransport()
    _ = try await NativeNarrationEngine(transport: transport).synthesize(request: nativeRequest(), configuration: nativeFixture(single: true), credentials: .init(payAsYouGo: "dummy", tokenPlan: ""), onAccepted: { _ in }, onAudio: { _ in })
    let commands = transport.sockets[0].commands
    #expect(commands[0]["payload", "parameters", "enable_ssml"] == .bool(true))
    #expect(commands.filter { $0["header", "action"].string == "continue-task" }.count == 1)
    #expect(commands.allSatisfy { $0["header", "streaming"].string == "duplex" })
}
@Test @MainActor func onlyExplicitQuotaBeforeAudioRestartsWholePipeline() async throws {
    let transport = FakeTransport(); transport.failFirst = .init(code: "Allocated quota exceeded", status: 429)
    _ = try await NativeNarrationEngine(transport: transport).synthesize(request: nativeRequest(), configuration: nativeFixture(automatic: true), credentials: .init(payAsYouGo: "dummy", tokenPlan: "dummy"), onAccepted: { _ in }, onAudio: { _ in })
    #expect(transport.routes == [true, false])
    #expect(transport.sockets.count == 2)
    let ordinary = FakeTransport(); ordinary.failFirst = .init(code: "RateLimit", status: 429)
    await #expect(throws: NativeProviderFailure.self) { _ = try await NativeNarrationEngine(transport: ordinary).synthesize(request: nativeRequest(), configuration: nativeFixture(automatic: true), credentials: .init(payAsYouGo: "dummy", tokenPlan: "dummy"), onAccepted: { _ in }, onAudio: { _ in }) }
    #expect(ordinary.routes == [true])
    let audible = FakeTransport(); audible.failAfterFirstDelta = .init(code: "Allocated quota exceeded", status: 429)
    await #expect(throws: NativeProviderFailure.self) { _ = try await NativeNarrationEngine(transport: audible).synthesize(request: nativeRequest(), configuration: nativeFixture(automatic: true), credentials: .init(payAsYouGo: "dummy", tokenPlan: "dummy"), onAccepted: { _ in }, onAudio: { _ in }) }
    #expect(audible.routes == [true])
}
@Test @MainActor func cancellationClosesSocketAndDoesNotComplete() async throws {
    let transport = FakeTransport(); transport.suspended = true
    let task = Task { @MainActor in try await NativeNarrationEngine(transport: transport).synthesize(request: nativeRequest(), configuration: nativeFixture(), credentials: .init(payAsYouGo: "dummy", tokenPlan: ""), onAccepted: { _ in }, onAudio: { _ in Issue.record("Cancelled task emitted audio") }) }
    for _ in 0..<100 where transport.bodies.isEmpty { await Task.yield() }
    if transport.bodies.isEmpty { _ = try await task.value; Issue.record("No provider request"); return }
    task.cancel()
    do { _ = try await task.value; Issue.record("Cancellation completed successfully") } catch is CancellationError {} catch { Issue.record("Unexpected cancellation error") }
    #expect(transport.sockets.allSatisfy { $0.closed })
}
@Test @MainActor func longDocumentsUseParagraphUnitsWithoutLosingText() {
    let input = String(repeating: "甲", count: 11000) + "\n\n# 下一章\n\n" + String(repeating: "乙", count: 13000)
    let units = NativeNarrationEngine.chapters(input)
    #expect(units.count > 1)
    #expect(units.allSatisfy { $0.count <= 12000 })
    #expect(units.joined().filter { $0 == "甲" || $0 == "乙" }.count == 24000)
}

@Test @MainActor func fragmentedTitleNeverEntersSpeech() {
    let parser = NativeTitleBuffer(enabled: true)
    #expect(parser.append("<narrason-") == "")
    #expect(parser.append("title>文章标题</narrason-") == "")
    #expect(parser.append("title>\n我是卓克。") == "我是卓克。")
    #expect(parser.title == "文章标题")
    #expect(parser.append("继续讲述。") == "继续讲述。")
    #expect(parser.finish().isEmpty)
}


@Test func explicitProviderSignalsAreRequiredForFallback() throws {
    let unpurchased = Data(#"{"code":"403","message":"AccessDenied.Unpurchased"}"#.utf8)
    #expect(NativeProviderFailure.parse(unpurchased).allowsPaidFallback)
    let rateLimit = Data(#"{"code":"Throttling","message":"Too many requests"}"#.utf8)
    #expect(!NativeProviderFailure.parse(rateLimit, status: 429).allowsPaidFallback)
    let invalidKey = Data(#"{"code":"InvalidApiKey","message":"AccessDenied.Unpurchased"}"#.utf8)
    #expect(!NativeProviderFailure.parse(invalidKey, status: 401).allowsPaidFallback)
}
@Test @MainActor func tagClassificationAndNoMatchUseConfiguredPersonas() async throws {
    var config = nativeFixture()
    var readers = config.value["personas"].array
    readers[0]["tags"] = .array([.string("科技")])
    var other = readers[0]
    other["id"] = .string("other-reader"); other["name"] = .string("小Lin"); other["tags"] = .array([.string("财经")])
    readers.append(other); config.value["personas"] = .array(readers)
    let transport = FakeTransport(); transport.classification = "other-reader"
    let selected = try await NativeNarrationEngine(transport: transport).synthesize(request: nativeRequest("财经文章，正文提到【卓克】但这不是开头人物标记。"), configuration: config, credentials: .init(payAsYouGo: "dummy", tokenPlan: ""), onAccepted: { _ in }, onAudio: { _ in })
    #expect(selected.personaID == "other-reader")
    let unmatched = FakeTransport(); unmatched.classification = "none"
    let fallback = try await NativeNarrationEngine(transport: unmatched).synthesize(request: nativeRequest("没有匹配标签的内容。"), configuration: config, credentials: .init(payAsYouGo: "dummy", tokenPlan: ""), onAccepted: { _ in }, onAudio: { _ in })
    #expect(fallback.personaID == config.defaultReaderID)
}

@Test func ssePreservesBlankEventBoundariesAndUnicode() throws {
    // This is the framing lost by URLSession.AsyncBytes.lines.
    let source = ": keepalive\r\nevent: response.output_text.delta\r\ndata: {\"type\":\"response.output_text.delta\",\"delta\":\"你好。\"}\r\n\r\ndata: {\"type\":\"response.completed\"}\n\ndata: [DONE]\n\n"
    var parser = NativeSSEParser()
    var events: [String] = []
    for byte in source.utf8 { if let event = try parser.append(byte) { events.append(event) } }
    #expect(try parser.finish() == nil)
    #expect(events.count == 3)
    #expect(try JSONDecoder().decode(TerminalConfigurationValue.self, from: Data(events[0].utf8))["delta"].string == "你好。")
    #expect(try JSONDecoder().decode(TerminalConfigurationValue.self, from: Data(events[1].utf8))["type"].string == "response.completed")
    #expect(events[2] == "[DONE]")
}

@Test func sseSupportsMultilineDataAndFinalEventWithoutDelimiter() throws {
    var parser = NativeSSEParser()
    for byte in "data: {\n: comment\ndata: \"type\": \"response.completed\"}".utf8 {
        #expect(try parser.append(byte) == nil)
    }
    #expect(try parser.finish() == "{\n\"type\": \"response.completed\"}")
    #expect(try parser.finish() == nil)
}
