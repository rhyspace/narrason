import Foundation

/// Shared browsing decisions; each platform owns list navigation and deletion presentation.
public enum TerminalLibraryBrowsing {
    public static func entries(_ entries: [TerminalHistoryEntry], search: String, newestFirst: Bool, favoritesOnly: Bool = false) -> [TerminalHistoryEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = entries.filter {
            (!favoritesOnly || $0.isFavorite) && (query.isEmpty || $0.readableTitle.localizedStandardContains(query) || $0.script.localizedStandardContains(query)
                || ($0.readableOriginalText?.localizedStandardContains(query) ?? false))
        }
        return newestFirst ? matches : Array(matches.reversed())
    }
    public static func continuation(in entries: [TerminalHistoryEntry], selectedID: UUID?) -> TerminalHistoryEntry? {
        entries.first { $0.id == selectedID } ?? entries.first
    }
}

#if canImport(SwiftUI)
import SwiftUI

/// The two collections filter the existing list on both Apple terminals.
public struct TerminalLibraryScopePicker: View {
    @Binding private var favoritesOnly: Bool

    public init(favoritesOnly: Binding<Bool>) {
        _favoritesOnly = favoritesOnly
    }

    public var body: some View {
        Picker("讲述列表", selection: $favoritesOnly) {
            Text("最近讲述").tag(false)
            Text("收藏夹").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("libraryScopePicker")
    }
}
#endif
