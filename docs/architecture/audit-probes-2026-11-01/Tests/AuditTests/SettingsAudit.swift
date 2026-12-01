import Foundation
import Testing
import NarrasonTerminalCore
@testable import NarrasonLocalSettings

private func sharedFixture(revision: String = UUID().uuidString) throws -> Data {
    let reader = TerminalEditableReader(value: .object([:])).copyAsNewReader()
    let config: TerminalConfigurationValue = .object(["configRevision": .string(revision), "config": .object([
        "version": .number(3), "activePersonaId": .string(reader.id), "personas": .array([reader.value]),
        "engine": .object(["defaultModel": .string("narrason-auto")]),
        "server": .object(["synthesisMode": .string("duplex")]),
        "output": .object(["realtimeSampleRate": .number(24000)]),
        "provider": .object(["llmModel": .string("fixture-model"), "billingMode": .string("auto")])
    ])])
    return try JSONEncoder().encode(config)
}

@Test func auditReaderOverlayShouldChangeExecutionRevision() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SharedConfigurationStore(testRoot: root)
    let data = try sharedFixture()
    _ = try store.publish(data)
    let original = try store.readConfiguration()
    var edited = original
    var entries = edited.readers
    entries[0].setText(.name, "手机已修改")
    edited.readers = entries
    _ = try SharedReaderStore(root: root, coordinated: false).save(edited, baseline: original, base: original)
    let changed = try store.readConfiguration()
    #expect(changed.readers != original.readers)
    #expect(changed.revision != original.revision)
}
@Test func auditPersonaRenameShouldUpdateHistoryIdentity() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let original = try SharedConfigurationStore.validated(sharedFixture())
    let oldID = original.readers[0].id
    let history = TerminalHistoryStore(directory: root.appendingPathComponent("History"))
    let recording = TerminalHistoryRecording(store: history)
    recording.sampleRate = 24000
    recording.script = "测试口播。"
    recording.append(Data([0, 0]))
    #expect(recording.finish(request: .init(input: "测试原文。", voice: oldID, oralizationRatio: nil, speed: nil, terminalId: "audit"), statistics: nil) == nil)
    let entry = try #require(history.entries().first)
    let record = history.directory.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: entry)).appendingPathComponent("record.json")
    var edited = original
    var entries = edited.readers
    entries[0].id = "renamed-reader"
    edited.readers = entries
    edited.defaultReaderID = "renamed-reader"
    _ = try SharedReaderStore(root: root, coordinated: false).save(edited, baseline: original, base: original)
    let saved = try JSONDecoder().decode(TerminalConfigurationValue.self, from: Data(contentsOf: record))
    #expect(saved["voice"].string == "renamed-reader")
}
