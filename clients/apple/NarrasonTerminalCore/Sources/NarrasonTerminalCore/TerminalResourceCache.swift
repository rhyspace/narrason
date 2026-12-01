import CryptoKit
import Foundation

/// Device-local, disposable data. Never a second synchronization authority.
struct TerminalResourceCache: Sendable {
    let directory: URL

    init(scope: String, root: URL? = nil) {
        let base = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Narrason/ResourceCache", isDirectory: true)
        directory = base.appendingPathComponent(Self.digest(scope), isDirectory: true)
    }

    static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func data(_ key: String) -> Data? { try? Data(contentsOf: url(key)) }
    func value<T: Decodable>(_ key: String, as type: T.Type) -> T? {
        data(key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
    func write<T: Encodable>(_ value: T, key: String) throws { try write(JSONEncoder().encode(value), key: key) }
    func write(_ data: Data, key: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url(key), options: .atomic)
    }
    func copyFile(_ source: URL, key: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try FileManager.default.copyItem(at: source, to: temporary)
        if FileManager.default.fileExists(atPath: url(key).path) { return }
        try FileManager.default.moveItem(at: temporary, to: url(key))
    }
    func remove(_ key: String) { try? FileManager.default.removeItem(at: url(key)) }
    func prune(maximumBytes: Int) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return }
        let records = files.compactMap { file -> (URL, Int, Date)? in
            guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return nil }
            return (file, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }.sorted { $0.2 < $1.2 }
        var total = records.reduce(0) { $0 + $1.1 }
        for record in records where total > maximumBytes {
            if (try? FileManager.default.removeItem(at: record.0)) != nil { total -= record.1 }
        }
    }
    private func url(_ key: String) -> URL { directory.appendingPathComponent(Self.digest(key)) }
}

/// Reader snapshots and auditions are scoped to both the service and selected library.
public struct TerminalReaderResourceStore: Sendable {
    private let cache: TerminalResourceCache
    private let library: TerminalHistoryStore
    private let serviceScope: String

    public init(serviceURL: URL, library: TerminalHistoryStore = TerminalHistoryStore(), cacheRoot: URL? = nil) {
        self.library = library
        serviceScope = TerminalResourceCache.digest(NarrasonTerminalClient.normalizedServiceURL(serviceURL).absoluteString)
        cache = TerminalResourceCache(scope: "readers:" + NarrasonTerminalClient.normalizedServiceURL(serviceURL).absoluteString
            + ":" + library.cacheNamespace, root: cacheRoot)
    }

    private struct Snapshot: Codable {
        let value: TerminalConfigurationValue
        let fetchedAt: Date
        let catalogUpdatedAt: String?
    }

    public func cachedConfiguration() -> TerminalReaderConfiguration? {
        guard library.location != .unavailable else { return nil }
        guard let snapshot = cache.value("configuration", as: Snapshot.self) else { return nil }
        var result = TerminalReaderConfiguration(value: snapshot.value)
        result.libraryID = library.context?.id
        result.catalogUpdatedAt = snapshot.catalogUpdatedAt
        return result
    }

    public func remember(_ configuration: TerminalReaderConfiguration, fetchedFromService: Bool = true) {
        // Cache only reader-owned values and model availability, never credentials/global settings.
        let value: TerminalConfigurationValue = .object([
            "personas": configuration.value["personas"],
            "activePersonaId": configuration.value["activePersonaId"],
            "provider": .object(["enabledModels": configuration.value["provider", "enabledModels"]]),
            "previewRevision": configuration.value["previewRevision"],
        ])
        let previousDate = cache.value("configuration", as: Snapshot.self)?.fetchedAt ?? .distantPast
        try? cache.write(Snapshot(value: value, fetchedAt: fetchedFromService ? Date() : previousDate,
            catalogUpdatedAt: configuration.catalogUpdatedAt), key: "configuration")
    }

    func needsServiceRefresh(now: Date = Date()) -> Bool {
        guard let snapshot = cache.value("configuration", as: Snapshot.self) else { return true }
        let lastAttempt = cache.value("serviceRefreshAttempt", as: Date.self) ?? .distantPast
        return now.timeIntervalSince(max(snapshot.fetchedAt, lastAttempt)) >= 60
    }
    func markServiceRefreshAttempt() { try? cache.write(Date(), key: "serviceRefreshAttempt") }

