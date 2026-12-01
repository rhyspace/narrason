import Foundation
import NarrasonLibraryCore

/// Preserve service-owned fields verbatim while native clients edit reader-owned values.
public enum TerminalConfigurationValue: Codable, Equatable, Sendable {
    case object([String: Self]), array([Self]), string(String), number(Double), bool(Bool), null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([String: Self].self) { self = .object(value) }
        else { self = .array(try container.decode([Self].self)) }
    }
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
    public var object: [String: Self] { if case .object(let value) = self { value } else { [:] } }
    public var array: [Self] { if case .array(let value) = self { value } else { [] } }
    public var string: String { if case .string(let value) = self { value } else { "" } }
    public var number: Double? { if case .number(let value) = self { value } else { nil } }
    public var bool: Bool? { if case .bool(let value) = self { value } else { nil } }

    public subscript(_ path: String...) -> Self {
        get { value(at: path[...]) }
        set { set(newValue, at: path[...]) }
    }
    private func value(at path: ArraySlice<String>) -> Self {
        guard let key = path.first else { return self }
        return (object[key] ?? .null).value(at: path.dropFirst())
    }
    private mutating func set(_ value: Self, at path: ArraySlice<String>) {
        guard let key = path.first else { self = value; return }
        var fields = object
        var child = fields[key] ?? .null
        child.set(value, at: path.dropFirst())
        fields[key] = child
        self = .object(fields)
    }
}

public enum TerminalReaderTextField: Sendable {
    case name, avatar, language, richLanguageTags, instructions
    public var path: [String] {
        switch self {
        case .name: ["name"]
        case .avatar: ["avatar"]
        case .language: ["language", "prompt"]
        case .richLanguageTags: ["language", "richLanguageTags"]
        case .instructions: ["performance", "instructions"]
        }
    }
}
public enum TerminalReaderNumberField: Sendable {
    case compression, temperature, speed, pitch, volume
    public var path: [String] {
        switch self {
        case .compression: ["language", "targetRatio"]
        case .temperature: ["language", "temperature"]
        case .speed: ["voice", "speed"]
        case .pitch: ["voice", "pitch"]
        case .volume: ["voice", "volume"]
        }
    }
    public var defaultValue: Double {
        switch self { case .compression: 0.7; case .temperature: 0.3; case .speed, .pitch: 1; case .volume: 50 }
    }
}

