import Foundation
import Testing
@testable import NarrasonEngineCore

private func fixture(input: String = "离线骨架检查。", version: Int = 1) -> NarrationRequestSnapshot {
    .init(libraryID: UUID(), semanticsVersion: version, configuration: .init(
        revision: "fixture-p1", defaultPersonaID: "fixture",
        personaCandidates: [.init(personaUUID: UUID(), voice: "fixture", tags: [], compression: 0.6, speed: 1)],
        textModelID: "unconfigured", speechModelID: "unconfigured",
        routing: .payAsYouGo, credentials: []
    ), input: input)
}

private func collect(_ stream: AsyncStream<NarrationEvent>) async -> [NarrationEvent] {
    var events: [NarrationEvent] = []
    for await event in stream { events.append(event) }
    return events
}

@Test func snapshotRoundTripPreservesAutomaticOverridesAndReferences() throws {
    let request = fixture()
    let decoded = try JSONDecoder().decode(NarrationRequestSnapshot.self, from: JSONEncoder().encode(request))
    #expect(decoded == request)
    #expect(decoded.overrides == NarrationOverrides())
    #expect(decoded.configuration.credentials.isEmpty)
}

@Test func localProbeEndsHonestlyWithoutAudioOrCompletion() async {
    let request = fixture()
    let backend: any NarrationBackend = LocalEngineBackend()
    let events = await collect(backend.events(for: request))
    #expect(events.map(\.requestID).allSatisfy { $0 == request.requestID })
    #expect(events.map(\.payload) == [
        .accepted(backend: .local), .progress(stage: .preparing, semanticChunkIndex: nil),
        .error(.init(code: .localEngineNotImplemented,
                     message: "本地引擎壳已接通；人物路由、口播改写和 Qwen TTS 尚未实现。本次未生成音频。")),
    ])
}

@Test func cancellationIsScopedAndFinishesStream() async {
    let backend = LocalEngineBackend()
    let first = fixture()
    let second = fixture()
    let firstStream = await backend.events(for: first)
    let secondStream = await backend.events(for: second)
    await backend.cancel(requestID: first.requestID)
    let firstEvents = await collect(firstStream)
    let secondEvents = await collect(secondStream)
    guard case .error(let cancelled) = firstEvents.last?.payload,
          case .error(let stub) = secondEvents.last?.payload else {
        Issue.record("Both streams must end with a typed terminal event")
        return
    }
    #expect(cancelled.code == .cancelled)
    #expect(stub.code == .localEngineNotImplemented)
}

@Test func duplicateDoesNotReplaceActiveRun() async {
    let backend = LocalEngineBackend()
    let request = fixture()
    let original = await backend.events(for: request)
    let duplicate = await collect(backend.events(for: request))
    guard case .error(let error) = duplicate.first?.payload else {
        Issue.record("Expected duplicate rejection")
        return
    }
    #expect(error.code == .duplicateRequest)
    #expect(await collect(original).count == 3)
}

@Test func rejectsEmptyInputAndUnknownSemantics() async {
    let backend = LocalEngineBackend()
    for (request, code) in [(fixture(input: " \n"), NarrationFailure.Code.invalidRequest),
                            (fixture(version: 999), .unsupportedSemantics)] {
        let events = await collect(backend.events(for: request))
        guard case .error(let error) = events.first?.payload else {
            Issue.record("Invalid request was accepted")
            return
        }
        #expect(events.count == 1)
        #expect(error.code == code)
    }
}

@Test func legacyPlaceholderCannotContactRemoteOrClaimSuccess() async {
    let events = await collect(LegacyRemoteBackend().events(for: fixture()))
    guard case .error(let error) = events.first?.payload else {
        Issue.record("Expected explicit unimplemented error")
        return
    }
    #expect(events.count == 1)
    #expect(error.code == .legacyRemoteNotImplemented)
}

@Test func returnedStreamOutlivesTemporaryBackend() async {
    let stream = await LocalEngineBackend().events(for: fixture())
    let events = await collect(stream)
    #expect(events.count == 3)
    guard case .error(let error) = events.last?.payload else {
        Issue.record("Temporary backend must finish its stream")
        return
    }
    #expect(error.code == .localEngineNotImplemented)
}