    /// Catalog membership is authoritative: never scan archived persona directories.
    public func cloudConfiguration() throws -> TerminalReaderConfiguration? {
        let catalog: TerminalConfigurationValue
        if let data = try library.readSharedResource("Avatars/catalog.json") {
            catalog = try JSONDecoder().decode(TerminalConfigurationValue.self, from: data)
        } else {
            // Older servers already publish per-person files. Only refresh known members;
            // membership/default/order still require the periodic service snapshot.
            guard let cached = cachedConfiguration() else { return nil }
            var entries = cached.readers.map(\.value)
            for index in entries.indices {
                let id = entries[index]["id"].string
                guard let data = try? library.readSharedResource("Avatars/" + id + "/persona.json"),
                      let person = try? JSONDecoder().decode(TerminalConfigurationValue.self, from: data),
                      person["id"].string == id,
                      person["updatedAt"].string >= entries[index]["updatedAt"].string else { continue }
                entries[index] = person
            }
            catalog = .object(["schemaVersion": .number(1), "personas": .array(entries),
                "activePersonaId": cached.value["activePersonaId"], "enabledModels": cached.value["provider", "enabledModels"],
                "previewRevision": cached.value["previewRevision"]])
        }
        guard catalog["schemaVersion"].number == 1 else { throw TerminalReaderError("人物目录版本暂不支持，请连接服务刷新。") }
        let updatedAt = catalog["updatedAt"].string
        if let last = cachedConfiguration()?.catalogUpdatedAt, updatedAt < last {
            return cachedConfiguration() // iCloud still has the pre-save snapshot.
        }
        var value: TerminalConfigurationValue = .object([
            "personas": catalog["personas"], "activePersonaId": catalog["activePersonaId"],
            "provider": .object(["enabledModels": catalog["enabledModels"]]),
            "previewRevision": catalog["previewRevision"],
        ])
        var readers = value["personas"].array
        guard !readers.isEmpty else { throw TerminalReaderError("iCloud 人物目录不完整。") }
        let old = cachedConfiguration()?.readers ?? []
        for index in readers.indices {
            let reference = readers[index]["avatarFile"].string
            if reference.isEmpty { readers[index]["avatar"] = .string(""); continue }
            if let bytes = try? library.readSharedResource(reference),
               bytes.count <= NarrasonTerminalContract.avatarMaxCharacters {
                let mime = reference.hasSuffix(".png") ? "png" : reference.hasSuffix(".webp") ? "webp" : "jpeg"
                readers[index]["avatar"] = .string("data:image/" + mime + ";base64," + bytes.base64EncodedString())
            } else {
                // A cloud placeholder must not erase a previously downloaded avatar.
                let previous = old.first { $0.id == readers[index]["id"].string && $0.value["avatarFile"].string == reference }
                readers[index]["avatar"] = .string(previous?.avatar ?? "")
            }
        }
        value["personas"] = .array(readers)
        var result = TerminalReaderConfiguration(value: value)
        result.catalogUpdatedAt = updatedAt.isEmpty ? nil : updatedAt
        guard result.readers.contains(where: { $0.id == result.defaultReaderID }) else {
            throw TerminalReaderError("iCloud 默认人物尚未同步完成。")
        }
        remember(result, fetchedFromService: false)
        return result
    }

    func asset(_ reference: String) throws -> Data? {
        let key = "asset:" + reference
        if let bytes = cache.data(key) { return bytes }
        guard let bytes = try library.readSharedResource(reference) else { return nil }
        try? cache.write(bytes, key: key)
        return bytes
    }

    func auditionKey(reader: TerminalEditableReader, sound: TerminalReaderSound?, model: String, executionRevision: String = "") throws -> String {
        var fields = reader.value
        // Names, tags, artwork and unrelated sounds do not affect synthesis.
        fields["name"] = .null; fields["avatar"] = .null; fields["avatarFile"] = .null
        fields["tags"] = .null; fields["createdAt"] = .null; fields["updatedAt"] = .null
        if let sound { fields["voice", "identities"] = .array([sound.value]) }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return "audition:" + serviceScope + ":" + executionRevision + ":" + model + ":" + TerminalResourceCache.digest(String(decoding: try encoder.encode(fields), as: UTF8.self))
    }
    func rememberAsset(_ data: Data, reference: String) { try? cache.write(data, key: "asset:" + reference) }
    func audition(_ key: String, readerID: String) -> Data? {
        if let data = cache.data(key) { return data }
        guard let data = try? library.readSharedResource(auditionReference(key, readerID: readerID)) else { return nil }
        try? cache.write(data, key: key)
        return data
    }
    func rememberAudition(_ data: Data, key: String, readerID: String) {
        try? cache.write(data, key: key)
        // Shared samples are regenerable; a failed iCloud write must not fail playback.
        try? library.writeSharedPreview(data, reference: auditionReference(key, readerID: readerID))
    }
    private func auditionReference(_ key: String, readerID: String) -> String {
        "Avatars/" + readerID + "/previews/" + TerminalResourceCache.digest(key) + ".mp3"
    }

    struct Draft: Codable {
        let value: TerminalConfigurationValue
        let baseline: TerminalConfigurationValue
        let selection: Int?
        var libraryID: UUID? = nil
    }
    func cachedDraft() -> Draft? { cache.value("draft", as: Draft.self) }
    func rememberDraft(_ draft: TerminalReaderConfiguration?, baseline: TerminalReaderConfiguration?, selection: Int?) {
        guard let draft, let baseline, draft != baseline else { cache.remove("draft"); return }
        func fields(_ config: TerminalReaderConfiguration) -> TerminalConfigurationValue {
            .object(["personas": config.value["personas"], "activePersonaId": config.value["activePersonaId"],
                     "provider": .object(["enabledModels": config.value["provider", "enabledModels"]]),
                     "previewRevision": config.value["previewRevision"]])
        }
        try? cache.write(Draft(value: fields(draft), baseline: fields(baseline), selection: selection, libraryID: draft.libraryID), key: "draft")
    }
}

extension TerminalReaderConfiguration {
    public var terminalConfiguration: TerminalConfiguration? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(TerminalConfiguration.self, from: data)
    }
}
