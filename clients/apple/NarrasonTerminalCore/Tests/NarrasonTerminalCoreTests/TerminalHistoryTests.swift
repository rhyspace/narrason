import Foundation
import XCTest
@testable import NarrasonTerminalCore

final class TerminalHistoryTests: XCTestCase {
    func testAutomaticRequestOmitsPersonaOwnedOverrides() throws {
        let request = TerminalSpeechRequest(input: "原文", voice: NarrasonTerminalContract.defaultSelectedPersonaID, oralizationRatio: nil, speed: nil, terminalId: "test")
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        XCTAssertEqual(payload["voice"] as? String, "auto")
        XCTAssertNil(payload["oralization_ratio"])
        XCTAssertNil(payload["speed"])
    }

    func testAutomaticHistoryUsesResolvedPersonaSettings() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TerminalHistoryStore(directory: root)
        let recording = TerminalHistoryRecording(store: store)
        recording.sampleRate = 24000
        recording.script = "口播稿"
        recording.append(Data([1, 2]))
        let request = TerminalSpeechRequest(input: "原文", voice: "auto", oralizationRatio: nil, speed: nil, terminalId: "test")
        XCTAssertNil(recording.finish(request: request, statistics: nil, resolvedPersonaID: "speaker", effectiveSpeed: 1.3, effectiveCompression: 0.8, iconName: "microscope"))
        let entry = try XCTUnwrap(store.entries().first)
        XCTAssertEqual(entry.voice, "speaker")
        XCTAssertEqual(entry.speed, 1.3)
        XCTAssertEqual(entry.compression, 0.8)
        XCTAssertEqual(entry.iconName, "microscope")
        XCTAssertEqual(entry.durationSeconds ?? -1, 1.0 / 24000.0, accuracy: 0.000001)
    }

    func testCompletedRecordingSurvivesStoreRecreationAndPreservesPCM() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TerminalHistoryStore(directory: root)
        let recording = TerminalHistoryRecording(store: store)
        recording.sampleRate = 24000
        recording.script = "已经生成的口播文字"
        recording.title = "历史测试"
        recording.append(Data([1]))
        recording.append(Data([2, 3, 4]))
        XCTAssertTrue(try store.entries().isEmpty)
        let request = TerminalSpeechRequest(input: "private clipboard", voice: "voice", oralizationRatio: 0.6, speed: 1.1, terminalId: "test")
        XCTAssertNil(recording.finish(request: request, statistics: nil))
        let reopened = TerminalHistoryStore(directory: root)
        let entry = try XCTUnwrap(reopened.entries().first)
        XCTAssertEqual(entry.script, recording.script)
        XCTAssertEqual(entry.originalText, request.input)
        XCTAssertEqual(entry.inputChars, request.input.count)
        XCTAssertNil(entry.iconName)
        XCTAssertEqual(entry.durationSeconds ?? -1, 2.0 / 24000.0, accuracy: 0.000001)
        XCTAssertEqual(try reopened.wavData(for: entry).dropFirst(44), Data([1, 2, 3, 4]))
        let package = root.appendingPathComponent(entry.id.uuidString.lowercased())
        let metadata = try String(contentsOf: package.appendingPathComponent("record.json"), encoding: .utf8)
        XCTAssertFalse(metadata.contains(request.input))
        XCTAssertEqual(try String(contentsOf: package.appendingPathComponent("original.txt"), encoding: .utf8), request.input)

        // Older immutable packages have no duration metadata; their PCM size
        // still provides an accurate duration without loading audio into memory.
        var legacyMetadata = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: package.appendingPathComponent("record.json"))) as? [String: Any])
        legacyMetadata.removeValue(forKey: "durationSeconds")
        try JSONSerialization.data(withJSONObject: legacyMetadata).write(to: package.appendingPathComponent("record.json"))
        let legacyEntry = try XCTUnwrap(reopened.entries().first)
        XCTAssertEqual(legacyEntry.durationSeconds ?? -1, 2.0 / 24000.0, accuracy: 0.000001)
    }

    func testDeletionRemovesOnlyTheRequestedCompletedPackage() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TerminalHistoryStore(directory: root)

        func save(_ input: String) throws -> TerminalHistoryEntry {
            let recording = TerminalHistoryRecording(store: store)
            recording.sampleRate = 24000
            recording.script = "口播稿：\(input)"
            recording.append(Data([1, 2]))
            let request = TerminalSpeechRequest(input: input, voice: "voice", oralizationRatio: 0.6, speed: 1.1, terminalId: "test")
            XCTAssertNil(recording.finish(request: request, statistics: nil))
            return try XCTUnwrap(store.entries().first(where: { $0.originalText == input }))
        }

        let first = try save("第一条原文")
        let second = try save("第二条原文")
        try store.delete(first)

        XCTAssertEqual(try store.entries().map(\.id), [second.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(first.id.uuidString.lowercased()).path))
    }

    func testCancelledAndIncompleteRecordingsNeverAppear() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TerminalHistoryStore(directory: root)
        var cancelled: TerminalHistoryRecording? = TerminalHistoryRecording(store: store)
        cancelled?.append(Data([1, 2]))
        let staging = cancelled!.staging
        cancelled = nil
        XCTAssertFalse(FileManager.default.fileExists(atPath: staging.path))
        let incomplete = TerminalHistoryRecording(store: store)
        incomplete.sampleRate = 24000
        incomplete.append(Data([1]))
        let request = TerminalSpeechRequest(input: "test", voice: "voice", oralizationRatio: 0.6, speed: 1.1, terminalId: "test")
        XCTAssertNotNil(incomplete.finish(request: request, statistics: nil))
        XCTAssertTrue(try store.entries().isEmpty)
    }
}
