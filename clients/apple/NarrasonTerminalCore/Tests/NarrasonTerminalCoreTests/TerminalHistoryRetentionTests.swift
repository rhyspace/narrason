import Foundation
import XCTest
@testable import NarrasonTerminalCore

final class TerminalHistoryRetentionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_790_971_200)

    private func fixture(in store: TerminalHistoryStore, age: TimeInterval, bytes: Int = 48_000) throws -> TerminalHistoryEntry {
        let entry = TerminalHistoryEntry(id: UUID(), createdAt: now.addingTimeInterval(-age), title: "Fixture", iconName: nil,
            script: "口播稿", originalText: "原文", sampleRate: 24_000, durationSeconds: nil,
            voice: "reader", speed: 1, compression: 0.6, inputChars: 2, statistics: nil, sourceTerminalID: nil)
        let package = store.directory.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: entry))
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(entry).write(to: package.appendingPathComponent("record.json"))
        try Data(repeating: 0, count: bytes).write(to: package.appendingPathComponent("audio.pcm"))
        try Data(entry.script.utf8).write(to: package.appendingPathComponent("script.txt"))
        try Data("原文".utf8).write(to: package.appendingPathComponent("original.txt"))
        return entry
    }

    private func withStore(_ test: (TerminalHistoryStore) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("narrason-retention-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try test(TerminalHistoryStore(directory: root))
    }

    func testDefaultAndStatisticsNeverDeleteOrCreatePolicy() throws {
        try withStore { store in
            _ = try fixture(in: store, age: 86_400 * 90)
            _ = try fixture(in: store, age: 0, bytes: 96_000)
            let incomplete = store.directory.appendingPathComponent("incomplete")
            try FileManager.default.createDirectory(at: incomplete, withIntermediateDirectories: true)
            try Data(repeating: 0, count: 200).write(to: incomplete.appendingPathComponent("audio.pcm"))
            let before = try FileManager.default.contentsOfDirectory(atPath: store.directory.path)
            XCTAssertEqual(try store.enforceRetention(now: now), 0)
            let snapshot = try store.librarySnapshot()
            XCTAssertEqual(snapshot.policy, .unlimited)
            XCTAssertEqual(snapshot.statistics.count, 2)
            XCTAssertEqual(snapshot.statistics.durationSeconds, 3, accuracy: 0.00001)
            XCTAssertEqual(snapshot.statistics.unknownDurationCount, 0)
            let expectedSize = try snapshot.entries.reduce(Int64(0)) { total, entry in
                let path = store.directory.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: entry))
                return try FileManager.default.contentsOfDirectory(at: path, includingPropertiesForKeys: nil).reduce(total) {
                    $0 + Int64(try $1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
                }
            }
            XCTAssertEqual(snapshot.statistics.totalBytes, expectedSize)
            XCTAssertGreaterThan(snapshot.statistics.allocatedBytes, 0)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.directory.path), before)
        }
    }

    func testCountPolicyPersistsAndProtectsPlaybackThenCleansOnNextRefresh() throws {
        try withStore { store in
            let old = try fixture(in: store, age: 100)
            let middle = try fixture(in: store, age: 50)
            let latest = try fixture(in: store, age: 0)
            let policy = TerminalHistoryRetentionPolicy(mode: .count, value: 1)
            XCTAssertEqual(try store.updateRetentionPolicy(policy, expectedPolicy: .unlimited,
                confirmedRemovalIDs: [middle.id], protecting: [old.id], now: now), 1)
            let recreated = TerminalHistoryStore(directory: store.directory)
            XCTAssertEqual(try recreated.retentionPolicy(), policy)
            XCTAssertEqual(Set(try recreated.entries().map(\.id)), [old.id, latest.id])
            XCTAssertEqual(try recreated.enforceRetention(protecting: [old.id], now: now), 0)
            XCTAssertEqual(try recreated.enforceRetention(now: now), 1)
            XCTAssertEqual(try recreated.entries().map(\.id), [latest.id])
            // Every newly completed entry is evaluated against the persisted policy.
            let newer = try fixture(in: recreated, age: -5)
            XCTAssertEqual(try recreated.enforceRetention(now: now), 1)
            XCTAssertEqual(try recreated.entries().map(\.id), [newer.id])
        }
    }

    func testDaysUseCreationTimeAndExactRollingBoundary() throws {
        try withStore { store in
            let expired = try fixture(in: store, age: 86_401)
            let boundary = try fixture(in: store, age: 86_400)
            let latest = try fixture(in: store, age: 0)
            let policy = TerminalHistoryRetentionPolicy(mode: .days, value: 1)
            XCTAssertEqual(try store.updateRetentionPolicy(policy, expectedPolicy: .unlimited,
                confirmedRemovalIDs: [expired.id], now: now), 1)
            XCTAssertEqual(Set(try store.entries().map(\.id)), [boundary.id, latest.id])
            XCTAssertEqual(try store.enforceRetention(now: now.addingTimeInterval(1)), 1)
            XCTAssertEqual(try store.entries().map(\.id), [latest.id])
            XCTAssertEqual(try store.updateRetentionPolicy(.unlimited, expectedPolicy: policy,
                confirmedRemovalIDs: [], now: now), 0)
            XCTAssertEqual(try store.enforceRetention(now: now.addingTimeInterval(1_000_000)), 0)
        }
    }

    func testStaleConfirmationAndPolicyCannotDeleteAdditionalRecords() throws {
        try withStore { store in
            let old = try fixture(in: store, age: 10)
            let latest = try fixture(in: store, age: 0)
            let policy = TerminalHistoryRetentionPolicy(mode: .count, value: 1)
            _ = try fixture(in: store, age: -10)
            XCTAssertThrowsError(try store.updateRetentionPolicy(policy, expectedPolicy: .unlimited,
                confirmedRemovalIDs: [old.id], now: now))
            XCTAssertEqual(try store.entries().count, 3)
            XCTAssertEqual(try store.retentionPolicy(), .unlimited)
            try store.updateRetentionPolicy(policy, expectedPolicy: .unlimited,
                confirmedRemovalIDs: [old.id, latest.id], now: now)
            XCTAssertThrowsError(try store.updateRetentionPolicy(.unlimited, expectedPolicy: .unlimited,
                confirmedRemovalIDs: [], now: now))
            XCTAssertEqual(try store.retentionPolicy(), policy)
        }
    }

    func testInvalidAndFuturePolicyFailClosedAndLeavePayloadsIntact() throws {
        try withStore { store in
            _ = try fixture(in: store, age: 86_400 * 90)
            let url = store.directory.appendingPathComponent(".retention.json")
            for invalid in [#"{"mode":"count","value":0,"schemaVersion":1}"#,
                            #"{"mode":"days","value":1,"schemaVersion":2}"#,
                            #"{"mode":"future","value":1,"schemaVersion":1}"#] {
                try Data(invalid.utf8).write(to: url)
                XCTAssertThrowsError(try store.enforceRetention(now: now))
                XCTAssertEqual(try store.entries().count, 1)
            }
        }
    }

}
