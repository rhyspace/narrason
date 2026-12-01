import Foundation
import NarrasonLibraryCore
import NarrasonTerminalCore

/// Persona edits are separate from the Mac-owned developer configuration.
/// Immutable receipts preserve concurrent edits even if iCloud reports a conflict.
public struct SharedReaderStore: Sendable {
    let context: LibraryContext?
    let root: URL
    let usesCoordination: Bool
    public init(root: URL) { self.root = root; usesCoordination = true; context = nil }
    public init(context: LibraryContext) { self.context = context; root = context.root; usesCoordination = true }
    init(root: URL, coordinated: Bool) { self.root = root; usesCoordination = coordinated; context = nil }
    var file: URL { root.appendingPathComponent("Config/readers-v1/catalog.json") }
    public func overlay(_ base: TerminalReaderConfiguration) throws -> TerminalReaderConfiguration {
        try context?.validate()
        let access = root.startAccessingSecurityScopedResource()
        defer { if access { root.stopAccessingSecurityScopedResource() } }
        guard FileManager.default.fileExists(atPath: file.path) else { return base }
        return try coordinated { try apply(Data(contentsOf: file), to: base) }
    }
    private func apply(_ data: Data, to base: TerminalReaderConfiguration) throws -> TerminalReaderConfiguration {
        let catalog = try JSONDecoder().decode(TerminalConfigurationValue.self, from: data)
        guard catalog["schema"].number == 1, UUID(uuidString: catalog["revision"].string) != nil else { throw TerminalReaderError("人物配置版本无效。") }
        var result = base
        result.value["personas"] = catalog["personas"]
        result.value["activePersonaId"] = catalog["defaultReaderID"]
        result.cloudVoiceDeletion = Self.deletionSummary(catalog)
        result.readerRevision = catalog["revision"].string
        if let id = result.libraryID, let baseRevision = result.baseRevision {
            result.bindLibrary(id, base: baseRevision, readers: result.readerRevision)
        }
        try result.validate()
        return result
    }
    public func save(_ draft: TerminalReaderConfiguration, baseline: TerminalReaderConfiguration, base: TerminalReaderConfiguration) throws -> TerminalReaderConfiguration {
        try draft.validate()
        guard draft.libraryID == baseline.libraryID, context == nil || baseline.libraryID == context?.id else {
            throw TerminalReaderError("草稿属于另一个资料库，未保存。请返回原库编辑。")
        }
        try context?.validate()
        let access = root.startAccessingSecurityScopedResource()
        defer { if access { root.stopAccessingSecurityScopedResource() } }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        return try coordinated {
            let latest = FileManager.default.fileExists(atPath: file.path) ? try apply(Data(contentsOf: file), to: base) : base
            guard latest.readers == baseline.readers, latest.defaultReaderID == baseline.defaultReaderID else {
                throw TerminalReaderError("另一端已修改人物。草稿已保留，请重新载入后再保存。")
            }
            var ledger = FileManager.default.fileExists(atPath: file.path) ? try JSONDecoder().decode(TerminalConfigurationValue.self, from: Data(contentsOf: file))["voiceDeletions"].array : []
            let before = Self.voiceIDs(latest), after = Self.voiceIDs(draft)
            let tombstones = Set(ledger.map { $0["voiceId"].string })
            guard after.subtracting(before).isDisjoint(with: tombstones) else {
                throw TerminalReaderError("此音色已进入云端删除流程，不能重新引用；请重新复刻。")
            }
            for id in before.subtracting(after).sorted() where !tombstones.contains(id) {
                ledger.append(.object(["voiceId": .string(id), "state": .string("pending"), "attempts": .number(0)]))
            }
            let revision = UUID().uuidString
            let catalog: TerminalConfigurationValue = .object(["voiceDeletions": .array(ledger), "schema": .number(1), "revision": .string(revision), "personas": .array(draft.readers.map(\.value)), "defaultReaderID": .string(draft.defaultReaderID)])
            let data = try persist(catalog)
            return try apply(data, to: base)
        }
    }
    @discardableResult
    func persist(_ catalog: TerminalConfigurationValue) throws -> Data {
        let data = try JSONEncoder().encode(catalog)
        let versions = file.deletingLastPathComponent().appendingPathComponent("revisions")
        try FileManager.default.createDirectory(at: versions, withIntermediateDirectories: true)
        try data.write(to: versions.appendingPathComponent(catalog["revision"].string + ".json"), options: .atomic)
        try data.write(to: file, options: .atomic)
        return data
    }
    func coordinated<T>(_ operation: () throws -> T) throws -> T {
        if let context {
            return try context.withAccess(writing: true) { _ in
                guard NSFileVersion.unresolvedConflictVersionsOfItem(at: file)?.isEmpty != false else { throw TerminalReaderError("iCloud 人物配置存在同步冲突。") }
                return try operation()
            }
        }
        if !usesCoordination { return try operation() }
        var error: NSError?
        var result: Result<T, Error>?
        NSFileCoordinator().coordinate(writingItemAt: file, options: [], error: &error) { _ in
            result = Result {
                guard NSFileVersion.unresolvedConflictVersionsOfItem(at: file)?.isEmpty != false else {
                    throw TerminalReaderError("iCloud 人物配置存在同步冲突，已保留各版本，请先完成同步。")
                }
                return try operation()
            }
        }
        if let error { throw error }
        guard let result else { throw TerminalReaderError("无法访问共享人物配置。") }
        return try result.get()
    }
}
