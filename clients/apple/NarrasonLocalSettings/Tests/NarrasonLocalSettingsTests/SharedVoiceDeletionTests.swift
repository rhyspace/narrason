import Foundation
import Testing
import NarrasonTerminalCore
@testable import NarrasonLocalSettings

private func deletionFixture() -> TerminalReaderConfiguration {
    var a = TerminalEditableReader(value: .object([:])).copyAsNewReader()
    var b = a.copyAsNewReader()
    a.setText(.name, "删除测试甲")
    b.setText(.name, "删除测试乙")
    var soundA = a.value["voice", "identities"].array[0]
    soundA["flash31VoiceId"] = .string("unique31")
    soundA["flashVoiceId"] = .string("shared")
    soundA["plusVoiceId"] = .string("uniquePlus")
    soundA["flashVoices"] = .array([.object(["voiceId":.string("retainedOld")])])
    a.value["voice", "identities"] = .array([soundA])
    var soundB = b.value["voice", "identities"].array[0]
    soundB["flashVoiceId"] = .string("shared")
    b.value["voice", "identities"] = .array([soundB])
    return .init(value: .object(["version":.number(3), "activePersonaId":.string(b.id), "personas":.array([a.value,b.value])]))
}
@Test func cloudDeletionPreservesSharedVoicesAndSurvivesRestart() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SharedReaderStore(root:root, coordinated:false)
    let base = deletionFixture()
    var next = base; next.readers = [base.readers[1]]
    let saved = try store.save(next, baseline:base, base:base)
    #expect(saved.cloudVoiceDeletion.pendingCount == 3)
    let restarted = SharedReaderStore(root:root, coordinated:false)
    let first = try #require(try restarted.claimDeletion())
    #expect(first.id != "shared")
    // Another process may claim a different ID, never the in-flight ID.
    let second = try #require(try store.claimDeletion())
    #expect(second.id != first.id)
    try restarted.finishDeletion(id:first.id, lease:first.lease, succeeded:false)
    #expect(try store.overlay(base).cloudVoiceDeletion.pendingCount == 3)
    let retry = try #require(try store.claimDeletion())
    #expect(retry.id == first.id)
    try store.finishDeletion(id:retry.id, lease:retry.lease, succeeded:true)
    #expect(try store.overlay(base).cloudVoiceDeletion.pendingCount == 2)
    // Completed-ID tombstones reject reintroduction even from a fresh baseline.
    let current = try store.overlay(base)
    #expect(throws:(any Error).self) { try store.save(base, baseline:current, base:current) }
    #expect(try store.overlay(base).readers == next.readers)
}
@Test func removalIncludesRetainedGenerationsAndProtectsOtherReferences() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SharedReaderStore(root:root, coordinated:false)
    let base = deletionFixture()
    var draft = base
    var people = draft.readers
    var sound = people[0].value["voice", "identities"].array[0]
    for key in ["flash31VoiceId", "flashVoiceId", "plusVoiceId"] { sound[key] = .string("") }
    sound["flashVoices"] = .array([])
    people[0].value["voice", "identities"] = .array([sound])
    draft.readers = people
    let result = try store.save(draft, baseline:base, base:base)
    #expect(result.cloudVoiceDeletion.pendingCount == 3)
    #expect(SharedReaderStore.voiceIDs(result) == Set(["shared"]))
}
@Test func deletionResponseRequiresExplicitConfirmation() {
    func check(_ status:Int, _ json:String) -> Bool { CloudVoiceDeletionResponse.succeeded(status:status, data:Data(json.utf8)) }
    #expect(check(200, "{\"output\":{}}"))
    #expect(check(404, "{\"code\":\"VoiceNotFound\"}"))
    #expect(check(400, "{\"message\":\"voice_id abc does not exist\"}"))
    #expect(!check(404, "{\"message\":\"endpoint not found\"}"))
    #expect(!check(200, "{}"))
    #expect(!check(200, "{\"code\":\"AccessDenied\",\"output\":{}}"))
    #expect(!check(401, "{\"message\":\"voice not found\"}"))
}
