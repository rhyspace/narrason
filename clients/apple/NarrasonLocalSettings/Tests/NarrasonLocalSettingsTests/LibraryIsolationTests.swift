import Foundation
import Testing
import NarrasonLibraryCore
import NarrasonTerminalCore
@testable import NarrasonLocalSettings

private func identifiedLibrary(_ root: URL) throws -> LibraryContext {
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
    try encoder.encode(LibraryManifest()).write(to: root.appendingPathComponent("library.json"))
    return try LibraryContext(root: root)
}
private func libraryFixture() throws -> Data {
    let reader = TerminalEditableReader(value: .object([:])).copyAsNewReader()
    return try JSONEncoder().encode(TerminalConfigurationValue.object(["configRevision": .string(UUID().uuidString), "config": .object([
        "version": .number(3), "activePersonaId": .string(reader.id), "personas": .array([reader.value]),
        "engine": .object(["defaultModel": .string("narrason-auto")]), "server": .object(["synthesisMode": .string("duplex")]),
        "output": .object(["realtimeSampleRate": .number(24000)]), "provider": .object(["llmModel": .string("fixture"), "billingMode": .string("auto")])])]))
}
@Test func libraryAndBothComponentRevisionsIdentifyExecutionAndGuardWrites() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let a = try identifiedLibrary(root.appendingPathComponent("A")), b = try identifiedLibrary(root.appendingPathComponent("B"))
    let store = SharedConfigurationStore(context: a), other = SharedConfigurationStore(context: b)
    let data = try libraryFixture()
    _ = try store.publish(data); _ = try other.publish(data)
    let base = try store.readConfiguration(), foreign = try other.readConfiguration()
    #expect(base.libraryID == a.id); #expect(base.baseRevision != nil)
    #expect(base.revision != foreign.revision)
    var draft = base, people = draft.readers
    people[0].setText(.name, "只属于 A"); draft.readers = people
    #expect(throws: (any Error).self) { try SharedReaderStore(context: b).save(draft, baseline: base, base: foreign) }
    _ = try SharedReaderStore(context: a).save(draft, baseline: base, base: base)
    let afterReader = try store.readConfiguration()
    #expect(afterReader.baseRevision == base.baseRevision)
    #expect(afterReader.readerRevision != nil); #expect(afterReader.revision != base.revision)
    #expect(throws: (any Error).self) { try store.saveGlobal(base.value, baselineRevision: base.revision!) }
    var global = afterReader.value; global["provider", "llmModel"] = .string("new-model")
    try store.saveGlobal(global, baselineRevision: afterReader.revision!)
    let afterGlobal = try store.readConfiguration()
    #expect(afterGlobal.baseRevision != afterReader.baseRevision)
    #expect(afterGlobal.readerRevision == afterReader.readerRevision)
    #expect(afterGlobal.readers[0].name == "只属于 A")
    #expect(afterGlobal.value["provider", "llmModel"].string == "new-model")
    #expect(try other.readConfiguration().readers == foreign.readers)
}
@Test func unavailableLibraryKeepsItsOwnLogsUntilItReturns() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let a = try identifiedLibrary(root.appendingPathComponent("A")), b = try identifiedLibrary(root.appendingPathComponent("B"))
    let device = UUID(), cache = root.appendingPathComponent("Cache"), id = UUID().uuidString
    let first = LibraryRunLogs(context: a, deviceID: device, localRoot: cache), second = LibraryRunLogs(context: b, deviceID: device, localRoot: cache)
    let record: TerminalConfigurationValue = .object(["id": .string(id), "libraryID": .string(a.id.uuidString), "status": .string("succeeded")])
    let manifestURL = a.root.appendingPathComponent("library.json"), manifest = try Data(contentsOf: manifestURL)
    try FileManager.default.removeItem(at: manifestURL)
    try first.append(record)
    try second.flush(); #expect(try second.records().isEmpty)
    #expect(throws: (any Error).self) { try second.append(record) }
    var conflict = record; conflict["status"] = .string("failed")
    #expect(throws: (any Error).self) { try first.append(conflict) }
    try manifest.write(to: manifestURL)
    try first.flush(); #expect(try first.records() == [record])
    #expect(try second.records().isEmpty)
    // A conflicting destination does not replace either the committed record or outbox.
    #expect(throws: (any Error).self) { try first.append(conflict); try first.flush() }
    #expect(try first.records() == [record])
}