public struct TerminalEditableReader: Identifiable, Equatable, Sendable {
    public var value: TerminalConfigurationValue
    public init(value: TerminalConfigurationValue) { self.value = value }
    public var id: String { get { value["id"].string } set { value["id"] = .string(newValue) } }
    public var name: String { value["name"].string }
    public var orderedNames: [String] {
        get { [name] + value["aliases"].array.map(\.string).filter { $0.caseInsensitiveCompare(name) != .orderedSame } }
        set {
            guard let first = newValue.first else { return }
            setText(.name, first)
            value["aliases"] = .array(newValue.dropFirst().map(TerminalConfigurationValue.string))
        }
    }
    public var avatar: String { value["avatar"].string }
    public var terminalPersona: TerminalPersona? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(TerminalPersona.self, from: data)
    }
    public var languageStyleEnabled: Bool {
        get { value["language", "rewriteEnabled"].bool ?? true }
        set { value["language", "rewriteEnabled"] = .bool(newValue) }
    }
    public var emotionTagsEnabled: Bool {
        get { value["language", "emotionTagsEnabled"].bool ?? false }
        set { value["language", "emotionTagsEnabled"] = .bool(newValue) }
    }
    public var vocalizationTagsEnabled: Bool {
        get { value["language", "vocalizationTagsEnabled"].bool ?? false }
        set { value["language", "vocalizationTagsEnabled"] = .bool(newValue) }
    }
    public var instructionsEnabled: Bool {
        get { value["performance", "instructionsEnabled"].bool ?? false }
        set { value["performance", "instructionsEnabled"] = .bool(newValue) }
    }
    public var richLanguageTagsEnabled: Bool {
        get { value["language", "richLanguageTagsEnabled"].bool ?? !text(.richLanguageTags).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        set { value["language", "richLanguageTagsEnabled"] = .bool(newValue) }
    }
    public var tags: [String] {
        get { value["tags"].array.map(\.string) }
        set { value["tags"] = .array(newValue.map(TerminalConfigurationValue.string)) }
    }
    public var activeSoundID: String {
        get { value["voice", "activeIdentityId"].string }
        set { value["voice", "activeIdentityId"] = .string(newValue) }
    }
    public var sounds: [TerminalReaderSound] {
        get { value["voice", "identities"].array.map(TerminalReaderSound.init) }
        set { value["voice", "identities"] = .array(newValue.map(\.value)) }
    }
    public func text(_ field: TerminalReaderTextField) -> String { read(field.path).string }
    public mutating func setText(_ field: TerminalReaderTextField, _ text: String) { write(field.path, .string(text)) }
    public func number(_ field: TerminalReaderNumberField) -> Double { read(field.path).number ?? field.defaultValue }
    public mutating func setNumber(_ field: TerminalReaderNumberField, _ number: Double) { write(field.path, .number(number)) }
    private func read(_ path: [String]) -> TerminalConfigurationValue { path.reduce(value) { $0[$1] } }
    private mutating func write(_ path: [String], _ newValue: TerminalConfigurationValue) {
        if path.count == 1 { value[path[0]] = newValue }
        else { value[path[0], path[1]] = newValue }
    }
    public mutating func touch() { value["updatedAt"] = .string(ISO8601DateFormatter().string(from: Date())) }

    public func copyAsNewReader() -> Self {
        var copy = self
        copy.id = "reader_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)
        copy.setText(.name, "新朗读者")
        copy.value["aliases"] = .array([])
        copy.setText(.avatar, "")
        copy.value["description"] = .string("")
        copy.tags = []
        copy.languageStyleEnabled = true
        copy.emotionTagsEnabled = false
        copy.vocalizationTagsEnabled = false
        copy.value["language", "richLanguageTagsEnabled"] = .bool(false)
        copy.instructionsEnabled = false
        let sound = TerminalReaderSound.new(index: 1)
        copy.sounds = [sound]
        copy.activeSoundID = sound.id
        copy.value["createdAt"] = .string(ISO8601DateFormatter().string(from: Date()))
        copy.touch()
        return copy
    }
}

public enum TerminalReaderVoiceModel: String, CaseIterable, Identifiable, Sendable {
    case flash31 = "qwen-audio-3.1-tts-flash", flash = "qwen-audio-3.0-tts-flash", plus = "qwen-audio-3.0-tts-plus"
    public var id: String { rawValue }
    public var title: String { switch self { case .flash31: "3.1 Flash"; case .flash: "3.0 Flash"; case .plus: "3.0 Plus" } }
    public var voicesKey: String { switch self { case .flash31: "flash31Voices"; case .flash: "flashVoices"; case .plus: "plusVoices" } }
    public var voiceIDKey: String { switch self { case .flash31: "flash31VoiceId"; case .flash: "flashVoiceId"; case .plus: "plusVoiceId" } }
}

