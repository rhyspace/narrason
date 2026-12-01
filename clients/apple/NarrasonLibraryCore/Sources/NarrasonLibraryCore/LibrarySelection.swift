import Foundation

/// One device-private selection for every Apple data module. Legacy bookmarks
/// remain untouched for downgrade/recovery, but never compete with this record.
public enum LibrarySelection {
    public static let key = "Narrason.library.selection.v1"
    public static let legacyKeys = ["Narrason.history.selectedFolderBookmark", "NarrasonLocal.runLogs.folder"]
    public static let didChange = Notification.Name("NarrasonLibrarySelectionChanged")
    private struct Selection: Codable { let bookmark: Data; let libraryID: UUID; let name: String }

    public static func current(defaults: UserDefaults = .standard) throws -> LibraryContext {
        guard let data = defaults.data(forKey: key) else {
            throw LibraryError("请在设置中启用统一资料库；旧资料和授权保持原样。")
        }
        let value = try JSONDecoder().decode(Selection.self, from: data)
        return try LibraryContext(root: resolve(value.bookmark), expectedID: value.libraryID)
    }
    public static var displayName: String? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let selection = try? JSONDecoder().decode(Selection.self, from: data) else { return nil }
        return selection.name + " · " + selection.libraryID.uuidString.prefix(8)
    }
    public static var selectedID: UUID? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return (try? JSONDecoder().decode(Selection.self, from: data))?.libraryID
    }
    public static var editorURL: URL {
        URL(string: "https://device-library.invalid/" + (selectedID?.uuidString.lowercased() ?? "unselected"))!
    }
    public static func select(_ context: LibraryContext, defaults: UserDefaults = .standard) throws {
        try context.validate()
        if let old = try? current(defaults: defaults), old.id == context.id,
           old.root.resolvingSymlinksInPath() != context.root.resolvingSymlinksInPath(),
           FileManager.default.fileExists(atPath: old.root.path) {
            throw LibraryError("两个可访问目录具有同一资料库 ID。请先核对副本；未自动合并或切换。")
        }
        #if os(macOS)
        let bookmark = try context.root.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        #else
        let bookmark = try context.root.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        #endif
        let selection = Selection(bookmark: bookmark, libraryID: context.id, name: context.root.lastPathComponent)
        defaults.set(try JSONEncoder().encode(selection), forKey: key)
        NotificationCenter.default.post(name: didChange, object: nil)
    }
    public static func legacyRoots(defaults: UserDefaults = .standard) throws -> [URL] {
        var roots: [URL] = []
        for key in legacyKeys {
            guard let data = defaults.data(forKey: key) else { continue }
            let root = try resolve(data)
            if !roots.contains(where: { $0.resolvingSymlinksInPath() == root.resolvingSymlinksInPath() }) { roots.append(root) }
        }
        return roots
    }
    public static func legacyRoot(defaults: UserDefaults = .standard) throws -> URL {
        let roots = try legacyRoots(defaults: defaults)
        guard roots.count == 1, let root = roots.first else {
            throw LibraryError(roots.isEmpty ? "尚未选择资料库，请选择现有 Narrason 文件夹。" : "配置与历史指向不同目录，请先核对迁移清单并选择主库；没有自动合并资料。")
        }
        return root
    }
    public static func resolve(_ bookmark: Data) throws -> URL {
        var stale = false
        #if os(macOS)
        let url = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
        #else
        let url = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
        #endif
        guard !stale else { throw LibraryError("资料库授权已过期，请重新选择同一文件夹。") }
        return url
    }
}
