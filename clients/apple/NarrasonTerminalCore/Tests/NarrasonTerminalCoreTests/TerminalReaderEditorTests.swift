import Foundation
import XCTest
@testable import NarrasonTerminalCore

private final class EditorBackend: @unchecked Sendable {
    private let lock = NSLock()
    private var configurations: [String: TerminalReaderConfiguration] = [:]
    private var bodies: [TerminalConfigurationValue] = []
    private var pendingCloudVoices = 0
    private var failNextDeletion = false
    func configure(_ configurations: [String: TerminalReaderConfiguration]) {
        lock.lock(); defer { lock.unlock() }
        self.configurations = configurations; bodies = []; pendingCloudVoices = 0; failNextDeletion = false
    }
    func failCloudDeletionOnSave() { lock.lock(); defer { lock.unlock() }; failNextDeletion = true }
    func changeGlobal(_ value: String) {
        lock.lock(); defer { lock.unlock() }
        configurations["one.test"]?.value["provider", "futureOption"] = .string(value)
    }
    func competingEdit() {
        lock.lock(); defer { lock.unlock() }
        var readers = configurations["one.test"]!.readers
        readers[0].setText(.name, "另一台设备的修改")
        configurations["one.test"]!.readers = readers
    }
    var requests: [TerminalConfigurationValue] {
        lock.lock(); defer { lock.unlock() }; return bodies
    }
    func response(_ request: URLRequest) throws -> Data {
        lock.lock(); defer { lock.unlock() }
        let host = request.url!.host!
        var configuration = configurations[host]!
        if request.url!.path.hasSuffix("voice-deletions/retry") { pendingCloudVoices = 0 }
        if request.httpMethod == "PUT" {
            let body: Data
            if let data = request.httpBody { body = data }
            else if let stream = request.httpBodyStream {
                stream.open(); defer { stream.close() }
                var data = Data(), bytes = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&bytes, maxLength: bytes.count)
                    if count <= 0 { break }
                    data.append(contentsOf: bytes.prefix(count))
                }
                body = data
            } else { throw URLError(.badServerResponse) }
            let value = try JSONDecoder().decode(TerminalConfigurationValue.self, from: body)
            bodies.append(value)
            configuration = TerminalReaderConfiguration(value: value)
            configurations[host] = configuration
            if failNextDeletion { pendingCloudVoices = 1; failNextDeletion = false }
        }
        return try JSONEncoder().encode(TerminalConfigurationValue.object([
            "config": configuration.value,
            "cloudVoiceDeletion": .object([
                "pendingCount": .number(Double(pendingCloudVoices)),
                "message": .string(pendingCloudVoices > 0 ? "配置已保存，但百炼音色尚未删除，请重试。" : ""),
            ]),
        ]))
    }
}
private final class EditorURLProtocol: URLProtocol, @unchecked Sendable {
    static let backend = EditorBackend()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let data = try Self.backend.response(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

final class TerminalReaderEditorTests: XCTestCase {
    private func temporaryCache() -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("reader-tests-" + UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    @MainActor func testCloudFailureAcceptsSavedConfigWithoutSuccessAndRetryPreservesNewDraft() async throws {
        let editor = store(fixture())
        await editor.reload()
        EditorURLProtocol.backend.failCloudDeletionOnSave()
        editor.deleteReader()
        let saved = await editor.save()
        XCTAssertFalse(saved)
        XCTAssertFalse(editor.isDirty)
        XCTAssertEqual(editor.readers.count, 1)
        XCTAssertEqual(editor.cloudVoiceDeletion.pendingCount, 1)
        XCTAssertTrue(editor.error?.contains("尚未删除") == true)
        editor.error = nil
        editor.update { $0.setText(.name, "后续未保存草稿") }
        await editor.retryCloudVoiceDeletion()
        XCTAssertEqual(editor.cloudVoiceDeletion.pendingCount, 0)
        XCTAssertNil(editor.error)
        XCTAssertEqual(editor.reader?.name, "后续未保存草稿")
        XCTAssertTrue(editor.isDirty)
    }
    private func fixture() -> TerminalReaderConfiguration {
        let first = TerminalEditableReader(value: .object([
            "id": .string("first"), "name": .string("第一位"), "tags": .array([.string("科学")]),
            "language": .object(["prompt": .string("自然讲述")]),
            "voice": .object(["activeIdentityId": .string("voice_1"), "identities": .array([
                .object(["id": .string("voice_1"), "name": .string("声音"), "previewPrompt": .string("今天讲一个故事。")])
            ])]),
        ]))
        var second = first.copyAsNewReader(); second.id = "second"; second.setText(.name, "第二位")
        return TerminalReaderConfiguration(value: .object([
            "personas": .array([first.value, second.value]), "activePersonaId": .string("first"),
            "provider": .object(["futureOption": .string("old")]),
        ]))
    }
    @MainActor private func store(_ fixture: TerminalReaderConfiguration) -> TerminalReaderEditorModel {
        EditorURLProtocol.backend.configure(["one.test": fixture, "two.test": fixture])
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [EditorURLProtocol.self]
        return TerminalReaderEditorModel(serviceURL: URL(string: "http://one.test")!, session: URLSession(configuration: configuration), cacheRoot: temporaryCache(), onSaved: {})
    }
    @MainActor func testDraftAndSelectionSurviveNavigationAndServiceSwitches() async throws {
        let editor = store(fixture())
        await editor.reload()
        editor.selection = 1
        editor.update { $0.setText(.name, "草稿人物") }
        editor.moveReaders(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        XCTAssertEqual(editor.reader?.name, "草稿人物")
        XCTAssertEqual(editor.selection, 0)
        XCTAssertEqual(editor.draft?.defaultReaderID, "second")
        let draft = editor.draft
        await editor.connect(to: URL(string: "http://one.test")!)
        XCTAssertEqual(editor.draft, draft)
        await editor.connect(to: URL(string: "http://two.test")!)
        XCTAssertFalse(editor.isDirty)
        await editor.connect(to: URL(string: "http://one.test")!)
        XCTAssertEqual(editor.draft, draft)
        XCTAssertEqual(editor.selection, 0)
        XCTAssertTrue(editor.isDirty)
        XCTAssertFalse(editor.addTag("科学"))
        XCTAssertFalse(editor.addTag("自动"))
    }
    @MainActor func testSavePreservesFreshGlobalSettingsAndRejectsCompetingReaderEdit() async throws {
        let editor = store(fixture())
        await editor.reload()
        editor.update { $0.setNumber(.speed, 1.2) }
        EditorURLProtocol.backend.changeGlobal("new")
        let saved = await editor.save()
        XCTAssertTrue(saved)
        XCTAssertFalse(editor.isDirty)
        XCTAssertEqual(editor.draft?.value["provider", "futureOption"].string, "new")
        XCTAssertEqual(EditorURLProtocol.backend.requests.count, 1)
        editor.update { $0.setText(.name, "未保存草稿") }
        EditorURLProtocol.backend.competingEdit()
        let rejected = await editor.save()
        XCTAssertFalse(rejected)
        XCTAssertEqual(editor.reader?.name, "未保存草稿")
        XCTAssertTrue(editor.isDirty)
        XCTAssertEqual(EditorURLProtocol.backend.requests.count, 1)
        XCTAssertNotNil(editor.error)
    }
    @MainActor func testLegacyDefaultOrderingAndProtectedDeletion() async throws {
        var configuration = fixture(); configuration.defaultReaderID = "second"
        let editor = store(configuration)
        await editor.reload()
        XCTAssertEqual(editor.readers.first?.id, "second")
        editor.deleteReader()
        XCTAssertEqual(editor.readers.count, 1)
        editor.deleteReader()
        XCTAssertEqual(editor.readers.count, 1)
        let sound = try XCTUnwrap(editor.reader?.sounds.first)
        editor.deleteSound(sound.id)
        XCTAssertEqual(editor.reader?.sounds.count, 1)
        editor.addSound()
        XCTAssertEqual(editor.reader?.sounds.count, 2)
        editor.deleteSound(sound.id)
        XCTAssertEqual(editor.reader?.activeSoundID, editor.reader?.sounds.first?.id)
        try editor.draft?.validate()
    }
}
