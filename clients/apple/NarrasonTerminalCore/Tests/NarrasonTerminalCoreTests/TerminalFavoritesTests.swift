import Foundation
import XCTest
@testable import NarrasonTerminalCore

final class TerminalFavoritesTests: XCTestCase {
    private var sequence = 0
    private func withStore(_ body: (TerminalHistoryStore) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("narrason-favorites-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(TerminalHistoryStore(directory: root))
    }

    private func save(_ store: TerminalHistoryStore, favorite: Bool = false) throws -> TerminalHistoryEntry {
        let recording = TerminalHistoryRecording(store: store)
        recording.sampleRate = 24000
        recording.script = "完整口播稿"
        recording.append(Data([1, 2, 3, 4]))
        XCTAssertNil(recording.finish(request: TerminalSpeechRequest(input: "原文", voice: "auto", oralizationRatio: nil,
            speed: nil, terminalId: "test"), statistics: nil, isFavorite: favorite))
        let entry = try XCTUnwrap(store.entries().first { $0.id == recording.id })
        sequence += 1
        let dated = TerminalHistoryEntry(id: entry.id, createdAt: Date(timeIntervalSince1970: 1_800_000_000 + Double(sequence)),
            title: entry.title, iconName: nil, script: entry.script, originalText: entry.originalText, sampleRate: entry.sampleRate,
            durationSeconds: entry.durationSeconds, voice: entry.voice, speed: entry.speed, compression: entry.compression,
            inputChars: entry.inputChars, statistics: nil, sourceTerminalID: entry.sourceTerminalID, favorite: favorite)
        let folder = favorite ? store.favoritesDirectory : store.directory
        let old = folder.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: entry))
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(dated).write(to: old.appendingPathComponent("record.json"))
        try FileManager.default.moveItem(at: old, to: folder.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: dated)))
        return dated
    }

    func testStarMovesImmutablePackageAndStaleEntryStillPlaysAndUnstars() throws {
        try withStore { store in
            let entry = try save(store)
            let name = TerminalHistoryStore.packageDirectoryName(for: entry)
            let source = store.directory.appendingPathComponent(name)
            let original = try ["record.json", "audio.pcm", "script.txt", "original.txt"].map { try Data(contentsOf: source.appendingPathComponent($0)) }
            try store.setFavorite(entry, to: true)
            XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
            let recreated = TerminalHistoryStore(directory: store.directory)
            XCTAssertEqual(recreated.cachedEntries().first?.isFavorite, true)
            XCTAssertEqual(try recreated.entries().first?.isFavorite, true)
            let destination = store.favoritesDirectory.appendingPathComponent(name)
            XCTAssertEqual(try ["record.json", "audio.pcm", "script.txt", "original.txt"].map { try Data(contentsOf: destination.appendingPathComponent($0)) }, original)
            XCTAssertEqual(try recreated.wavData(for: entry).suffix(4), Data([1, 2, 3, 4]))
            try recreated.setFavorite(entry, to: false)
            XCTAssertEqual(try recreated.entries().first?.isFavorite, false)
            XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
        }
    }

    func testFavoritesDoNotConsumeCountOrCapacityAndNeverExpire() throws {
        try withStore { store in
            var favorite = try save(store, favorite: true)
            favorite = TerminalHistoryEntry(id: favorite.id, createdAt: .distantPast, title: favorite.title, iconName: nil,
                script: favorite.script, originalText: nil, sampleRate: 24000, durationSeconds: 1,
                voice: "reader", speed: 1, compression: 0.6, inputChars: 2, statistics: nil, sourceTerminalID: nil, favorite: true)
            let older = try save(store)
            let newest = try save(store)
            for policy in [TerminalHistoryRetentionPolicy(mode: .count, value: 1),
                           .init(mode: .days, value: 1), .init(mode: .size, value: 0, gigabytes: 0.000001)] {
                let removals = policy.removals(from: [favorite, older, newest], now: Date().addingTimeInterval(172800),
                    packageBytes: [favorite.id: Int64.max, older.id: 1000, newest.id: 1000])
                XCTAssertFalse(removals.contains { $0.id == favorite.id })
                if policy.mode != .days { XCTAssertEqual(removals.map(\.id), [older.id]) }
            }
            let policy = TerminalHistoryRetentionPolicy(mode: .count, value: 1)
            XCTAssertEqual(try store.updateRetentionPolicy(policy, expectedPolicy: .unlimited, confirmedRemovalIDs: [older.id]), 1)
            XCTAssertEqual(try store.enforceRetention(), 0)
            XCTAssertEqual(try store.entries().count, 2)
            XCTAssertEqual(try store.entries().filter(\.isFavorite).count, 1)
        }
    }

    func testStaleCleanupConfirmationCannotRemoveANewFavorite() throws {
        try withStore { store in
            let old = try save(store)
            _ = try save(store)
            let policy = TerminalHistoryRetentionPolicy(mode: .count, value: 1)
            let stalePlan = policy.removals(from: try store.entries())
            XCTAssertEqual(stalePlan.map(\.id), [old.id])
            let otherTerminal = TerminalHistoryStore(directory: store.directory)
            try otherTerminal.setFavorite(old, to: true)
            XCTAssertEqual(try store.updateRetentionPolicy(policy, expectedPolicy: .unlimited,
                confirmedRemovalIDs: Set(stalePlan.map(\.id))), 0)
            XCTAssertEqual(try store.enforceRetention(), 0)
            XCTAssertTrue(try store.entries().contains { $0.id == old.id && $0.isFavorite })
        }
    }

    func testUnstarReturnsToCleanupAndManualDeleteRemovesFavorite() throws {
        try withStore { store in
            let favorite = try save(store, favorite: true)
            _ = try save(store)
            let policy = TerminalHistoryRetentionPolicy(mode: .count, value: 1)
            XCTAssertEqual(try store.updateRetentionPolicy(policy, expectedPolicy: .unlimited, confirmedRemovalIDs: []), 0)
            try store.setFavorite(favorite, to: false)
            XCTAssertEqual(try store.enforceRetention(), 1)
            let another = try save(store, favorite: true)
            try store.delete(another)
            XCTAssertFalse(try store.entries().contains { $0.id == another.id })
        }
    }

    func testStreamingFavoritePublishesOnlyCompletePackageAndFiltersSearch() throws {
        try withStore { store in
            let pending = TerminalHistoryRecording(store: store)
            pending.sampleRate = 24000
            pending.append(Data([1]))
            XCTAssertNotNil(pending.finish(request: TerminalSpeechRequest(input: "broken", voice: "auto", oralizationRatio: nil,
                speed: nil, terminalId: "test"), statistics: nil, isFavorite: true))
            XCTAssertTrue(try store.entries().isEmpty)
            let favorite = try save(store, favorite: true)
            _ = try save(store)
            XCTAssertEqual(TerminalLibraryBrowsing.entries(try store.entries(), search: "口播", newestFirst: true, favoritesOnly: true).map(\.id), [favorite.id])
            XCTAssertTrue(TerminalLibraryBrowsing.entries(try store.entries(), search: "missing", newestFirst: true, favoritesOnly: true).isEmpty)
            XCTAssertEqual(try store.librarySnapshot().statistics.count, 2)
        }
    }

    #if os(macOS)
    func testImportFavoritesWhenHistoryFolderIsMissing() throws {
        try withStore { source in
            let favorite = try save(source, favorite: true)
            let cloudRoot = source.directory.appendingPathComponent("source-cloud")
            try FileManager.default.createDirectory(at: cloudRoot, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: source.favoritesDirectory, to: cloudRoot.appendingPathComponent("Favorites"))
            let target = source.directory.appendingPathComponent("next-cloud")
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            let store = TerminalHistoryStore(selectedFolder: target)
            try store.importLocalHistory(from: cloudRoot.appendingPathComponent("History"))
            XCTAssertTrue(try store.entries().contains { $0.id == favorite.id && $0.isFavorite })
        }
    }

    func testFolderImportIncludesFavoritesAndPreservesSource() throws {
        try withStore { source in
            let favorite = try save(source, favorite: true)
            let target = source.directory.appendingPathComponent("target")
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            let selected = TerminalHistoryStore(selectedFolder: target)
            try selected.importLocalHistory(from: source.directory)
            let imported = try XCTUnwrap(selected.entries().first { $0.id == favorite.id })
            XCTAssertTrue(imported.isFavorite)
            XCTAssertTrue(FileManager.default.fileExists(atPath: selected.favoritesDirectory.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: favorite)).path))
            XCTAssertTrue(try source.entries().contains { $0.id == favorite.id })
        }
    }
    #endif
}
