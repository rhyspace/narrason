import Foundation
import XCTest
@testable import NarrasonLibraryCore

final class LibraryIdentityTests: XCTestCase {
    func testAdoptionIsIdempotentPreservesBytesAndReportsInventory() throws {
        let root = try temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let data = Data([1,2,3,4])
        try FileManager.default.createDirectory(at: root.appendingPathComponent("History"), withIntermediateDirectories: true)
        let original = root.appendingPathComponent("History/audio.pcm")
        try data.write(to: original)
        let inventory = try LibraryInventory.scan(root: root)
        let reports = root.appendingPathComponent("Reports")
        let a = try adopt(root, inventory, reports)
        let bytes = try Data(contentsOf: root.appendingPathComponent("library.json"))
        let b = try adopt(root, inventory, reports)
        XCTAssertEqual(a.id, b.id)
        XCTAssertEqual(try Data(contentsOf: original), data)
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("library.json")), bytes)
        XCTAssertEqual(inventory.totalBytes, 4)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(at: reports, includingPropertiesForKeys: nil).count, 2)
    }
    func testChangedInventoryBlocksAdoptionBeforeManifest() throws {
        let root = try temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let inventory = try LibraryInventory.scan(root: root)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Config"), withIntermediateDirectories: true)
        try Data([1]).write(to: root.appendingPathComponent("Config/new.json"))
        XCTAssertThrowsError(try adopt(root, inventory, root.appendingPathComponent("Reports")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("library.json").path))
    }
    func testIdentitySurvivesMoveAndCachesFollowID() throws {
        let parent = try temporary(); defer { try? FileManager.default.removeItem(at: parent) }
        let root = parent.appendingPathComponent("old"); try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let a = try adopt(root, LibraryInventory.scan(root: root), parent.appendingPathComponent("Reports"))
        let target = parent.appendingPathComponent("renamed")
        try FileManager.default.moveItem(at: root, to: target)
        let b = try LibraryContext(root: target, expectedID: a.id, coordinated: false)
        XCTAssertEqual(a.cacheNamespace, b.cacheNamespace)
        XCTAssertEqual(a.localDirectory("Configuration"), b.localDirectory("Configuration"))
        XCTAssertThrowsError(try a.validate())
    }
    func testDifferentLibrariesIsolateCachesAndRevisions() throws {
        let a = UUID(), b = UUID()
        XCTAssertNotEqual(LibraryRevision.combined(libraryID: a, base: "base", readers: "one"), LibraryRevision.combined(libraryID: b, base: "base", readers: "one"))
        XCTAssertNotEqual(LibraryRevision.combined(libraryID: a, base: "base", readers: "one"), LibraryRevision.combined(libraryID: a, base: "base", readers: "two"))
    }
    func testUnsupportedOrCorruptManifestIsNeverReplaced() throws {
        let root = try temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("library.json")
        let data = Data("{\"schemaVersion\":99}".utf8); try data.write(to: file)
        XCTAssertThrowsError(try adopt(root, LibraryInventory.scan(root: root), root.appendingPathComponent("Reports")))
        XCTAssertEqual(try Data(contentsOf: file), data)
    }
    func testMissingManifestReadHasNoSideEffects() throws {
        let root = try temporary(); defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertThrowsError(try LibraryContext(root: root, coordinated: false))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), [])
    }
    func testManifestReplacementInvalidatesPinnedContext() throws {
        let root = try temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let context = try adopt(root, LibraryInventory.scan(root: root), root.appendingPathComponent("Reports"))
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(LibraryManifest()).write(to: root.appendingPathComponent("library.json"))
        XCTAssertThrowsError(try context.validate())
        XCTAssertThrowsError(try LibraryContext(root: root, expectedID: context.id, coordinated: false))
    }
    func testSymlinkInventoryIsRejected() throws {
        let root = try temporary(); defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("History"), withDestinationURL: root)
        XCTAssertThrowsError(try LibraryInventory.scan(root: root))
    }
    func testLegacyComparisonUsesMetadataUUIDAndAllPackageHashes() throws {
        let root = try temporary(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Source"), destination = root.appendingPathComponent("Destination")
        let id = UUID(), missingID = UUID()
        func package(_ root: URL, name: String, id: UUID, audio: Data) throws {
            let folder = root.appendingPathComponent("History/" + name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(["id": id.uuidString]).write(to: folder.appendingPathComponent("record.json"))
            try audio.write(to: folder.appendingPathComponent("audio.pcm"))
            try Data("script".utf8).write(to: folder.appendingPathComponent("script.txt"))
        }
        try package(source, name: "old-name", id: id, audio: Data([1, 2]))
        try package(destination, name: "new-name", id: id, audio: Data([1, 2]))
        try package(source, name: "missing", id: missingID, audio: Data([3, 4]))
        func compare() throws -> LibraryRecordingComparison {
            try .compare(source: source, sourceInventory: LibraryInventory.scan(root: source), destination: destination, destinationInventory: LibraryInventory.scan(root: destination))
        }
        let plan = try compare()
        XCTAssertEqual(plan.identical, [id]); XCTAssertEqual(plan.missing, [missingID]); XCTAssertTrue(plan.conflicting.isEmpty)
        try Data([9, 9]).write(to: destination.appendingPathComponent("History/new-name/audio.pcm"))
        XCTAssertEqual(try compare().conflicting, [id])
    }
    #if os(macOS)
    func testSingleSelectionRejectsLiveDuplicateAndForeignIdentity() throws {
        let parent = try temporary(); defer { try? FileManager.default.removeItem(at: parent) }
        let a = parent.appendingPathComponent("A"), b = parent.appendingPathComponent("B")
        try FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
        let context = try adopt(a, LibraryInventory.scan(root: a), parent.appendingPathComponent("Reports"))
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        try LibrarySelection.select(context, defaults: defaults)
        XCTAssertEqual(try LibrarySelection.current(defaults: defaults).id, context.id)
        try FileManager.default.copyItem(at: a, to: b)
        let duplicate = try LibraryContext(root: b)
        XCTAssertThrowsError(try LibrarySelection.select(duplicate, defaults: defaults))
        XCTAssertEqual(try LibrarySelection.current(defaults: defaults).id, context.id)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(LibraryManifest()).write(to: a.appendingPathComponent("library.json"))
        XCTAssertThrowsError(try LibrarySelection.current(defaults: defaults))
    }
    #endif
    private func temporary() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false); return url
    }
    private func adopt(_ root: URL, _ inventory: LibraryInventory, _ reports: URL) throws -> LibraryContext {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        return try LibraryAdoption.adopt(root: root, inventory: inventory, reportDirectory: reports, defaults: defaults, coordinated: false)
    }
}
