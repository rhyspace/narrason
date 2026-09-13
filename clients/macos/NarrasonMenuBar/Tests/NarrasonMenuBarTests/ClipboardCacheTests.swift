import XCTest
@testable import NarrasonMenuBar

final class ClipboardCacheTests: XCTestCase {
    func testClipboardCacheKeepsFiveUniqueEntriesAndSelectsNewest() {
        var history = ClipboardHistory(maximumEntries: 5)
        history.record("第一条")
        for index in 2...6 {
            history.record("第\(index)条")
        }

        XCTAssertEqual(history.entries.map(\.text), ["第6条", "第5条", "第4条", "第3条", "第2条"])
        XCTAssertEqual(history.selectedEntry?.text, "第6条")

        guard let olderEntry = history.entries.last else {
            return XCTFail("Expected an older clipboard entry")
        }
        history.select(olderEntry)
        XCTAssertEqual(history.selectedEntry?.text, "第2条")

        history.record("第4条")

        XCTAssertEqual(history.entries.map(\.text), ["第4条", "第6条", "第5条", "第3条", "第2条"])
        XCTAssertEqual(history.selectedEntry?.text, "第4条")
    }

    func testDefaultShortcutsAreDistinctAndCodable() throws {
        let start = NarrasonShortcut.defaultStartNarration
        let toggle = NarrasonShortcut.defaultTogglePlayback

        XCTAssertNotEqual(start, toggle)
        XCTAssertEqual(start.displayName, "⌘.")
        XCTAssertEqual(toggle.displayName, "⌘,")

        let data = try JSONEncoder().encode(start)
        XCTAssertEqual(try JSONDecoder().decode(NarrasonShortcut.self, from: data), start)
    }
}
