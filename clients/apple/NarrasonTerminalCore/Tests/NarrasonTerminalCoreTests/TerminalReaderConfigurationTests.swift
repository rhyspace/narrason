import Foundation
import XCTest
@testable import NarrasonTerminalCore

final class TerminalReaderConfigurationTests: XCTestCase {
    private func fixture() throws -> TerminalReaderConfiguration {
        let json = """
        {"config":{"activePersonaId":"reader_one","provider":{"enabledModels":["qwen-audio-3.0-tts-flash","qwen-audio-3.0-tts-plus"],"futureOption":"preserve"},"personas":[{"id":"reader_one","name":"朗读者","avatar":"","tags":["科学"],"description":"","language":{"prompt":"自然","richLanguageTags":"","targetRatio":0.7,"temperature":0.3},"performance":{"instructions":""},"voice":{"speed":1,"pitch":1,"volume":50,"activeIdentityId":"voice_1","identities":[{"id":"voice_1","name":"主声音","previewPrompt":"今天讲一个故事。","flashVoiceId":"flash-original","plusVoiceId":"plus-original","masterFile":".narrason/template.wav","masterName":"template.wav"}]},"createdAt":"2026-10-02T00:00:00Z","updatedAt":"2026-10-02T00:00:00Z","futureReaderOption":{"keep":true}}]}}
        """
        return try TerminalReaderConfiguration(responseData: Data(json.utf8))
    }
    func testVoiceGenerationsSelectAndRemoveWithoutLosingOtherModels() throws {
        var sound = try fixture().readers[0].sounds[0]
        XCTAssertEqual(sound.clones(.flash).map(\.id), ["flash-original"])
        sound.value["flashVoices"] = .array([
            .object(["voiceId": .string("flash-original")]),
            .object(["voiceId": .string("flash-new"), "futureField": .bool(true)])
        ])
        sound.selectClone("flash-new", model: .flash)
        XCTAssertEqual(sound.voiceID(.flash), "flash-new")
        XCTAssertEqual(sound.clones(.flash).count, 2)
        sound.removeClone("flash-new", model: .flash)
        XCTAssertEqual(sound.voiceID(.flash), "flash-original")
        XCTAssertEqual(sound.voiceID(.plus), "plus-original")
        sound.removeClone("flash-original", model: .flash)
        XCTAssertEqual(sound.voiceID(.flash), "")
        XCTAssertTrue(sound.clones(.flash).isEmpty)
    }
    func testRichLanguageSwitchPreservesLegacyTendency() throws {
        var reader = try fixture().readers[0]
        XCTAssertFalse(reader.richLanguageTagsEnabled)
        reader.setText(.richLanguageTags, "适当增加合适标签")
        XCTAssertTrue(reader.richLanguageTagsEnabled)
        reader.richLanguageTagsEnabled = false
        XCTAssertFalse(reader.richLanguageTagsEnabled)
        XCTAssertEqual(reader.text(.richLanguageTags), "适当增加合适标签")
        reader.richLanguageTagsEnabled = true
        XCTAssertTrue(reader.richLanguageTagsEnabled)
    }
    func testNativeEditPreservesUnknownFieldsAndSeparateVoiceIDs() throws {
        var configuration = try fixture()
        var readers = configuration.readers
        readers[0].setText(.instructions, "")
        readers[0].setNumber(.speed, 1.2)
        configuration.readers = readers
        try configuration.validate()
        XCTAssertEqual(configuration.value["provider", "futureOption"].string, "preserve")
        XCTAssertEqual(configuration.readers[0].value["futureReaderOption", "keep"].bool, true)
        XCTAssertEqual(readers[0].sounds[0].voiceID(.flash31), "")
        var sound = readers[0].sounds[0]
        sound.value["flash31VoiceId"] = .string("flash31-new")
        XCTAssertEqual(sound.voiceID(.flash31), "flash31-new")
        XCTAssertEqual(sound.voiceID(.flash), "flash-original")
        XCTAssertEqual(sound.voiceID(.plus), "plus-original")
        XCTAssertEqual(readers[0].sounds[0].voiceID(.flash), "flash-original")
        XCTAssertEqual(readers[0].sounds[0].voiceID(.plus), "plus-original")
        XCTAssertTrue(readers[0].sounds[0].normalizeVolume)
        XCTAssertNotNil(readers[0].terminalPersona)
    }
    func testValidationProtectsDefaultIDsTagsAndParameterBounds() throws {
        var configuration = try fixture()
        var copy = configuration.readers[0].copyAsNewReader()
        XCTAssertTrue(copy.avatar.isEmpty)
        XCTAssertTrue(copy.tags.isEmpty)
        XCTAssertFalse(copy.sounds[0].hasMaster)
        copy.tags = ["科学"]
        configuration.readers.append(copy)
        XCTAssertThrowsError(try configuration.validate())
        copy.tags = ["自动"]
        configuration.readers = [configuration.readers[0], copy]
        XCTAssertThrowsError(try configuration.validate())
        copy.tags = ["历史"]
        configuration.readers = [configuration.readers[0], copy]
        try configuration.validate()
        configuration.defaultReaderID = "missing"
        XCTAssertThrowsError(try configuration.validate())
        configuration.defaultReaderID = copy.id
        copy.setNumber(.volume, 50.2)
        configuration.readers = [configuration.readers[0], copy]
        XCTAssertThrowsError(try configuration.validate())
    }
    func testReaderOrderSelectsFirstAsDefaultAndPreservesSoundConfiguration() throws {
        var configuration = try fixture()
        let original = configuration.readers[0]
        let second = original.copyAsNewReader()
        var third = original.copyAsNewReader()
        third.setText(.name, "第三位朗读者")
        configuration.readers = [original, second, third]
        configuration.moveReader(from: 2, to: 0)
        XCTAssertEqual(configuration.readers.map(\.id), [third.id, original.id, second.id])
        XCTAssertEqual(configuration.defaultReaderID, third.id)
        configuration.moveReader(from: 0, to: 2)
        XCTAssertEqual(configuration.readers.map(\.id), [original.id, second.id, third.id])
        XCTAssertEqual(configuration.defaultReaderID, original.id)
        XCTAssertEqual(configuration.readers[0], original)
        configuration.defaultReaderID = second.id
        configuration.placeDefaultReaderFirst()
        XCTAssertEqual(configuration.readers.map(\.id), [second.id, original.id, third.id])
        XCTAssertEqual(configuration.defaultReaderID, second.id)
        let unchanged = configuration
        configuration.moveReader(from: -1, to: 0)
        configuration.moveReader(from: 0, to: 3)
        configuration.moveReader(from: 0, to: 0)
        XCTAssertEqual(configuration, unchanged)
        try configuration.validate()
    }
    func testOrderedNamesPromoteDisplayNameWithoutChangingIDOrVoices() throws {
        var configuration = try fixture()
        var reader = configuration.readers[0]
        let id = reader.id, voices = reader.sounds
        reader.value["aliases"] = .array([.string("Lumi"), .string("小彤")])
        XCTAssertEqual(reader.orderedNames, ["朗读者", "Lumi", "小彤"])
        reader.orderedNames = ["Lumi", "朗读者", "小彤"]
        XCTAssertEqual(reader.name, "Lumi")
        XCTAssertEqual(reader.value["aliases"].array.map(\.string), ["朗读者", "小彤"])
        reader.orderedNames.removeFirst()
        XCTAssertEqual(reader.name, "朗读者")
        XCTAssertEqual(reader.id, id)
        XCTAssertEqual(reader.sounds, voices)
        XCTAssertEqual(reader.copyAsNewReader().orderedNames, ["新朗读者"])
        configuration.readers = [reader]
        try configuration.validate()
        let restored = try JSONDecoder().decode(TerminalConfigurationValue.self, from: JSONEncoder().encode(configuration.value))
        XCTAssertEqual(TerminalReaderConfiguration(value: restored).readers[0].orderedNames, reader.orderedNames)
    }
    func testNativeDragInsertionGapsAndMultipleRows() throws {
        var configuration = try fixture()
        let first = configuration.readers[0]
        let second = first.copyAsNewReader()
        let third = first.copyAsNewReader()
        let fourth = first.copyAsNewReader()
        configuration.readers = [first, second, third, fourth]
        configuration.moveReaders(fromOffsets: IndexSet(integer: 0), toOffset: 4)
        XCTAssertEqual(configuration.readers.map(\.id), [second.id, third.id, fourth.id, first.id])
        XCTAssertEqual(configuration.defaultReaderID, second.id)
        configuration.moveReaders(fromOffsets: IndexSet(integer: 3), toOffset: 0)
        XCTAssertEqual(configuration.readers, [first, second, third, fourth])
        configuration.moveReaders(fromOffsets: IndexSet([1, 3]), toOffset: 0)
        XCTAssertEqual(configuration.readers, [second, fourth, first, third])
        XCTAssertEqual(configuration.defaultReaderID, second.id)
        let unchanged = configuration
        configuration.moveReaders(fromOffsets: IndexSet(integer: 0), toOffset: 1)
        configuration.moveReaders(fromOffsets: IndexSet(integer: 4), toOffset: 0)
        configuration.moveReaders(fromOffsets: IndexSet(integer: 0), toOffset: 5)
        configuration.moveReaders(fromOffsets: [], toOffset: 0)
        XCTAssertEqual(configuration, unchanged)
    }

