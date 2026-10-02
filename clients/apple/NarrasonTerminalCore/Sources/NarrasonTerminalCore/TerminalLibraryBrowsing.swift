import Foundation

/// Shared browsing decisions; each platform owns list navigation and deletion presentation.
public enum TerminalLibraryBrowsing {
    public static func entries(_ entries: [TerminalHistoryEntry], search: String, newestFirst: Bool) -> [TerminalHistoryEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = entries.filter {
            query.isEmpty || $0.title.localizedStandardContains(query) || $0.script.localizedStandardContains(query)
                || ($0.originalText?.localizedStandardContains(query) ?? false)
        }
        return newestFirst ? matches : Array(matches.reversed())
    }
    public static func continuation(in entries: [TerminalHistoryEntry], selectedID: UUID?) -> TerminalHistoryEntry? {
        entries.first { $0.id == selectedID } ?? entries.first
    }
}
