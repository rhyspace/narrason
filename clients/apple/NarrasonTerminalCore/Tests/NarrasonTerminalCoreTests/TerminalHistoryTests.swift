import Foundation
import NarrasonLibraryCore
import XCTest
@testable import NarrasonTerminalCore

final class TerminalHistoryTests: XCTestCase {
    func testCompletedOfflineRecordingRetriesOnlyIntoItsPinnedLibrary() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        func context(_ name: String) throws -> LibraryContext {
            let url = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(LibraryManifest()).write(to: url.appendingPathComponent("library.json"))
            return try LibraryContext(root: url)
        }
        let a = try context("A"), b = try context("B")
        defer { try? FileManager.default.removeItem(at: a.localDirectory("RecordingOutbox").deletingLastPathComponent()) }
        let first = TerminalHistoryStore(context: a), second = TerminalHistoryStore(context: b)
        let marker = a.root.appendingPathComponent("library.json"), manifest = try Data(contentsOf: marker)
        var recording: TerminalHistoryRecording? = TerminalHistoryRecording(store: first)
        let id = try XCTUnwrap(recording).id
        recording?.sampleRate = 24000; recording?.script = "固定属于 A"; recording?.append(Data([1, 2]))
        try FileManager.default.removeItem(at: marker)
        XCTAssertNotNil(recording?.finish(request: .init(input: "原文", voice: "reader", oralizationRatio: nil, speed: nil, terminalId: "test"), statistics: nil))
        recording = nil
        XCTAssertEqual(try second.retryPendingRecordings(), 0)
        XCTAssertTrue(try second.entries().isEmpty)
        try manifest.write(to: marker)
        XCTAssertEqual(try first.retryPendingRecordings(), 1)
        let entry = try XCTUnwrap(first.entries().first)
        XCTAssertEqual(entry.id, id); XCTAssertEqual(entry.libraryID, a.id)
        XCTAssertEqual(try first.wavData(for: entry).suffix(2), Data([1, 2]))
        XCTAssertEqual(try first.retryPendingRecordings(), 0)
        XCTAssertTrue(try second.entries().isEmpty)
    }

    func testLegacyLocalMacSourceIsRecognizedWithoutRewritingPackage() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TerminalHistoryStore(directory: root)
        let recording = TerminalHistoryRecording(store: store)
        recording.sampleRate = 24000
        recording.script = "旧版 Mac 录音"
        recording.append(Data([1, 2]))
        XCTAssertNil(recording.finish(request: TerminalSpeechRequest(input: "原文", voice: "reader",
            oralizationRatio: nil, speed: nil, terminalId: "narrason-macos-local"), statistics: nil))
        let entry = try XCTUnwrap(store.entries().first)
        let metadataURL = root.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: entry)).appendingPathComponent("record.json")
        let original = try Data(contentsOf: metadataURL)
        XCTAssertEqual(entry.sourceTerminalLabel, "Mac")
        XCTAssertEqual(try TerminalHistoryStore(directory: root).entries().first?.sourceTerminalLabel, "Mac")
        XCTAssertEqual(try Data(contentsOf: metadataURL), original)
    }

    func testMigrationPreflightRejectsConflictingUUIDWithoutWriting() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let destination = TerminalHistoryStore(directory: root.appendingPathComponent("destination/History"))
        let recording = TerminalHistoryRecording(store: destination)
        recording.sampleRate = 24000
        recording.script = "完成的口播"
        recording.append(Data([1, 2]))
        XCTAssertNil(recording.finish(request: TerminalSpeechRequest(input: "原文", voice: "reader",
            oralizationRatio: nil, speed: nil, terminalId: "test"), statistics: nil))
        let incoming = root.appendingPathComponent("incoming/History")
        try FileManager.default.createDirectory(at: incoming.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: destination.directory, to: incoming)
        try destination.validateImportTree(incoming)
        let package = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: incoming,
            includingPropertiesForKeys: nil).first { !$0.lastPathComponent.hasPrefix(".") })
        try Data([9, 9]).write(to: package.appendingPathComponent("audio.pcm"))
        XCTAssertThrowsError(try destination.validateImportTree(incoming))
        let original = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: destination.directory,
            includingPropertiesForKeys: nil).first { !$0.lastPathComponent.hasPrefix(".") })
        XCTAssertEqual(try Data(contentsOf: original.appendingPathComponent("audio.pcm")), Data([1, 2]))
    }

    func testImportRejectsSameUUIDWithDifferentTimestamp() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TerminalHistoryStore(directory: root.appendingPathComponent("Destination"))
        let recording = TerminalHistoryRecording(store: store)
        recording.sampleRate = 24000; recording.script = "原始口播"; recording.append(Data([1,2]))
        XCTAssertNil(recording.finish(request: .init(input: "原文", voice: "reader", oralizationRatio: nil, speed: nil, terminalId: "test"), statistics: nil))
        let entry = try XCTUnwrap(store.entries().first)
        let incoming = root.appendingPathComponent("Incoming")
        try FileManager.default.copyItem(at: store.directory, to: incoming)
        let marker = incoming.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: entry)).appendingPathComponent("record.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: marker)) as? [String: Any])
        json["createdAt"] = "2020-01-01T00:00:00Z"
        try JSONSerialization.data(withJSONObject: json).write(to: marker)
        XCTAssertThrowsError(try store.validateImportTree(incoming))
        XCTAssertEqual(try store.entries().count, 1)
    }

    func testPersonaAvatarDecodesWithoutBreakingOlderConfigurations() throws {
        let old = Data(#"{"id":"alice","name":"Alice","language":{"targetRatio":0.6}}"#.utf8)
        let persona = try JSONDecoder().decode(TerminalPersona.self, from: old)
        XCTAssertNil(persona.avatar)
        let updated = Data(#"{"id":"alice","name":"Alice","avatar":"data:image/png;base64,YQ==","language":{"targetRatio":0.6}}"#.utf8)
        let configured = try JSONDecoder().decode(TerminalPersona.self, from: updated)
        XCTAssertEqual(configured.summary.avatar, "data:image/png;base64,YQ==")
        XCTAssertEqual(configured.id, persona.id)
    }

    #if os(macOS)
    func testFreeBuildWithoutFolderAuthorizationUsesLocalHistory() {
        let defaults = UserDefaults.standard
        let keys = LibrarySelection.legacyKeys + [LibrarySelection.key, "Narrason.history.useDefaultICloudFolder"]
        let previous = Dictionary(uniqueKeysWithValues: keys.map { ($0, defaults.object(forKey: $0)) })
        defer { for key in keys { if let value = previous[key] ?? nil { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) } } }
        for key in keys { defaults.removeObject(forKey: key) }
        let store = TerminalHistoryStore()
        XCTAssertEqual(store.location, .localFallback)
        XCTAssertEqual(store.directory.lastPathComponent, "History")
        XCTAssertFalse(store.directory.path.contains("Mobile Documents"))
    }

    func testExplicitImportCanRetryAndLibrarySwitchNeverImportsPreviousData() throws {
        let keys = LibrarySelection.legacyKeys + [LibrarySelection.key]
        let previous = Dictionary(uniqueKeysWithValues: keys.map { ($0, UserDefaults.standard.data(forKey: $0)) })
        defer { for key in keys { if let data = previous[key] ?? nil { UserDefaults.standard.set(data, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } } }
        let root = URL(fileURLWithPath: "/private/tmp").appendingPathComponent("narrason-history-test-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let local = root.appendingPathComponent("local")
        let shared = root.appendingPathComponent("Narrason")
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        let recording = TerminalHistoryRecording(store: TerminalHistoryStore(directory: local))
        recording.sampleRate = 24000
        recording.script = "口播稿"
        recording.append(Data([1, 2]))
        let request = TerminalSpeechRequest(input: "原文", voice: "voice", oralizationRatio: nil, speed: nil, terminalId: "test")
        XCTAssertNil(recording.finish(request: request, statistics: nil))

        let incomplete = shared.appendingPathComponent("History/v1/\(recording.id.uuidString.lowercased())")
        try FileManager.default.createDirectory(at: incomplete, withIntermediateDirectories: true)
        try Data([9]).write(to: incomplete.appendingPathComponent("audio.pcm"))
        try TerminalHistoryStore.selectFolder(shared)
        let selected = TerminalHistoryStore()
        XCTAssertEqual(selected.location, .userSelected)
        try selected.importLocalHistory(from: local)
        try selected.importLocalHistory(from: local)
        let entry = try XCTUnwrap(selected.entries().first)
        XCTAssertEqual(entry.originalText, "原文")
        XCTAssertEqual(try selected.wavData(for: entry).suffix(2), Data([1, 2]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: local.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: entry)).path))

        let nextFolder = root.appendingPathComponent("Shared")
        try FileManager.default.createDirectory(at: nextFolder, withIntermediateDirectories: true)
        try TerminalHistoryStore.selectFolder(nextFolder)
        let switched = TerminalHistoryStore()
        XCTAssertEqual(switched.directory.deletingLastPathComponent().resolvingSymlinksInPath().path, nextFolder.resolvingSymlinksInPath().path)
        XCTAssertTrue(try switched.entries().isEmpty)
        XCTAssertTrue(switched.cachedEntries().isEmpty)
        XCTAssertThrowsError(try switched.wavData(for: entry))
        XCTAssertNotEqual(switched.context?.id, selected.context?.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: selected.directory.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: entry)).path))
    }
    #endif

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
        let request = TerminalSpeechRequest(input: "原文", voice: "auto", oralizationRatio: nil, speed: nil, terminalId: NarrasonTerminalContract.iOSTerminalID)
        XCTAssertNil(recording.finish(request: request, statistics: nil, resolvedPersonaID: "speaker", effectiveSpeed: 1.3, effectiveCompression: 0.8, iconName: "microscope"))
        let entry = try XCTUnwrap(store.entries().first)
        XCTAssertEqual(entry.voice, "speaker")
        XCTAssertEqual(entry.speed, 1.3)
        XCTAssertEqual(entry.compression, 0.8)
        XCTAssertEqual(entry.iconName, "microscope")
        XCTAssertEqual(entry.sourceTerminalID, NarrasonTerminalContract.iOSTerminalID)
        XCTAssertEqual(entry.sourceTerminalLabel, "iOS")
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
        let request = TerminalSpeechRequest(input: "private clipboard", voice: "voice", oralizationRatio: 0.6, speed: 1.1, terminalId: NarrasonTerminalContract.macOSTerminalID)
        XCTAssertNil(recording.finish(request: request, statistics: nil))
        let reopened = TerminalHistoryStore(directory: root)
        let entry = try XCTUnwrap(reopened.entries().first)
        XCTAssertEqual(entry.script, recording.script)
        XCTAssertEqual(entry.originalText, request.input)
        XCTAssertEqual(entry.inputChars, request.input.count)
        XCTAssertEqual(entry.sourceTerminalID, NarrasonTerminalContract.macOSTerminalID)
        XCTAssertEqual(entry.sourceTerminalLabel, "Mac")
        XCTAssertNil(entry.iconName)
        XCTAssertEqual(entry.durationSeconds ?? -1, 2.0 / 24000.0, accuracy: 0.000001)
        XCTAssertEqual(try reopened.wavData(for: entry).dropFirst(44), Data([1, 2, 3, 4]))
        let package = root.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: entry))
        let metadata = try String(contentsOf: package.appendingPathComponent("record.json"), encoding: .utf8)
        XCTAssertFalse(metadata.contains(request.input))
        XCTAssertEqual(try String(contentsOf: package.appendingPathComponent("original.txt"), encoding: .utf8), request.input)
        // Older packages decode without a source, and the provenance index can
        // supply it without changing the immutable legacy metadata.
        let recordURL = package.appendingPathComponent("record.json")
        var legacyRecord = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: recordURL)) as? [String: Any])
        legacyRecord.removeValue(forKey: "sourceTerminalID")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyRecord)
        try legacyData.write(to: recordURL)
        XCTAssertEqual(try reopened.entries().first?.sourceTerminalLabel, "来源未知")
        try JSONEncoder().encode([entry.id.uuidString.lowercased(): NarrasonTerminalContract.iOSTerminalID])
            .write(to: root.appendingPathComponent(".terminal-origins.json"))
        XCTAssertEqual(try reopened.entries().first?.sourceTerminalLabel, "iOS")
        XCTAssertEqual(try Data(contentsOf: recordURL), legacyData)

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
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: first)).path))
    }

    func testLegacyV1AndUUIDFoldersMigrateWithoutChangingPayloads() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TerminalHistoryStore(directory: root)
        let recording = TerminalHistoryRecording(store: store)
        recording.sampleRate = 24000
        recording.script = "口播稿"
        recording.append(Data([1, 2, 3, 4]))
        let request = TerminalSpeechRequest(input: "原文", voice: "voice", oralizationRatio: nil, speed: nil, terminalId: "test")
        XCTAssertNil(recording.finish(request: request, statistics: nil))
        let entry = try XCTUnwrap(store.entries().first)
        let canonical = root.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: entry))
        let marker = try Data(contentsOf: canonical.appendingPathComponent("record.json"))
        let legacy = root.appendingPathComponent("v1")
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        let old = legacy.appendingPathComponent(entry.id.uuidString.lowercased())
        try FileManager.default.moveItem(at: canonical, to: old)
        try JSONEncoder().encode([entry.id.uuidString.lowercased(): NarrasonTerminalContract.iOSTerminalID])
            .write(to: legacy.appendingPathComponent(".terminal-origins.json"))
        XCTAssertEqual(try store.entries().count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
        XCTAssertEqual(try Data(contentsOf: canonical.appendingPathComponent("record.json")), marker)
        XCTAssertEqual(try store.wavData(for: entry).suffix(4), Data([1, 2, 3, 4]))
        XCTAssertEqual(try store.entries().first?.sourceTerminalLabel, "来源未知") // Explicit source wins over provenance.
        let uuidOnly = root.appendingPathComponent(entry.id.uuidString.lowercased())
        try FileManager.default.moveItem(at: canonical, to: uuidOnly)
        XCTAssertEqual(try store.entries().count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: uuidOnly.path))
        try store.delete(entry)
        XCTAssertTrue(try store.entries().isEmpty)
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
