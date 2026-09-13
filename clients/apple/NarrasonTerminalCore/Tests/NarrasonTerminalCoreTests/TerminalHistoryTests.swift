import Foundation
import XCTest
@testable import NarrasonTerminalCore

final class TerminalHistoryTests: XCTestCase {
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
        XCTAssertEqual(entry.inputChars, request.input.count)
        XCTAssertEqual(try reopened.wavData(for: entry).dropFirst(44), Data([1, 2, 3, 4]))
        let metadata = try String(contentsOf: root.appendingPathComponent(entry.id.uuidString.lowercased()).appendingPathComponent("record.json"), encoding: .utf8)
        XCTAssertFalse(metadata.contains(request.input))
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
