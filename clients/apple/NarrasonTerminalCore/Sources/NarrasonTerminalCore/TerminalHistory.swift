import Foundation
import CryptoKit
import NarrasonLibraryCore

public struct TerminalHistoryEntry: Codable, Identifiable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let title: String
    /// Lucide icon name selected from the completed article; absent on older recordings.
    public let iconName: String?
    public let script: String
    /// `nil` is retained for recordings created before original text was saved.
    public let originalText: String?
    /// Repairs reversible clipboard mojibake for presentation without changing
    /// the immutable history package or its stored metadata.
    public var readableTitle: String { TerminalInputText.recoverClipboardText(title) }
    /// Repairs the reading surface without rewriting immutable history packages.
    public var readableOriginalText: String? { originalText.map(TerminalInputText.recoverClipboardText) }
    public let sampleRate: Int
    /// Duration of the completed mono Int16 PCM recording, in seconds.
    public let durationSeconds: Double?
    public let voice: String
    public let speed: Double
    public let compression: Double
    public let inputChars: Int
    public let statistics: TerminalTextStatistics?
    /// Creation surface, independent of the device currently replaying this entry.
    public let sourceTerminalID: String?
    /// Schema version belongs in metadata, not in the user-visible directory.
    public var libraryID: UUID? = nil
    /// Runtime location, separate from creation provenance (explicit imports
    /// may retain another creation libraryID). Prevents stale UI actions after switching.
    public var containingLibraryID: UUID? = nil
    public var formatVersion: Int? = NarrasonTerminalContract.historySchemaVersion

    /// Derived from package location; immutable record.json stays untouched.
    public var favorite: Bool? = nil
    public var isFavorite: Bool { favorite == true }

    public var sourceTerminalLabel: String {
        switch sourceTerminalID {
        // Earlier local Mac builds persisted this ID. Recognize it without
        // rewriting immutable recording packages.
        case NarrasonTerminalContract.macOSTerminalID, "narrason-macos-local": "Mac"
        case NarrasonTerminalContract.iOSTerminalID: "iOS"
        default: "来源未知"
        }
    }
}

/// Completed recordings only. Each package can include its source text so a
/// listener can compare it with the generated oralization script later.
public struct TerminalHistoryStore: Sendable {
    fileprivate static let pendingLock = NSRecursiveLock()
    /// The one Documents container shared by the iPhone, iPad, and macOS app.
    /// This identifier must also be present in both app targets' iCloud capability.
    public static let iCloudContainerIdentifier = "iCloud.com.caoyunyu.narrason"

    public enum Location: Sendable, Equatable {
        case iCloud
        case userSelected
        case localFallback
        case custom
        case unavailable
    }

    public let directory: URL
    public let context: LibraryContext?
    private let unavailableReason: String?
    public var cacheNamespace: String { context?.cacheNamespace ?? directory.standardizedFileURL.path }
    public var favoritesDirectory: URL {
        (location == .custom ? directory : directory.deletingLastPathComponent()).appendingPathComponent("Favorites", isDirectory: true)
    }
    private var coordinationRoot: URL { location == .custom ? directory : directory.deletingLastPathComponent() }

    public let location: Location
    private let selectedRoot: URL?
    private static let selectedFolderKey = "Narrason.history.selectedFolderBookmark"
    private static let defaultICloudFolderKey = "Narrason.history.useDefaultICloudFolder"

    init(selectedFolder: URL, accessRoot: URL? = nil) {
        context = nil; unavailableReason = nil
        selectedRoot = accessRoot ?? selectedFolder
        directory = selectedFolder.appendingPathComponent("History", isDirectory: true)
        location = .userSelected
    }

