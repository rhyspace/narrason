import Foundation
import XCTest
@testable import NarrasonTerminalCore

final class TerminalInputTextTests: XCTestCase {
    private let broken = "ã€\u{0090}Lumiã€‘\u{2028}ä¸­æ–‡ã€‚"
    private let recovered = "【Lumi】\u{2028}中文。"

    func testClipboardRecoveryPreservesCorrectTextAndNormalizesRequests() throws {
        XCTAssertEqual(TerminalInputText.recoverClipboardText(broken), recovered)
        XCTAssertEqual(TerminalInputText.recoverClipboardText(recovered), recovered)
        for text in ["café déjà vu — £20 €30", "Ã© Â£", "正常中文 🙂", "const bytes = [0xe3, 0x80, 0x90];"] {
            XCTAssertEqual(TerminalInputText.recoverClipboardText(text), text)
        }
        let request = TerminalSpeechRequest(input: broken, voice: "auto", oralizationRatio: nil, speed: nil, terminalId: "test")
        XCTAssertEqual(request.input, recovered)
        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
        XCTAssertEqual(encoded["input"] as? String, recovered)
    }

    func testHistoryTitleRecoveryIsReadOnlyAndRepairsTheOctoberRecordEncoding() {
        let brokenTitle = "ã€\u{0090}Manniã€‘\u{2028}æ’¤å›žå¥½äº†"
        let expectedTitle = "【Manni】\u{2028}撤回好了"
        let entry = TerminalHistoryEntry(
            id: UUID(), createdAt: Date(), title: brokenTitle, iconName: nil,
            script: "口播稿正常。", originalText: nil, sampleRate: 24_000,
            durationSeconds: nil, voice: "maoxt", speed: 1, compression: 0.8,
            inputChars: 0, statistics: nil, sourceTerminalID: nil
        )

        XCTAssertEqual(entry.title, brokenTitle)
        XCTAssertEqual(entry.readableTitle, expectedTitle)
        XCTAssertEqual(TerminalInputText.recoverClipboardText(entry.readableTitle), expectedTitle)
    }

    func testExistingHistoryReadsRecoveredOriginalWithoutRewritingPackage() throws {
        let root = URL(fileURLWithPath: "/private/tmp").appendingPathComponent("narrason-input-test-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TerminalHistoryStore(directory: root)
        let recording = TerminalHistoryRecording(store: store)
        recording.sampleRate = 24000
        recording.script = "正常口播稿。"
        recording.append(Data([1, 2]))
        let request = TerminalSpeechRequest(input: recovered, voice: "auto", oralizationRatio: nil, speed: nil, terminalId: "test")
        XCTAssertNil(recording.finish(request: request, statistics: nil))
        let fresh = try XCTUnwrap(store.entries().first)
        let original = root.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: fresh)).appendingPathComponent("original.txt")
        try broken.write(to: original, atomically: true, encoding: .utf8)
        let old = try XCTUnwrap(store.entries().first)
        XCTAssertEqual(old.originalText, broken)
        XCTAssertEqual(old.readableOriginalText, recovered)
        XCTAssertEqual(try String(contentsOf: original, encoding: .utf8), broken)
        let cached = try JSONDecoder().decode(TerminalHistoryEntry.self, from: JSONEncoder().encode(old))
        XCTAssertEqual(cached.readableOriginalText, recovered)
    }
}