    func testSaveMergesFreshGlobalSettingsAndRejectsConcurrentReaderChanges() async throws {
        let baseline = try fixture()
        var draft = baseline
        var readers = draft.readers
        readers[0].setText(.name, "原生修改")
        draft.readers = readers
        var latest = baseline
        latest.value["provider", "futureOption"] = .string("changed globally")
        let latestData = try JSONEncoder().encode(TerminalConfigurationValue.object(["config": latest.value, "configRevision": .string("revision-one")]))
        ReaderMockProtocol.state.install { request in
            if request.httpMethod == "PUT", let body = request.httpBody {
                let value = try! JSONDecoder().decode(TerminalConfigurationValue.self, from: body)
                return (200, try! JSONEncoder().encode(TerminalConfigurationValue.object(["config": value])))
            }
            return (200, latestData)
        }
        let service = mockService()
        let saved = try await service.save(draft, baseline: baseline)
        XCTAssertEqual(saved.readers[0].name, "原生修改")
        XCTAssertEqual(saved.value["provider", "futureOption"].string, "changed globally")
        XCTAssertEqual(ReaderMockProtocol.state.requests.count, 2)
        XCTAssertEqual(ReaderMockProtocol.state.requests.last?.value(forHTTPHeaderField: "if-match"), "revision-one")
        XCTAssertEqual(ReaderMockProtocol.state.requests.last?.value(forHTTPHeaderField: "x-narrason-cloud-voice-deletion"), "1")
        var competing = baseline
        readers = competing.readers; readers[0].tags.append("另一端编辑"); competing.readers = readers
        let competingData = try JSONEncoder().encode(TerminalConfigurationValue.object(["config": competing.value]))
        ReaderMockProtocol.state.install { _ in (200, competingData) }
        do { _ = try await service.save(draft, baseline: baseline); XCTFail("Must reject competing reader edits") }
        catch { XCTAssertTrue(error.localizedDescription.contains("发生变化")) }
        XCTAssertEqual(ReaderMockProtocol.state.requests.count, 1)
    }
    func testMasterUploadCloningAndPreviewUseExistingAPIContract() async throws {
        let fixtureData = try JSONEncoder().encode(TerminalConfigurationValue.object(["config": fixture().value]))
        let audio = Data([1, 2, 3, 4])
        ReaderMockProtocol.state.install { request in
            let path = request.url!.path
            return (200, path.hasSuffix("clone") || request.httpMethod == "POST" && path.hasSuffix("master") ? fixtureData : audio)
        }
        let service = mockService()
        _ = try await service.upload(readerID: "reader_one", soundID: "voice_1", name: "sample.wav", mimeType: "audio/wav", data: audio)
        _ = try await service.clone(readerID: "reader_one", soundID: "voice_1", model: .plus, normalizeVolume: false)
        let master = try await service.master(readerID: "reader_one", soundID: "voice_1")
        let preview = try await service.preview(readerID: "reader_one", soundID: "voice_1", model: .flash, text: "小段试听")
        let complete = try await service.previewReader("reader_one")
        XCTAssertEqual(master, audio); XCTAssertEqual(preview, audio); XCTAssertEqual(complete, audio)
        let requests = ReaderMockProtocol.state.requests
        let upload = try JSONDecoder().decode(TerminalConfigurationValue.self, from: requests[0].httpBody!)
        XCTAssertEqual(upload["data"].string, "data:audio/wav;base64,AQIDBA==")
        let clone = try JSONDecoder().decode(TerminalConfigurationValue.self, from: requests[1].httpBody!)
        XCTAssertEqual(clone["model"].string, TerminalReaderVoiceModel.plus.rawValue)
        XCTAssertEqual(clone["enableVolumeNormalization"].bool, false)
        XCTAssertEqual(clone["maxPromptAudioLength"].number, 30)
        XCTAssertEqual(requests[1].timeoutInterval, 180)
        XCTAssertEqual(requests[3].url?.path, "/prefix/api/personas/reader_one/voices/voice_1/preview")
        let completeBody = try JSONDecoder().decode(TerminalConfigurationValue.self, from: requests[4].httpBody!)
        XCTAssertEqual(completeBody["personaId"].string, "reader_one")
        XCTAssertEqual(completeBody["model"].string, "narrason-auto")
        do { _ = try await service.preview(readerID: "reader_one", soundID: "voice_1", model: .flash, text: String(repeating: "字", count: 241)); XCTFail("Must bound the sample") } catch {}
        do { _ = try await service.master(readerID: "../invalid", soundID: "voice_1"); XCTFail("Must validate identifiers") } catch {}
        XCTAssertEqual(ReaderMockProtocol.state.requests.count, 5)
    }
    private func mockService() -> TerminalReaderService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ReaderMockProtocol.self]
        let cacheRoot = FileManager.default.temporaryDirectory.appendingPathComponent("reader-service-tests-" + UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: cacheRoot) }
        return TerminalReaderService(serviceURL: URL(string: "http://127.0.0.1:17831/prefix")!, session: URLSession(configuration: configuration), cacheRoot: cacheRoot)
    }
}
private final class ReaderMockState: @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable (URLRequest) -> (Int, Data))?
    private var recorded: [URLRequest] = []
    var requests: [URLRequest] { lock.withLock { recorded } }
    func install(_ handler: @escaping @Sendable (URLRequest) -> (Int, Data)) { lock.withLock { self.handler = handler; recorded = [] } }
    func handle(_ request: URLRequest) -> (Int, Data) { lock.withLock { recorded.append(request); return handler!(request) } }
}
private final class ReaderMockProtocol: URLProtocol, @unchecked Sendable {
    static let state = ReaderMockState()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var captured = request
        if captured.httpBody == nil, let stream = captured.httpBodyStream {
            stream.open(); defer { stream.close() }
            var bytes = Data(), buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                bytes.append(buffer, count: count)
            }
            captured.httpBody = bytes
        }
        let (status, data) = Self.state.handle(captured)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