    public init(context: LibraryContext) {
        self.context = context; selectedRoot = nil; unavailableReason = nil
        directory = context.history; location = .userSelected
    }

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory; location = .custom; selectedRoot = nil
            context = nil; unavailableReason = nil
        } else if let current = try? LibrarySelection.current() {
            self = Self(context: current)
        } else {
            context = nil; selectedRoot = nil; self.directory = Self.localHistoryDirectory
            let defaults = UserDefaults.standard
            let hasSelection = defaults.data(forKey: LibrarySelection.key) != nil
                || LibrarySelection.legacyKeys.contains { defaults.data(forKey: $0) != nil }
                || defaults.bool(forKey: Self.defaultICloudFolderKey)
            location = hasSelection ? .unavailable : .localFallback
            unavailableReason = hasSelection ? "资料库尚未启用或暂不可用，请在设置中检查资料库身份与授权。" : nil
        }
    }

    public static var selectedFolderName: String? { LibrarySelection.displayName }

    /// Selecting another library never imports a previous account's data.
    public static func selectDefaultICloudFolder() throws {
        guard let container = FileManager.default.url(forUbiquityContainerIdentifier: Self.iCloudContainerIdentifier) else {
            throw NarrasonTerminalError.service("当前无法访问 iCloud，请先登录 iCloud 后重试。")
        }
        let root = container.appendingPathComponent("Documents/Narrason", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try selectFolder(root)
    }

    /// Open the system picker in the recommended Narrason folder so it can be
    /// accepted directly. An existing iCloud Drive root grant can also position
    /// the picker at its Narrason child without requesting broader access.
    public static var historyFolderPickerStartDirectory: URL? {
        if let context = try? LibrarySelection.current() { return context.root }
        if let bookmark = UserDefaults.standard.data(forKey: selectedFolderKey),
           let root = try? resolve(bookmark) {
            if root.lastPathComponent == "Narrason" { return root }
            if root.lastPathComponent == "com~apple~CloudDocs" {
                let target = root.appendingPathComponent("Narrason", isDirectory: true)
                var isDirectory: ObjCBool = false
                if FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory), isDirectory.boolValue {
                    return target
                }
            }
            return root
        }
        #if os(macOS)
        let cloudDrive = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        let target = cloudDrive.appendingPathComponent("Narrason", isDirectory: true)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory), isDirectory.boolValue {
            return target
        }
        return cloudDrive
        #else
        return nil
        #endif
    }

    public static func selectFolder(_ url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let inventory = try LibraryInventory.scan(root: url)
        let reports = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Narrason/LibraryMigrations")
        let context = try LibraryAdoption.adopt(root: url, inventory: inventory, reportDirectory: reports)
        try LibrarySelection.select(context)
    }

    private static func resolve(_ bookmark: Data) throws -> URL { try LibrarySelection.resolve(bookmark) }

    /// Copy complete local packages once. UUIDs are immutable and existing cloud
    /// packages win, so retrying an interrupted import is safe.
    public func importLocalHistory(from localDirectory: URL? = nil) throws {
        guard location == .userSelected else { return }
        let source = localDirectory ?? Self.localHistoryDirectory
        try importPackages(from: source)
    }

    private func importPackages(from source: URL, favorite: Bool = false) throws {
        guard source.standardizedFileURL != directory.standardizedFileURL else { return }
        // Preflight the whole incoming tree before importing even the first package.
        if !favorite { try validateImportTree(source) }
        if !favorite {
            let incoming = try readListenLater(at: source.appendingPathComponent(Self.listenLaterFile))
            if !incoming.isEmpty {
                try updateListenLater { entries in
                    let ids = Set(entries.map(\.id))
                    entries += incoming.filter { !ids.contains($0.id) }
                }
            }
            let favorites = (source.lastPathComponent == "History" ? source.deletingLastPathComponent() : source)
                .appendingPathComponent("Favorites", isDirectory: true)
            if favorites.standardizedFileURL != favoritesDirectory.standardizedFileURL {
                try importPackages(from: favorites, favorite: true)
            }
        }
        guard FileManager.default.fileExists(atPath: source.path) else { return }
        for name in ["v1", "History"] {
            let legacy = source.appendingPathComponent(name, isDirectory: true)
            if FileManager.default.fileExists(atPath: legacy.path) { try importPackages(from: legacy, favorite: favorite) }
        }
        let packages = try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        try withSelectedFolderAccess {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for package in packages where !package.lastPathComponent.hasPrefix(".") {
                guard let metadata = try? Data(contentsOf: package.appendingPathComponent("record.json")),
                      let entry = try? decoder.decode(TerminalHistoryEntry.self, from: metadata),
                      FileManager.default.fileExists(atPath: package.appendingPathComponent("audio.pcm").path),
                      FileManager.default.fileExists(atPath: package.appendingPathComponent("script.txt").path) else { continue }
                try coordinateWriting(coordinationRoot) { _ in
                    let root = favorite ? favoritesDirectory : directory
                    let destination = root.appendingPathComponent(Self.packageDirectoryName(for: entry), isDirectory: true)
                    if let existing = try existingPackageURL(for: entry) {
                        try verifyIdenticalPackages(package, existing)
                        if favorite, existing.deletingLastPathComponent() != favoritesDirectory {
                            try FileManager.default.createDirectory(at: favoritesDirectory, withIntermediateDirectories: true)
                            try FileManager.default.moveItem(at: existing, to: destination)
                        }
                        return
                    }
                    if FileManager.default.fileExists(atPath: destination.appendingPathComponent("record.json").path) { return }
                    if FileManager.default.fileExists(atPath: destination.path) {
                        try FileManager.default.removeItem(at: destination)
                    }
                    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                    for name in ["audio.pcm", "script.txt", "original.txt"] {
                        let file = package.appendingPathComponent(name)
                        if FileManager.default.fileExists(atPath: file.path) {
                            try FileManager.default.copyItem(at: file, to: destination.appendingPathComponent(name))
                        }
                    }
                    try FileManager.default.copyItem(at: package.appendingPathComponent("record.json"), to: destination.appendingPathComponent("record.json"))
                }
            }
        }
    }

    /// Validate duplicates before publication. Reading an unavailable cloud file fails
    /// the migration instead of silently treating it as an absent recording.
    func validateImportTree(_ source: URL) throws {
        guard FileManager.default.fileExists(atPath: source.path) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var seen: [UUID: URL] = [:]
        func walk(_ folder: URL) throws {
            let children = try FileManager.default.contentsOfDirectory(at: folder,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            for child in children where !child.lastPathComponent.hasPrefix(".") {
                let values = try child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values.isSymbolicLink != true else { throw NarrasonTerminalError.service("历史迁移不接受符号链接。") }
                guard values.isDirectory == true else { continue }
                let marker = child.appendingPathComponent("record.json")
                if FileManager.default.fileExists(atPath: marker.path) {
                    let entry = try decoder.decode(TerminalHistoryEntry.self, from: Data(contentsOf: marker))
                    for name in ["audio.pcm", "script.txt"] {
                        guard FileManager.default.fileExists(atPath: child.appendingPathComponent(name).path) else {
                            throw NarrasonTerminalError.service("历史录音尚未完整同步，未执行合并。")
                        }
                    }
                    if let duplicate = seen[entry.id] { try verifyIdenticalPackages(child, duplicate) }
                    seen[entry.id] = child
                    if let existing = try existingPackageURL(for: entry) { try verifyIdenticalPackages(child, existing) }
                } else if ["v1", "History", "Favorites"].contains(child.lastPathComponent) {
                    try walk(child)
                }
            }
        }
        try withSelectedFolderAccess {
            try walk(source)
            if source.lastPathComponent == "History" {
                let favorites = source.deletingLastPathComponent().appendingPathComponent("Favorites")
                if FileManager.default.fileExists(atPath: favorites.path) { try walk(favorites) }
            }
        }
    }

    private func verifyIdenticalPackages(_ first: URL, _ second: URL) throws {
        if first.standardizedFileURL == second.standardizedFileURL { return }
        func hashes(_ package: URL) throws -> [String: String] {
            var result: [String: String] = [:]
            let canonical = package.resolvingSymlinksInPath()
            guard let files = FileManager.default.enumerator(at: canonical,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey]) else {
                throw NarrasonTerminalError.service("无法读取历史录音。")
            }
            for case let file as URL in files {
                let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                guard values.isSymbolicLink != true else { throw NarrasonTerminalError.service("历史录音包含符号链接。") }
                guard values.isRegularFile == true else { continue }
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                var hash = SHA256()
                while let bytes = try handle.read(upToCount: 1024 * 1024), !bytes.isEmpty { hash.update(data: bytes) }
                result[file.resolvingSymlinksInPath().pathComponents.dropFirst(canonical.pathComponents.count).joined(separator: "/")] = hash.finalize().map { String(format: "%02x", $0) }.joined()
            }
            return result
        }
        let a = try hashes(first), b = try hashes(second)
        guard a == b else {
            throw NarrasonTerminalError.service("同一历史 UUID 的录音内容冲突，未覆盖任何已有记录。")
        }
    }

    // Pending source text is separate from immutable completed recording packages.
    private static let listenLaterFile = ".listen-later.json"

    private func readListenLater(at url: URL) throws -> [TerminalListenLaterEntry] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        try requestDownloadIfNeeded(url)
        return try JSONDecoder().decode([TerminalListenLaterEntry].self, from: Data(contentsOf: url))
    }

    public func listenLaterEntries() throws -> [TerminalListenLaterEntry] {
        try withSelectedFolderAccess {
            guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
            return try coordinateReading(coordinationRoot) { _ in
                try readListenLater(at: directory.appendingPathComponent(Self.listenLaterFile))
                    .sorted { $0.createdAt > $1.createdAt }
            }
        }
    }

    private func updateListenLater(_ update: (inout [TerminalListenLaterEntry]) throws -> Void) throws {
        try withSelectedFolderAccess {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try coordinateWriting(coordinationRoot) { _ in
                let url = directory.appendingPathComponent(Self.listenLaterFile)
                var entries = try readListenLater(at: url)
                try update(&entries)
                try JSONEncoder().encode(entries).write(to: url, options: .atomic)
            }
        }
    }

    @discardableResult
    public func saveForLater(_ text: String) throws -> TerminalListenLaterEntry {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw NarrasonTerminalError.service("剪贴板中没有可保存的文字。") }
        guard text.count <= 200_000 else { throw NarrasonTerminalError.service("文字超过 20 万字符，请缩短后再试。") }
        let entry = TerminalListenLaterEntry(id: UUID(), createdAt: Date(), text: text)
        try updateListenLater { $0.append(entry) }
        return entry
    }

    public func deleteListenLater(_ entry: TerminalListenLaterEntry) throws {
        try updateListenLater { $0.removeAll { $0.id == entry.id } }
    }

    private static var localHistoryDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Narrason/History", isDirectory: true)
    }

    fileprivate var stagingDirectory: URL {
        if location == .custom {
            return directory.appendingPathComponent(".staging", isDirectory: true)
        }
        if let context { return context.localDirectory("RecordingOutbox") }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Narrason/History-Staging", isDirectory: true)
    }

    private var metadataCache: TerminalResourceCache {
        TerminalResourceCache(scope: "history:" + cacheNamespace,
            root: location == .custom ? FileManager.default.temporaryDirectory.appendingPathComponent("NarrasonTestResourceCache") : nil)
    }
    private var audioCache: TerminalResourceCache {
        TerminalResourceCache(scope: "history-audio:" + cacheNamespace,
            root: location == .custom ? FileManager.default.temporaryDirectory.appendingPathComponent("NarrasonTestResourceCache") : nil)
    }

    /// Startup display only. Retention/deletion always use the authoritative file scan.
    public func cachedEntries() -> [TerminalHistoryEntry] {
        guard location != .unavailable else { return [] }
        return (metadataCache.value("entries", as: [TerminalHistoryEntry].self) ?? []).map { entry in
            var result = entry; result.containingLibraryID = context?.id; return result
        }
    }

    /// Reuse the existing folder grant for reader assets; never accept arbitrary paths.
    func readSharedResource(_ reference: String) throws -> Data? {
        let components = reference.split(separator: "/", omittingEmptySubsequences: false)
        guard components.first == "Avatars", components.count >= 2,
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." &&
                  $0.range(of: "^[A-Za-z0-9_.-]+$", options: .regularExpression) != nil }) else {
            throw TerminalReaderError("非法人物资源路径。")
        }
        guard location == .userSelected || location == .iCloud || location == .custom else { return nil }
        return try withSelectedFolderAccess {
            let url = directory.deletingLastPathComponent().appendingPathComponent(reference)
            guard FileManager.default.fileExists(atPath: url.path) else {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                return nil
            }
            let resolved = url.resolvingSymlinksInPath().standardizedFileURL.path
            let allowed = directory.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path + "/Avatars/"
            guard resolved.hasPrefix(allowed) else { throw TerminalReaderError("人物资源超出授权目录。") }
            try requestDownloadIfNeeded(url)
            return try coordinateReading(url) { try Data(contentsOf: $0) }
        }
    }

    func writeSharedPreview(_ data: Data, reference: String) throws {
        let parts = reference.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0] == "Avatars", parts[2] == "previews",
              parts[1].range(of: "^[A-Za-z][A-Za-z0-9_-]{0,63}$", options: .regularExpression) != nil,
              parts[3].range(of: "^[a-f0-9]{64}\\.mp3$", options: .regularExpression) != nil else {
            throw TerminalReaderError("非法试听资源路径。")
        }
        guard location == .userSelected || location == .iCloud || location == .custom else { return }
        try withSelectedFolderAccess {
            let root = directory.deletingLastPathComponent()
            let target = root.appendingPathComponent(reference)
            guard target.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/Avatars/") else {
                throw TerminalReaderError("试听资源超出授权目录。")
            }
            try coordinateWriting(root) { _ in
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: target, options: .atomic)
            }
        }
    }

    public func entries() throws -> [TerminalHistoryEntry] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let result = try withSelectedFolderAccess {
            guard FileManager.default.fileExists(atPath: directory.path) || FileManager.default.fileExists(atPath: favoritesDirectory.path) else { return [TerminalHistoryEntry]() }
            try migrateLegacyLayout()
            let (packages, legacyOrigins) = try coordinateReading(coordinationRoot) { _ in
                let root = directory
                // A one-time provenance index can annotate old immutable packages
                // without rewriting their record.json or guessing from the reader.
                let legacyOrigins = (try? Data(contentsOf: root.appendingPathComponent(".terminal-origins.json")))
                    .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
                let packages = try [root, favoritesDirectory].flatMap { folder -> [URL] in
                    guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
                    return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                        .filter { !$0.lastPathComponent.hasPrefix(".") && $0.lastPathComponent != "Favorites" }
                }
                return (packages, legacyOrigins)
            }
            // record.json is the commit marker. Read each marker under its own
            // coordination and request its download first; coordinating only
            // the parent directory can leave cloud-backed children as stubs.
            return try packages.compactMap { package in
                let recordURL = package.appendingPathComponent("record.json")
                guard FileManager.default.fileExists(atPath: recordURL.path),
                      FileManager.default.fileExists(atPath: package.appendingPathComponent("audio.pcm").path),
                      FileManager.default.fileExists(atPath: package.appendingPathComponent("script.txt").path) else { return nil }
                try requestDownloadIfNeeded(recordURL)
                let record = try coordinateReading(recordURL) {
                    try decoder.decode(TerminalHistoryEntry.self, from: Data(contentsOf: $0))
                }
                let originalText = try? String(contentsOf: package.appendingPathComponent("original.txt"), encoding: .utf8)
                let audioSize = try? package.appendingPathComponent("audio.pcm")
                    .resourceValues(forKeys: [.fileSizeKey]).fileSize
                let durationSeconds = record.durationSeconds ?? audioSize.flatMap { size in
                    record.sampleRate > 0 && size > 0 ? Double(size) / Double(record.sampleRate * 2) : nil
                }
                var entry = TerminalHistoryEntry(
                    id: record.id,
                    createdAt: record.createdAt,
                    title: record.title,
                    iconName: record.iconName,
                    script: record.script,
                    originalText: originalText,
                    sampleRate: record.sampleRate,
                    durationSeconds: durationSeconds,
                    voice: record.voice,
                    speed: record.speed,
                    compression: record.compression,
                    inputChars: record.inputChars,
                    statistics: record.statistics,
                    sourceTerminalID: record.sourceTerminalID ?? legacyOrigins[record.id.uuidString.lowercased()]
                )
                entry.libraryID = record.libraryID
                entry.containingLibraryID = context?.id
                entry.favorite = package.deletingLastPathComponent().standardizedFileURL == favoritesDirectory.standardizedFileURL
                return entry
            }
            .sorted { $0.createdAt > $1.createdAt }
        }
        let surviving = Set(result.map(\.id))
        for entry in cachedEntries() where !surviving.contains(entry.id) { audioCache.remove(entry.id.uuidString) }
        try? metadataCache.write(result, key: "entries")
        return result
    }

    /// Beijing time is explicit and stable across devices and travel. UUID remains
    /// the immutable identity; the prefix is only for browsing in Finder/Files.
    public static func packageDirectoryName(for entry: TerminalHistoryEntry) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: NarrasonTerminalContract.historyTimeZone)
        formatter.dateFormat = NarrasonTerminalContract.historyDateFormat
        return "\(formatter.string(from: entry.createdAt))_\(entry.id.uuidString.lowercased())"
    }

    private func packageURL(for entry: TerminalHistoryEntry, root: URL? = nil) throws -> URL {
        guard let package = try existingPackageURL(for: entry, root: root) else {
            throw NarrasonTerminalError.service("这条历史记录已不存在。")
        }
        return package
    }

    /// UUID is the identity, even if an old timestamp or filename differs.
    /// Returning an arbitrary duplicate would make conflict preflight unsafe.
    private func existingPackageURL(for entry: TerminalHistoryEntry, root: URL? = nil) throws -> URL? {
        let root = root ?? directory
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        var candidates: [String: URL] = [:]
        let suffix = entry.id.uuidString.lowercased()
        for folder in [root, favoritesDirectory, root.appendingPathComponent("v1")] {
            guard FileManager.default.fileExists(atPath: folder.path) else { continue }
            for package in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            where package.lastPathComponent.lowercased().hasSuffix(suffix) {
                let marker = package.appendingPathComponent("record.json")
                guard FileManager.default.fileExists(atPath: marker.path) else { continue }
                let record = try decoder.decode(TerminalHistoryEntry.self, from: Data(contentsOf: marker))
                guard record.id == entry.id else { throw NarrasonTerminalError.service("录音目录与 UUID 不符，未自动处理。") }
                candidates[package.standardizedFileURL.path] = package
            }
        }
        guard candidates.count <= 1 else { throw NarrasonTerminalError.service("同一录音 UUID 存在多个完成包，请核对冲突副本。") }
        return candidates.values.first
    }

    /// Relocate complete packages without changing any audio/text/metadata bytes.
    /// Old apps can still publish UUID packages; subsequent reads migrate those too.
    public func migrateLegacyLayout() throws {
        try withSelectedFolderAccess {
            guard FileManager.default.fileExists(atPath: directory.path) else { return }
            try coordinateWriting(directory) { root in
                let manager = FileManager.default
                let legacy = root.appendingPathComponent("v1", isDirectory: true)
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                var sources = [root]
                if manager.fileExists(atPath: legacy.path) { sources.append(legacy) }
                for source in sources {
                    for package in try manager.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
                    where UUID(uuidString: package.lastPathComponent) != nil {
                        guard let metadata = try? Data(contentsOf: package.appendingPathComponent("record.json")),
                              let entry = try? decoder.decode(TerminalHistoryEntry.self, from: metadata),
                              manager.fileExists(atPath: package.appendingPathComponent("audio.pcm").path),
                              manager.fileExists(atPath: package.appendingPathComponent("script.txt").path) else { continue }
                        let destination = root.appendingPathComponent(Self.packageDirectoryName(for: entry), isDirectory: true)
                        if !manager.fileExists(atPath: destination.path) { try manager.moveItem(at: package, to: destination) }
                    }
                }
                let oldOrigins = legacy.appendingPathComponent(".terminal-origins.json")
                if manager.fileExists(atPath: oldOrigins.path) {
                    let currentOrigins = root.appendingPathComponent(".terminal-origins.json")
                    var merged = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: oldOrigins))
                    if manager.fileExists(atPath: currentOrigins.path) {
                        merged.merge(try JSONDecoder().decode([String: String].self, from: Data(contentsOf: currentOrigins))) { _, current in current }
                    }
                    try JSONEncoder().encode(merged).write(to: currentOrigins, options: .atomic)
                    try manager.removeItem(at: oldOrigins)
                }
                if manager.fileExists(atPath: legacy.path),
                   (try manager.contentsOfDirectory(atPath: legacy.path)).isEmpty { try manager.removeItem(at: legacy) }
            }
        }
    }

    public func wavData(for entry: TerminalHistoryEntry) throws -> Data {
        try checkEntryLibrary(entry)
        try checkAvailability()
        let pcm: Data
        if let cached = audioCache.data(entry.id.uuidString) { pcm = cached }
        else {
            pcm = try withSelectedFolderAccess {
                let audioURL = try packageURL(for: entry).appendingPathComponent("audio.pcm")
                try requestDownloadIfNeeded(audioURL)
                return try coordinateReading(audioURL) { try Data(contentsOf: $0) }
            }
            guard !pcm.isEmpty, pcm.count % 2 == 0 else { throw NarrasonTerminalError.service("历史音频不完整。") }
            try? audioCache.write(pcm, key: entry.id.uuidString)
            audioCache.prune(maximumBytes: 256 * 1024 * 1024)
        }
        var model = try PCMStreamModel(sampleRate: entry.sampleRate)
        _ = model.append(pcm)
        return model.wavData()
    }

    /// Removes exactly one completed recording package. The caller is expected
    /// to stop playback first when this is the currently loaded recording.
    public func delete(_ entry: TerminalHistoryEntry) throws {
        try checkEntryLibrary(entry)
        let fileManager = FileManager.default
        try withSelectedFolderAccess {
            try coordinateWriting(coordinationRoot) { _ in
                let package = try packageURL(for: entry)
                guard fileManager.fileExists(atPath: package.path) else {
                    throw NarrasonTerminalError.service("这条历史记录已不存在。")
                }
                try fileManager.removeItem(at: package)
            }
        }
        audioCache.remove(entry.id.uuidString)
        try? metadataCache.write(cachedEntries().filter { $0.id != entry.id }, key: "entries")
    }

    /// Move the whole immutable package. Folder location is the shared star state.
    /// Automatic cleanup rechecks this location inside the same write coordination.
    public func setFavorite(_ entry: TerminalHistoryEntry, to favorite: Bool) throws {
        try checkEntryLibrary(entry)
        try withSelectedFolderAccess {
            try coordinateWriting(coordinationRoot) { _ in
                let source = try packageURL(for: entry)
                let targetRoot = favorite ? favoritesDirectory : directory
                let destination = targetRoot.appendingPathComponent(Self.packageDirectoryName(for: entry), isDirectory: true)
                guard source.standardizedFileURL != destination.standardizedFileURL else { return }
                try FileManager.default.createDirectory(at: targetRoot, withIntermediateDirectories: true)
                guard !FileManager.default.fileExists(atPath: destination.path) else {
                    throw NarrasonTerminalError.service("收藏目录存在同名记录，请等待 iCloud 同步后重试。")
                }
                try FileManager.default.moveItem(at: source, to: destination)
            }
        }
        var updated = entry
        updated.favorite = favorite
        try? metadataCache.write(([updated] + cachedEntries().filter { $0.id != entry.id })
            .sorted { $0.createdAt > $1.createdAt }, key: "entries")
    }

    private static let retentionFileName = ".retention.json"

    private func readRetentionPolicy(at root: URL) throws -> TerminalHistoryRetentionPolicy {
        let url = root.appendingPathComponent(Self.retentionFileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return .unlimited }
        let policy = try JSONDecoder().decode(TerminalHistoryRetentionPolicy.self, from: Data(contentsOf: url))
        try policy.validate()
        return policy
    }

    /// The policy belongs to this library, so both Apple clients see the same
    /// choice when they select the same folder. No file is created for defaults.
    public func retentionPolicy() throws -> TerminalHistoryRetentionPolicy {
        try withSelectedFolderAccess {
            guard FileManager.default.fileExists(atPath: directory.path) else { return .unlimited }
            let url = directory.appendingPathComponent(Self.retentionFileName)
            guard FileManager.default.fileExists(atPath: url.path) else { return .unlimited }
            try requestDownloadIfNeeded(url)
            return try coordinateReading(url) { _ in try readRetentionPolicy(at: directory) }
        }
    }

    /// Metadata and file resource sizes only: never download the audio for stats.
    public func librarySnapshot() throws -> TerminalHistoryLibrarySnapshot {
        let records = try entries()
        let policy = try retentionPolicy()
        let sizes = try packageSizes(for: records)
        let durations = records.compactMap(\.durationSeconds).filter { $0.isFinite && $0 >= 0 }
        return TerminalHistoryLibrarySnapshot(policy: policy, statistics: TerminalHistoryLibraryStatistics(
            count: records.count, durationSeconds: durations.reduce(0, +),
            unknownDurationCount: records.count - durations.count,
            totalBytes: sizes.values.reduce(0) { $0 + $1.logical },
            allocatedBytes: sizes.values.reduce(0) { $0 + $1.allocated }
        ), entries: records, packageBytes: sizes.mapValues(\.logical))
    }

    private func packageSizes(for records: [TerminalHistoryEntry]) throws -> [UUID: (logical: Int64, allocated: Int64)] {
        return try withSelectedFolderAccess {
            var sizes: [UUID: (logical: Int64, allocated: Int64)] = [:]
            for entry in records {
                let package = try packageURL(for: entry)
                sizes[entry.id] = try coordinateReading(package) { folder in
                    var total: Int64 = 0
                    var allocated: Int64 = 0
                    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                    for file in files {
                        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
                        guard values.isRegularFile == true else { continue }
                        guard let fileSize = values.fileSize else {
                            throw NarrasonTerminalError.service("有记录的文件大小暂不可用，请等待 iCloud 同步后重试。")
                        }
                        total += Int64(fileSize)
                        allocated += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
                    }
                    return (total, allocated)
                }
            }
            return sizes
        }
    }

    /// Save only after an explicit user action. Reject stale settings and any
    /// deletion set that grew since the confirmation was presented.
    @discardableResult
    public func updateRetentionPolicy(_ policy: TerminalHistoryRetentionPolicy,
                                      expectedPolicy: TerminalHistoryRetentionPolicy,
                                      confirmedRemovalIDs: Set<UUID>,
                                      protecting ids: Set<UUID> = [], now: Date = Date()) throws -> Int {
        try policy.validate()
        let records = try entries()
        let sizes = policy.mode == .size ? try packageSizes(for: records).mapValues(\.logical) : [:]
        let candidates = policy.removals(from: records, now: now, protecting: ids, packageBytes: sizes)
        guard Set(candidates.map(\.id)).isSubset(of: confirmedRemovalIDs) else {
            throw NarrasonTerminalError.service("播客库已变化，请刷新后重新确认保留策略。")
        }
        return try withSelectedFolderAccess {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return try coordinateWriting(coordinationRoot) { _ in
                let root = directory
                guard try readRetentionPolicy(at: root) == expectedPolicy else {
                    throw NarrasonTerminalError.service("保留策略已在其他设备修改，请刷新后重试。")
                }
                try JSONEncoder().encode(policy).write(to: root.appendingPathComponent(Self.retentionFileName), options: .atomic)
                return try removeRetentionCandidates(candidates, root: root)
            }
        }
    }

    /// Called on library refresh and after completion, never by a read-only
    /// snapshot. A missing/invalid policy cannot trigger cleanup.
    @discardableResult
    public func enforceRetention(protecting ids: Set<UUID> = [], now: Date = Date()) throws -> Int {
        let policy = try retentionPolicy()
        guard policy.mode != .all else { return 0 }
        let records = try entries()
        let sizes = policy.mode == .size ? try packageSizes(for: records).mapValues(\.logical) : [:]
        return try withSelectedFolderAccess {
            try coordinateWriting(coordinationRoot) { _ in
                let root = directory
                // Re-read inside the write coordination: another client may
                // have disabled the limit while this one scanned metadata.
                let current = try readRetentionPolicy(at: root)
                return try removeRetentionCandidates(current.removals(from: records, now: now, protecting: ids, packageBytes: sizes), root: root)
            }
        }
    }

    private func removeRetentionCandidates(_ candidates: [TerminalHistoryEntry], root: URL) throws -> Int {
        var removed = 0
        for entry in candidates {
            // A concurrent delete is harmless. Incomplete packages are never
            // candidates and their data remains untouched.
            guard let package = try? packageURL(for: entry, root: root),
                  FileManager.default.fileExists(atPath: package.appendingPathComponent("audio.pcm").path),
                  FileManager.default.fileExists(atPath: package.appendingPathComponent("script.txt").path),
                  package.deletingLastPathComponent().standardizedFileURL != favoritesDirectory.standardizedFileURL else { continue }
            try FileManager.default.removeItem(at: package)
            removed += 1
        }
        return removed
    }

    /// Only completed packages from this library's outbox may be retried. A
    /// partial shared copy is completed file by file; different bytes stop it.
    @discardableResult
    public func retryPendingRecordings() throws -> Int {
        Self.pendingLock.lock(); defer { Self.pendingLock.unlock() }
        guard let context else { return 0 }
        try context.validate()
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let pending = (try? FileManager.default.contentsOfDirectory(at: stagingDirectory, includingPropertiesForKeys: nil)) ?? []
        var count = 0
        for package in pending where package.lastPathComponent.hasPrefix(".pending-") {
            let marker = package.appendingPathComponent("record.json")
            guard FileManager.default.fileExists(atPath: marker.path) else { continue }
            let entry = try decoder.decode(TerminalHistoryEntry.self, from: Data(contentsOf: marker))
            guard entry.libraryID == context.id, package.lastPathComponent == ".pending-" + entry.id.uuidString.lowercased() else {
                throw NarrasonTerminalError.service("待发布录音身份不符，保留本地副本。")
            }
            let favorite = try decoder.decode(Bool.self, from: Data(contentsOf: package.appendingPathComponent("favorite.json")))
            try publish(staging: package, entry: entry, isFavorite: favorite)
            count += 1
        }
        return count
    }

    fileprivate func publish(staging: URL, entry: TerminalHistoryEntry, isFavorite: Bool = false) throws {
        let fileManager = FileManager.default
        if let context, entry.libraryID != context.id { throw NarrasonTerminalError.service("录音不属于此资料库。") }
        try withSelectedFolderAccess {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try coordinateWriting(coordinationRoot) { _ in
                let root = isFavorite ? favoritesDirectory : directory
                try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
                let destination = try existingPackageURL(for: entry)
                    ?? root.appendingPathComponent(Self.packageDirectoryName(for: entry), isDirectory: true)
                try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
                // Preflight all collisions before copying even one missing file.
                let names = ["audio.pcm", "script.txt", "original.txt", "record.json"]
                for name in names {
                    let source = staging.appendingPathComponent(name), target = destination.appendingPathComponent(name)
                    guard try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]).isRegularFile == true,
                          try source.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
                        throw NarrasonTerminalError.service("待发布录音不完整，保留本地副本。")
                    }
                    if fileManager.fileExists(atPath: target.path) {
                        guard try Self.fileHash(source) == Self.fileHash(target) else {
                            throw NarrasonTerminalError.service("历史记录 ID 冲突，保留本地待发布副本。")
                        }
                    }
                }
                // record.json is the commit marker and is always copied last.
                for name in names where !fileManager.fileExists(atPath: destination.appendingPathComponent(name).path) {
                    try fileManager.copyItem(at: staging.appendingPathComponent(name), to: destination.appendingPathComponent(name))
                }
            }
        }
        try? audioCache.copyFile(staging.appendingPathComponent("audio.pcm"), key: entry.id.uuidString)
        audioCache.prune(maximumBytes: 256 * 1024 * 1024)
        let original = try? String(contentsOf: staging.appendingPathComponent("original.txt"), encoding: .utf8)
        var cached = TerminalHistoryEntry(id: entry.id, createdAt: entry.createdAt, title: entry.title, iconName: entry.iconName,
            script: entry.script, originalText: original, sampleRate: entry.sampleRate, durationSeconds: entry.durationSeconds,
            voice: entry.voice, speed: entry.speed, compression: entry.compression, inputChars: entry.inputChars,
            statistics: entry.statistics, sourceTerminalID: entry.sourceTerminalID)
        cached.favorite = isFavorite
        cached.libraryID = entry.libraryID
        cached.containingLibraryID = context?.id
        try? metadataCache.write(([cached] + cachedEntries().filter { $0.id != entry.id }).sorted { $0.createdAt > $1.createdAt }, key: "entries")
        try fileManager.removeItem(at: staging)
    }

    private static func fileHash(_ url: URL) throws -> SHA256.Digest {
        let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        guard values.isSymbolicLink != true, values.isRegularFile == true else { throw NarrasonTerminalError.service("录音文件无效。") }
        let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 1024 * 1024), !data.isEmpty { hash.update(data: data) }
        return hash.finalize()
    }

    private func requestDownloadIfNeeded(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        if values.isUbiquitousItem == true,
           values.ubiquitousItemDownloadingStatus != URLUbiquitousItemDownloadingStatus.current {
            try FileManager.default.startDownloadingUbiquitousItem(at: url)
        }
    }

    private func coordinateReading<Value>(_ url: URL, _ operation: (URL) throws -> Value) throws -> Value {
        if let context { return try context.withAccess(writing: false) { _ in try operation(url) } }
        guard location == .iCloud || location == .userSelected else { return try operation(url) }
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var result: Result<Value, Error>?
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
            result = Result { try operation(coordinatedURL) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw NarrasonTerminalError.service("无法读取历史记录。") }
        return try result.get()
    }

    private func coordinateWriting<Value>(_ url: URL, _ operation: (URL) throws -> Value) throws -> Value {
        if let context { return try context.withAccess(writing: true) { _ in try operation(url) } }
        guard location == .iCloud || location == .userSelected else { return try operation(url) }
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var result: Result<Value, Error>?
        coordinator.coordinate(writingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
            result = Result { try operation(coordinatedURL) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw NarrasonTerminalError.service("无法保存历史记录。") }
        return try result.get()
    }

    private func checkAvailability() throws {
        if location == .unavailable {
            throw NarrasonTerminalError.service(unavailableReason ?? "资料库暂不可用，请在设置中重新选择。")
        }
    }

    private func checkEntryLibrary(_ entry: TerminalHistoryEntry) throws {
        if let owner = entry.containingLibraryID, owner != context?.id {
            throw NarrasonTerminalError.service("这条录音来自另一资料库，请返回原库操作。")
        }
    }

    private func withSelectedFolderAccess<Value>(_ operation: () throws -> Value) throws -> Value {
        try checkAvailability()
        try context?.validate()
        guard let selectedRoot else { return try operation() }
        let started = selectedRoot.startAccessingSecurityScopedResource()
        #if os(iOS)
        guard started else { throw NarrasonTerminalError.service("无法访问历史文件夹，请在设置中重新选择。") }
        #endif
        defer { if started { selectedRoot.stopAccessingSecurityScopedResource() } }
        return try operation()
    }
}

