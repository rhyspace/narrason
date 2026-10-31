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
@Test func cloudPublicationIsImmutableAndHeadLast() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SharedConfigurationStore(testRoot: root)
    let data = try sharedFixture()
    let revision = try store.publish(data)
    #expect(try store.read() == data)
    #expect(try store.publish(data) == revision)
    var conflict = try JSONDecoder().decode(TerminalConfigurationValue.self, from: data)
    conflict["config", "provider", "llmModel"] = .string("changed")
    #expect(throws: (any Error).self) { try store.publish(JSONEncoder().encode(conflict)) }
    #expect(try store.read() == data)
    let next = try sharedFixture()
    _ = try store.publish(next)
    #expect(try store.read() == next)
    #expect(try Data(contentsOf: root.appendingPathComponent("Config/local-v1/revisions/" + revision + ".json")) == data)
}
@Test func partialCloudDownloadAndSecretsAreRejected() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = SharedConfigurationStore(testRoot: root)
    let data = try sharedFixture()
    let revision = try store.publish(data)
    try Data("{}".utf8).write(to: root.appendingPathComponent("Config/local-v1/revisions/" + revision + ".json"))
    #expect(throws: (any Error).self) { try store.read() }
    var secret = try JSONDecoder().decode(TerminalConfigurationValue.self, from: data)
    secret["config", "provider", "api_key"] = .string("dummy-only")
    #expect(throws: (any Error).self) { try store.publish(JSONEncoder().encode(secret)) }
}
