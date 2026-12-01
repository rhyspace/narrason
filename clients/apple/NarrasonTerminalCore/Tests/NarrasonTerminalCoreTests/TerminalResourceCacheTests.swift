import Foundation
import NarrasonLibraryCore
import XCTest
@testable import NarrasonTerminalCore

private final class OfflineResourceProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}

final class TerminalResourceCacheTests: XCTestCase {
    private var savedSelections: [String: Any] = [:]
    override func setUp() {
        super.setUp()
        for key in LibrarySelection.legacyKeys + [LibrarySelection.key, "Narrason.history.useDefaultICloudFolder"] {
            savedSelections[key] = UserDefaults.standard.object(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
    override func tearDown() {
        for key in LibrarySelection.legacyKeys + [LibrarySelection.key, "Narrason.history.useDefaultICloudFolder"] {
            if let value = savedSelections[key] { UserDefaults.standard.set(value, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        savedSelections = [:]; super.tearDown()
    }

    private func root() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("resource-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }
    private func reader(_ id: String, name: String = "朗读者", avatar: String = "") -> TerminalConfigurationValue {
        .object(["id": .string(id), "name": .string(name), "avatar": .string(avatar), "tags": .array([]),
            "language": .object(["targetRatio": .number(0.7), "temperature": .number(0.3), "prompt": .string("自然讲述")]),
            "performance": .object(["instructions": .string("")]),
            "voice": .object(["speed": .number(1), "activeIdentityId": .string("voice_1"),
                "identities": .array([.object(["id": .string("voice_1"), "name": .string("主声音"),
                    "flashVoiceId": .string("flash-one"), "plusVoiceId": .string("plus-one"), "previewPrompt": .string("测试声音")])])])])
    }
    private func config(_ readers: [TerminalConfigurationValue]) -> TerminalReaderConfiguration {
        TerminalReaderConfiguration(value: .object(["personas": .array(readers), "activePersonaId": readers[0]["id"],
            "provider": .object(["enabledModels": .array([.string("qwen-audio-3.0-tts-flash")]), "apiKey": .string("must-not-cache")])]))
    }
    private func writeCatalog(_ readers: [TerminalConfigurationValue], root: URL) throws {
        let directory = root.appendingPathComponent("Avatars")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let value: TerminalConfigurationValue = .object(["schemaVersion": .number(1), "personas": .array(readers),
            "updatedAt": .string("2026-10-03T10:00:00.000Z"),
            "activePersonaId": readers[0]["id"], "enabledModels": .array([.string("qwen-audio-3.0-tts-flash")])])
        try JSONEncoder().encode(value).write(to: directory.appendingPathComponent("catalog.json"), options: .atomic)
    }
    private func offlineSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OfflineResourceProtocol.self]
        return URLSession(configuration: configuration)
    }

    func testOfflineReopenAndScopeIsolationNeverCacheCredentials() async throws {
        let root = try root(), service = URL(string: "http://one.test")!
        let library = TerminalHistoryStore(directory: root.appendingPathComponent("History"))
        let store = TerminalReaderResourceStore(serviceURL: service, library: library, cacheRoot: root.appendingPathComponent("cache"))
        store.remember(config([reader("one", avatar: "data:image/png;base64,YQ==")]))
        let reopened = TerminalReaderResourceStore(serviceURL: service, library: library, cacheRoot: root.appendingPathComponent("cache"))
        XCTAssertEqual(reopened.cachedConfiguration()?.readers.first?.avatar, "data:image/png;base64,YQ==")
        XCTAssertEqual(reopened.cachedConfiguration()?.value["provider", "apiKey"], .null)
        let otherService = TerminalReaderResourceStore(serviceURL: URL(string: "http://two.test")!, library: library, cacheRoot: root.appendingPathComponent("cache"))
        XCTAssertNil(otherService.cachedConfiguration())
        let otherLibrary = TerminalReaderResourceStore(serviceURL: service, library: TerminalHistoryStore(directory: root.appendingPathComponent("Other/History")), cacheRoot: root.appendingPathComponent("cache"))
        XCTAssertNil(otherLibrary.cachedConfiguration())
        let result = try await TerminalReaderService(serviceURL: service, session: offlineSession(), cacheRoot: root.appendingPathComponent("cache"), library: library).availableConfiguration()
        XCTAssertEqual(result.readers.first?.id, "one")
    }

    func testCloudCatalogControlsMembershipDefaultAndAvatarWithoutNetwork() async throws {
        let root = try root(), service = URL(string: "http://one.test")!
        let library = TerminalHistoryStore(directory: root.appendingPathComponent("History"))
        let store = TerminalReaderResourceStore(serviceURL: service, library: library, cacheRoot: root.appendingPathComponent("cache"))
        store.remember(config([reader("removed"), reader("two")]))
        var current = reader("two", name: "新名称")
        current["avatarFile"] = .string("Avatars/two/avatar/image.png")
        let avatar = root.appendingPathComponent("Avatars/two/avatar/image.png")
        try FileManager.default.createDirectory(at: avatar.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([97]).write(to: avatar)
        try writeCatalog([current], root: root)
        // A retired manifest must not be scanned back into membership.
        let retired = root.appendingPathComponent("Avatars/removed")
        try FileManager.default.createDirectory(at: retired, withIntermediateDirectories: true)
        try JSONEncoder().encode(reader("removed")).write(to: retired.appendingPathComponent("persona.json"))
        let result = try await TerminalReaderService(serviceURL: service, session: offlineSession(), cacheRoot: root.appendingPathComponent("cache"), library: library).availableConfiguration()
        XCTAssertEqual(result.readers.map(\.id), ["two"])
        XCTAssertEqual(result.defaultReaderID, "two")
        XCTAssertEqual(result.readers[0].name, "新名称")
        XCTAssertEqual(result.readers[0].avatar, "data:image/png;base64,YQ==")
        try FileManager.default.removeItem(at: avatar)
        XCTAssertEqual(try store.cloudConfiguration()?.readers[0].avatar, "data:image/png;base64,YQ==")
    }

    func testMasterAndSharedAuditionCacheAndParameterInvalidation() throws {
        let root = try root(), service = URL(string: "http://one.test")!
        let library = TerminalHistoryStore(directory: root.appendingPathComponent("History"))
        let store = TerminalReaderResourceStore(serviceURL: service, library: library, cacheRoot: root.appendingPathComponent("first"))
        let reference = "Avatars/one/voices/voice_1/masters/master.wav", bytes = Data([1, 2, 3])
        let file = root.appendingPathComponent(reference)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: file)
        XCTAssertEqual(try store.asset(reference), bytes)
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(try store.asset(reference), bytes)
        XCTAssertThrowsError(try store.asset("Avatars/one/../../secret"))
        var person = TerminalEditableReader(value: reader("one"))
        let key = try store.auditionKey(reader: person, sound: person.sounds[0], model: "flash")
        store.rememberAudition(bytes, key: key, readerID: person.id)
        let secondDevice = TerminalReaderResourceStore(serviceURL: service, library: library, cacheRoot: root.appendingPathComponent("second"))
        XCTAssertEqual(secondDevice.audition(key, readerID: person.id), bytes)
        person.setNumber(.speed, 1.3)
        let changed = try store.auditionKey(reader: person, sound: person.sounds[0], model: "flash")
        XCTAssertNotEqual(key, changed)
        XCTAssertNil(secondDevice.audition(changed, readerID: person.id))
    }

    func testDelayedCloudSnapshotCannotOverwriteFreshServiceSave() throws {
        let root = try root(), service = URL(string: "http://one.test")!
        let store = TerminalReaderResourceStore(serviceURL: service,
            library: TerminalHistoryStore(directory: root.appendingPathComponent("History")), cacheRoot: root.appendingPathComponent("cache"))
        var saved = config([reader("one", name: "刚保存的新名称")])
        saved.catalogUpdatedAt = "2026-10-03T11:00:00.000Z"
        store.remember(saved)
        try writeCatalog([reader("one", name: "旧名称")], root: root)
        XCTAssertEqual(try store.cloudConfiguration()?.readers.first?.name, "刚保存的新名称")
    }

    func testOlderServerUsesOnlyKnownPersonaManifestsWithoutScanningArchives() throws {
        let root = try root(), service = URL(string: "http://one.test")!
        let store = TerminalReaderResourceStore(serviceURL: service,
            library: TerminalHistoryStore(directory: root.appendingPathComponent("History")), cacheRoot: root.appendingPathComponent("cache"))
        store.remember(config([reader("one")]))
        let folder = root.appendingPathComponent("Avatars/one")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(reader("one", name: "来自 iCloud 的新名称")).write(to: folder.appendingPathComponent("persona.json"))
        XCTAssertEqual(try store.cloudConfiguration()?.readers.map(\.id), ["one"])
        XCTAssertEqual(store.cachedConfiguration()?.readers.first?.name, "来自 iCloud 的新名称")
    }

    @MainActor func testDirtyDraftSurvivesProcessRecreationAndIsNotOverwritten() async throws {
        let root = try root(), service = URL(string: "http://draft.test")!
        let cacheRoot = root.appendingPathComponent("cache")
        TerminalReaderResourceStore(serviceURL: service, cacheRoot: cacheRoot).remember(config([reader("one")]))
        let first = TerminalReaderEditorModel(serviceURL: service, session: offlineSession(), cacheRoot: cacheRoot, onSaved: {})
        first.update { $0.setText(.name, "离线草稿") }
        let reopened = TerminalReaderEditorModel(serviceURL: service, session: offlineSession(), cacheRoot: cacheRoot, onSaved: {})
        XCTAssertTrue(reopened.isDirty)
        XCTAssertEqual(reopened.reader?.name, "离线草稿")
        await reopened.refreshFromFiles()
        XCTAssertEqual(reopened.reader?.name, "离线草稿")
        reopened.discardChanges()
        let discarded = TerminalReaderEditorModel(serviceURL: service, session: offlineSession(), cacheRoot: cacheRoot, onSaved: {})
        XCTAssertFalse(discarded.isDirty)
        XCTAssertEqual(discarded.reader?.name, "朗读者")
    }

    func testHistoryMetadataTextAndPCMRemainCachedAndExplicitDeletionPurgesThem() throws {
        let root = try root(), store = TerminalHistoryStore(directory: root.appendingPathComponent("History"))
        let recording = TerminalHistoryRecording(store: store)
        recording.sampleRate = 24000; recording.script = "口播稿"; recording.append(Data([1, 2]))
        XCTAssertNil(recording.finish(request: TerminalSpeechRequest(input: "原文", voice: "one", oralizationRatio: nil, speed: nil, terminalId: "test"), statistics: nil))
        let entry = try XCTUnwrap(store.cachedEntries().first)
        XCTAssertEqual(entry.originalText, "原文"); XCTAssertEqual(entry.script, "口播稿")
        let package = store.directory.appendingPathComponent(TerminalHistoryStore.packageDirectoryName(for: entry))
        try FileManager.default.removeItem(at: package.appendingPathComponent("audio.pcm"))
        XCTAssertEqual(try store.wavData(for: entry).suffix(2), Data([1, 2]))
        try store.delete(entry)
        XCTAssertTrue(store.cachedEntries().isEmpty)
        XCTAssertThrowsError(try store.wavData(for: entry))
    }
}
