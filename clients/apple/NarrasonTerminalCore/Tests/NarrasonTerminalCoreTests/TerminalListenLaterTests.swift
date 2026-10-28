import Foundation
import XCTest
@testable import NarrasonTerminalCore

final class TerminalListenLaterTests: XCTestCase {
    private func withStore(_ body: (TerminalHistoryStore) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(TerminalHistoryStore(directory: root))
    }

    func testSavePersistsTextWithoutCreatingARecording() throws {
        try withStore { store in
            let entry = try store.saveForLater("  # 原文\n\n稍后再听。  ")
            let reopened = TerminalHistoryStore(directory: store.directory)
            XCTAssertEqual(try reopened.listenLaterEntries(), [entry])
            XCTAssertEqual(entry.text, "# 原文\n\n稍后再听。")
            XCTAssertTrue(try reopened.entries().isEmpty)
            XCTAssertFalse(FileManager.default.fileExists(atPath: store.favoritesDirectory.path))
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.directory.path), [".listen-later.json"])
        }
    }

    func testDeletionReadsLatestIndexAndDoesNotDeleteOtherItems() throws {
        try withStore { store in
            let first = try store.saveForLater("第一篇")
            let second = try TerminalHistoryStore(directory: store.directory).saveForLater("第二篇")
            try store.deleteListenLater(first)
            XCTAssertEqual(try store.listenLaterEntries(), [second])
            try store.deleteListenLater(first) // stale repeated delete is harmless
            XCTAssertEqual(try store.listenLaterEntries(), [second])
        }
    }

    func testEmptyAndOversizedTextAreRejectedWithoutCreatingFiles() throws {
        try withStore { store in
            XCTAssertThrowsError(try store.saveForLater(" \n\t"))
            XCTAssertThrowsError(try store.saveForLater(String(repeating: "字", count: 200_001)))
            XCTAssertFalse(FileManager.default.fileExists(atPath: store.directory.path))
        }
    }

    func testRetentionDoesNotRemovePendingText() throws {
        try withStore { store in
            let entry = try store.saveForLater("还没有生成音频的原文")
            let policy = TerminalHistoryRetentionPolicy(mode: .count, value: 1)
            XCTAssertEqual(try store.updateRetentionPolicy(policy, expectedPolicy: .unlimited, confirmedRemovalIDs: []), 0)
            XCTAssertEqual(try store.enforceRetention(), 0)
            XCTAssertEqual(try store.listenLaterEntries(), [entry])
        }
    }

    func testFolderImportIncludesPendingTextIsIdempotentAndPreservesSource() throws {
        try withStore { source in
            let entry = try source.saveForLater("仅保存过原文，没有录音")
            let destinationRoot = source.directory.appendingPathComponent("other-library")
            let destination = TerminalHistoryStore(selectedFolder: destinationRoot)
            try destination.importLocalHistory(from: source.directory)
            try destination.importLocalHistory(from: source.directory)
            XCTAssertEqual(try destination.listenLaterEntries(), [entry])
            XCTAssertEqual(try source.listenLaterEntries(), [entry])
        }
    }

    func testCorruptIndexIsNotSilentlyOverwritten() throws {
        try withStore { store in
            _ = try store.saveForLater("已有内容")
            let file = store.directory.appendingPathComponent(".listen-later.json")
            let bytes = Data("incomplete sync".utf8)
            try bytes.write(to: file)
            XCTAssertThrowsError(try store.saveForLater("新内容"))
            XCTAssertEqual(try Data(contentsOf: file), bytes)
        }
    }
}