public final class TerminalHistoryRecording {
    public let id = UUID()
    let store: TerminalHistoryStore
    let staging: URL
    var handle: FileHandle?
    public var sampleRate = 0
    var byteCount = 0
    public var script = ""
    public var title = ""
    var failure: String?
    private var preserveForRetry = false

    public init(store: TerminalHistoryStore = TerminalHistoryStore()) {
        self.store = store
        staging = store.stagingDirectory.appendingPathComponent(".pending-" + id.uuidString.lowercased())
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            let url = staging.appendingPathComponent("audio.pcm")
            try Data().write(to: url)
            handle = try FileHandle(forWritingTo: url)
        } catch { failure = error.localizedDescription }
    }
    deinit {
        try? handle?.close()
        if !preserveForRetry, FileManager.default.fileExists(atPath: staging.path) { try? FileManager.default.removeItem(at: staging) }
    }
    public func append(_ data: Data) {
        guard failure == nil else { return }
        do { try handle?.write(contentsOf: data); byteCount += data.count }
        catch { failure = error.localizedDescription }
    }
    public func finish(request: TerminalSpeechRequest, statistics: TerminalTextStatistics?, resolvedPersonaID: String? = nil, effectiveSpeed: Double? = nil, effectiveCompression: Double? = nil, iconName: String? = nil, isFavorite: Bool = false) -> String? {
        TerminalHistoryStore.pendingLock.lock(); defer { TerminalHistoryStore.pendingLock.unlock() }
        do {
            if let failure { return failure }
            guard sampleRate > 0, byteCount > 0, byteCount % 2 == 0 else { return "收到的音频不完整" }
            try handle?.close(); handle = nil
            // Metadata uses whole ISO-8601 seconds. Fix the timestamp before
            // deriving the directory too, avoiding a rounding mismatch at .999s.
            var entry = TerminalHistoryEntry(id: id, createdAt: Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970)), title: title.isEmpty ? String(script.prefix(36)) : title, iconName: iconName,
                script: script, originalText: nil, sampleRate: sampleRate, durationSeconds: Double(byteCount) / Double(sampleRate * 2), voice: resolvedPersonaID ?? request.voice, speed: effectiveSpeed ?? request.speed ?? NarrasonTerminalContract.defaultSpeed,
                compression: effectiveCompression ?? statistics?.targetRatio ?? request.oralizationRatio ?? NarrasonTerminalContract.defaultCompression, inputChars: request.input.count, statistics: statistics, sourceTerminalID: request.terminalId)
            entry.libraryID = store.context?.id
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try script.write(to: staging.appendingPathComponent("script.txt"), atomically: true, encoding: .utf8)
            try request.input.write(to: staging.appendingPathComponent("original.txt"), atomically: true, encoding: .utf8)
            try encoder.encode(isFavorite).write(to: staging.appendingPathComponent("favorite.json"), options: .atomic)
            try encoder.encode(entry).write(to: staging.appendingPathComponent("record.json"), options: .atomic)
            preserveForRetry = store.context != nil
            try store.publish(staging: staging, entry: entry, isFavorite: isFavorite)
            preserveForRetry = false
            return nil
        } catch { return error.localizedDescription }
    }
}