public struct TerminalReaderClone: Identifiable, Equatable, Sendable {
    public let value: TerminalConfigurationValue
    public var id: String { value["voiceId"].string }
    public var dateLabel: String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = formatter.date(from: value["createdAt"].string) ?? ISO8601DateFormatter().date(from: value["createdAt"].string) else { return "已保存" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

public struct TerminalReaderSound: Identifiable, Equatable, Sendable {
    public var value: TerminalConfigurationValue
    public init(value: TerminalConfigurationValue) { self.value = value }
    public var id: String { value["id"].string }
    public var name: String { get { value["name"].string } set { value["name"] = .string(newValue) } }
    public var masterName: String { value["masterName"].string }
    public var hasMaster: Bool { !value["masterFile"].string.isEmpty }
    public var normalizeVolume: Bool {
        get { value["enableVolumeNormalization"].bool ?? true }
        set { value["enableVolumeNormalization"] = .bool(newValue) }
    }
    public var previewPrompt: String {
        get { value["previewPrompt"].string }
        set { value["previewPrompt"] = .string(newValue) }
    }
    public func voiceID(_ model: TerminalReaderVoiceModel) -> String { value[model.voiceIDKey].string }
    public func clones(_ model: TerminalReaderVoiceModel) -> [TerminalReaderClone] {
        if case .array(let entries) = value[model.voicesKey] { return entries.map { TerminalReaderClone(value: $0) } }
        let id = voiceID(model)
        return id.isEmpty ? [] : [TerminalReaderClone(value: .object(["voiceId": .string(id)]))]
    }
    public mutating func selectClone(_ id: String, model: TerminalReaderVoiceModel) {
        guard clones(model).contains(where: { $0.id == id }) else { return }
        value[model.voicesKey] = .array(clones(model).map(\.value))
        value[model.voiceIDKey] = .string(id)
    }
    public mutating func removeClone(_ id: String, model: TerminalReaderVoiceModel) {
        let remaining = clones(model).filter { $0.id != id }
        value[model.voicesKey] = .array(remaining.map(\.value))
        if voiceID(model) == id { value[model.voiceIDKey] = .string(remaining.last?.id ?? "") }
    }

    public static let prompts = [
        "清晨的光落在窗边，今天也适合认真讲一个好故事。",
        "真正让人记住的，往往不是答案，而是抵达答案的过程。",
        "慢一点听，你会发现每个细节都在悄悄改变故事的方向。",
        "我们从一个简单的问题开始，再一起看见它背后的完整世界。",
        "此刻，让声音带着温度，把复杂的内容讲得清楚又自然。",
    ]
    public static func new(index: Int) -> Self {
        Self(value: .object([
            "id": .string("voice_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)),
            "name": .string(String(format: "声音 %02d", index)), "flashVoiceId": .string(""), "plusVoiceId": .string(""),
            "enableVolumeNormalization": .bool(true), "previewPrompt": .string(prompts[(index - 1) % prompts.count]),
        ]))
    }
}

public struct TerminalCloudVoiceDeletion: Equatable, Sendable {
    public let pendingCount: Int
    public let message: String
    public init(pendingCount: Int = 0, message: String = "") {
        self.pendingCount = pendingCount; self.message = message
    }
    init(response: TerminalConfigurationValue) {
        let summary = response["cloudVoiceDeletion"]
        pendingCount = Int(summary["pendingCount"].number ?? 0)
        message = summary["message"].string
    }
}

public struct TerminalReaderConfiguration: Equatable, Sendable {
    public var value: TerminalConfigurationValue
    public var revision: String?
    public var libraryID: UUID?
    public var baseRevision: String?
    public var readerRevision: String?
    public var catalogUpdatedAt: String?
    public var cloudVoiceDeletion = TerminalCloudVoiceDeletion()
    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.value == rhs.value }
    public init(value: TerminalConfigurationValue) { self.value = value }
    public init(responseData: Data) throws {
        let response = try JSONDecoder().decode(TerminalConfigurationValue.self, from: responseData)
        libraryID = UUID(uuidString: response["libraryID"].string)
        baseRevision = response["baseRevision"].string.isEmpty ? nil : response["baseRevision"].string
        readerRevision = response["readerRevision"].string.isEmpty ? nil : response["readerRevision"].string
        value = response["config"]
        value["previewRevision"] = response["previewRevision"]
        revision = response["configRevision"].string.isEmpty ? nil : response["configRevision"].string
        catalogUpdatedAt = response["readerCatalogUpdatedAt"].string.isEmpty ? nil : response["readerCatalogUpdatedAt"].string
        cloudVoiceDeletion = TerminalCloudVoiceDeletion(response: response)
        guard !readers.isEmpty else { throw TerminalReaderError("服务未返回可用的朗读者配置。") }
    }
    public mutating func bindLibrary(_ id: UUID, base: String, readers: String? = nil) {
        libraryID = id; baseRevision = base; readerRevision = readers
        revision = LibraryRevision.combined(libraryID: id, base: base, readers: readers)
    }
    public var envelope: TerminalConfigurationValue {
        .object(["config": value, "configRevision": revision.map(TerminalConfigurationValue.string) ?? .null,
                 "libraryID": libraryID.map { .string($0.uuidString) } ?? .null,
                 "baseRevision": baseRevision.map(TerminalConfigurationValue.string) ?? .null,
                 "readerRevision": readerRevision.map(TerminalConfigurationValue.string) ?? .null])
    }
    public var readers: [TerminalEditableReader] {
        get { value["personas"].array.map(TerminalEditableReader.init) }
        set { value["personas"] = .array(newValue.map(\.value)) }
    }
    public var defaultReaderID: String {
        get { value["activePersonaId"].string }
        set { value["activePersonaId"] = .string(newValue) }
    }
    /// Preserve an existing default when opening a directory that predates ordered defaults.
    public mutating func placeDefaultReaderFirst() {
        var entries = readers
        guard let index = entries.firstIndex(where: { $0.id == defaultReaderID }), index != 0 else { return }
        entries.insert(entries.remove(at: index), at: 0)
        readers = entries
    }
    /// Destination is the reader's final index, including when moving down the directory.
    public mutating func moveReader(from source: Int, to destination: Int) {
        var entries = readers
        guard entries.indices.contains(source), entries.indices.contains(destination), source != destination else { return }
        entries.insert(entries.remove(at: source), at: destination)
        readers = entries
        defaultReaderID = entries[0].id
    }
    /// Native List destinations refer to insertion gaps before the source rows are removed.
    public mutating func moveReaders(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        let entries = readers
        guard !offsets.isEmpty, offsets.allSatisfy({ entries.indices.contains($0) }),
              (0...entries.count).contains(destination) else { return }
        let moved = offsets.map { entries[$0] }
        var remaining = entries.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        let insertion = destination - offsets.filter { $0 < destination }.count
        remaining.insert(contentsOf: moved, at: insertion)
        guard remaining != entries else { return }
        readers = remaining
        defaultReaderID = remaining[0].id
    }
    public var enabledModels: [TerminalReaderVoiceModel] {
        value["provider", "enabledModels"].array.compactMap { TerminalReaderVoiceModel(rawValue: $0.string) }
    }
    public func validate() throws {
        guard !readers.isEmpty else { throw TerminalReaderError("至少保留一位朗读者。") }
        var ids = Set<String>(), tags = Set<String>(), names = Set<String>()
        for reader in readers {
            guard reader.orderedNames.count <= 25 else { throw TerminalReaderError("每位朗读者最多 25 个名称。") }
            for (index, name) in reader.orderedNames.enumerated() {
                let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !key.isEmpty, name.utf16.count <= (index == 0 ? 80 : 40), !name.contains("【"), !name.contains("】"), names.insert(key).inserted else {
                    throw TerminalReaderError("名称不能为空、不能包含【】，且须在所有朗读者中唯一。")
                }
            }
            guard reader.id.range(of: "^[A-Za-z][A-Za-z0-9_-]{0,63}$", options: .regularExpression) != nil,
                  ids.insert(reader.id).inserted else { throw TerminalReaderError("朗读者 ID 须唯一，以英文字母开头，最多 64 字符。") }
            guard !reader.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, reader.name.count <= 80 else {
                throw TerminalReaderError("朗读者名称不能为空，最多 80 字。")
            }
            guard !reader.sounds.isEmpty, reader.sounds.contains(where: { $0.id == reader.activeSoundID }) else {
                throw TerminalReaderError("每位朗读者至少保留一组声音，并选定当前声音。")
            }
            for (field, range) in [(TerminalReaderNumberField.compression, 0.3...1.2), (.temperature, 0.0...1.0), (.speed, 0.5...2.0), (.pitch, 0.5...2.0), (.volume, 0.0...100.0)] {
                let number = reader.number(field)
                guard number.isFinite, range.contains(number), field != .volume || number == number.rounded() else { throw TerminalReaderError("参数超出允许的范围，音量须为整数。") }
            }
            var soundIDs = Set<String>()
            for sound in reader.sounds {
                guard sound.id.range(of: "^[A-Za-z][A-Za-z0-9_-]{0,63}$", options: .regularExpression) != nil,
                      soundIDs.insert(sound.id).inserted, !sound.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      sound.name.utf16.count <= 80, !sound.previewPrompt.isEmpty, sound.previewPrompt.utf16.count <= 240 else { throw TerminalReaderError("声音须有唯一的有效 ID、名称和 1–240 字试听文案。") }
            }
            guard reader.tags.count <= 24 else { throw TerminalReaderError("每位朗读者最多 24 个标签。") }
            for tag in reader.tags {
                let normalized = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !normalized.isEmpty, tag.count <= 40, !["自动", "auto"].contains(normalized), tags.insert(normalized).inserted else {
                    throw TerminalReaderError("标签最多 40 字，须全局唯一，且不能是“自动”。")
                }
            }
            for (field, maximum) in [(TerminalReaderTextField.language, 4000), (.richLanguageTags, 1600), (.instructions, 1600)] {
                guard reader.text(field).utf16.count <= maximum else { throw TerminalReaderError("提示词超过允许的长度。") }
            }
        }
        guard readers.contains(where: { $0.id == defaultReaderID }) else { throw TerminalReaderError("请选择默认朗读者。") }
    }
}

public struct TerminalReaderError: LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// Shared native editor APIs. Configuration editing does not depend on any HTML or platform view.
public protocol TerminalReaderConfigurationService: Sendable {
    func configuration() async throws -> TerminalReaderConfiguration
    func availableConfiguration() async throws -> TerminalReaderConfiguration
    func save(_ draft: TerminalReaderConfiguration, baseline: TerminalReaderConfiguration) async throws -> TerminalReaderConfiguration
    func retryCloudVoiceDeletion() async throws -> TerminalCloudVoiceDeletion
    func upload(readerID: String, soundID: String, name: String, mimeType: String, data: Data) async throws -> TerminalReaderConfiguration
    func clone(readerID: String, soundID: String, model: TerminalReaderVoiceModel, normalizeVolume: Bool) async throws -> TerminalReaderConfiguration
    func master(readerID: String, soundID: String) async throws -> Data
    func preview(readerID: String, soundID: String, model: TerminalReaderVoiceModel, text: String) async throws -> Data
    func previewReader(_ readerID: String) async throws -> Data
}

public struct TerminalReaderService: TerminalReaderConfigurationService {
    private let transport: TerminalConfigurationTransport
    private let session: URLSession
    private let resources: TerminalReaderResourceStore
    public init(serviceURL: URL, session: URLSession = .shared, cacheRoot: URL? = nil, library: TerminalHistoryStore = TerminalHistoryStore()) {
        transport = TerminalConfigurationTransport(serviceURL: serviceURL)
        self.session = session
        resources = TerminalReaderResourceStore(serviceURL: serviceURL, library: library, cacheRoot: cacheRoot)
    }
    private func send(_ path: String, method: String = "GET", body: TerminalConfigurationValue? = nil, revision: String? = nil) async throws -> Data {
        var request = try transport.request(path: path, method: method, body: try body.map { try JSONEncoder().encode($0) },
                                            headers: (body == nil ? [:] : ["content-type": "application/json"]).merging(revision.map { ["if-match": $0] } ?? [:]) { _, new in new }.merging(["x-narrason-cloud-voice-deletion": "1"]) { _, new in new })
        request.timeoutInterval = 180
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else {
            let payload = try? JSONDecoder().decode(TerminalConfigurationValue.self, from: data)
            let error = payload?["error"] ?? .null
            let message = error.string.isEmpty ? error["message"].string : error.string
            throw TerminalReaderError(message.isEmpty ? "请求失败（\(http.statusCode)）" : message)
        }
        return data
    }
    public func configuration() async throws -> TerminalReaderConfiguration {
        let configuration = try await TerminalReaderConfiguration(responseData: send("/api/config"))
        resources.remember(configuration)
        return configuration
    }
    /// Files first; network only when the shared catalog is missing and cache is stale.
    public func availableConfiguration() async throws -> TerminalReaderConfiguration {
        let resources = resources
        let cloud = await Task.detached(priority: .utility, operation: { try? resources.cloudConfiguration() }).value
        if let cloud, cloud.catalogUpdatedAt != nil {
            let missingAvatar = cloud.readers.contains { !$0.value["avatarFile"].string.isEmpty && $0.avatar.isEmpty }
            if !missingAvatar || !resources.needsServiceRefresh() { return cloud }
        }
        let cached = cloud ?? resources.cachedConfiguration()
        if let cached, !resources.needsServiceRefresh() { return cached }
        resources.markServiceRefreshAttempt()
        do { return try await configuration() }
        catch { if let cached { return cached }; throw error }
    }
    public func save(_ draft: TerminalReaderConfiguration, baseline: TerminalReaderConfiguration) async throws -> TerminalReaderConfiguration {
        try draft.validate()
        // Retain fresh global settings, and detect competing persona edits rather than overwrite them.
        var latest = try await configuration()
        guard latest.readers == baseline.readers, latest.defaultReaderID == baseline.defaultReaderID else {
            throw TerminalReaderError("服务上的朗读者配置已发生变化。请保留当前草稿，重新载入后再编辑。")
        }
        latest.readers = draft.readers
        latest.defaultReaderID = draft.defaultReaderID
        return try await TerminalReaderConfiguration(responseData: send("/api/config", method: "PUT", body: latest.value, revision: latest.revision))
    }
    public func retryCloudVoiceDeletion() async throws -> TerminalCloudVoiceDeletion {
        let data = try await send("/api/voice-deletions/retry", method: "POST")
        return TerminalCloudVoiceDeletion(response: try JSONDecoder().decode(TerminalConfigurationValue.self, from: data))
    }
    private func path(readerID: String, soundID: String, action: String) throws -> String {
        let valid = "^[A-Za-z][A-Za-z0-9_-]{0,63}$"
        guard readerID.range(of: valid, options: .regularExpression) != nil,
              soundID.range(of: valid, options: .regularExpression) != nil else { throw TerminalReaderError("请先保存有效的朗读者与声音 ID。") }
        return "/api/personas/\(readerID)/voices/\(soundID)/\(action)"
    }
    public func upload(readerID: String, soundID: String, name: String, mimeType: String, data: Data) async throws -> TerminalReaderConfiguration {
        guard data.count <= 20 * 1024 * 1024 else { throw TerminalReaderError("模板录音不能超过 20 MB。") }
        let body: TerminalConfigurationValue = .object(["fileName": .string(name), "mimeType": .string(mimeType),
            "data": .string("data:\(mimeType);base64," + data.base64EncodedString())])
        return try await TerminalReaderConfiguration(responseData: send(try path(readerID: readerID, soundID: soundID, action: "master"), method: "POST", body: body))
    }
    public func clone(readerID: String, soundID: String, model: TerminalReaderVoiceModel, normalizeVolume: Bool) async throws -> TerminalReaderConfiguration {
        let body: TerminalConfigurationValue = .object(["model": .string(model.rawValue), "enableVolumeNormalization": .bool(normalizeVolume), "maxPromptAudioLength": .number(30)])
        return try await TerminalReaderConfiguration(responseData: send(try path(readerID: readerID, soundID: soundID, action: "clone"), method: "POST", body: body))
    }
    public func master(readerID: String, soundID: String) async throws -> Data {
        try await send(try path(readerID: readerID, soundID: soundID, action: "master"))
    }
    public func preview(readerID: String, soundID: String, model: TerminalReaderVoiceModel, text: String) async throws -> Data {
        guard !text.isEmpty, text.utf16.count <= 240 else { throw TerminalReaderError("试听文案须为 1–240 字。") }
        return try await send(try path(readerID: readerID, soundID: soundID, action: "preview"), method: "POST",
                             body: .object(["model": .string(model.rawValue), "text": .string(text)]))
    }
    public func previewReader(_ readerID: String) async throws -> Data {
        try await send("/api/preview", method: "POST", body: .object(["personaId": .string(readerID), "model": .string("narrason-auto")]))
    }
}
