import Foundation

public struct TerminalListenLaterEntry: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public let createdAt: Date
    public let text: String
    public var title: String { String(text.prefix(60)).replacingOccurrences(of: "\n", with: " ") }
}

public enum TerminalLibraryScope: String, CaseIterable, Sendable {
    case recent = "最近讲述", favorites = "收藏夹", listenLater = "稍后听"
}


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

/// The collections filter the existing list on both Apple terminals.
public struct TerminalLibraryScopePicker: View {
    @Binding private var scope: TerminalLibraryScope

    public init(scope: Binding<TerminalLibraryScope>) {
        _scope = scope
    }

    public var body: some View {
        Picker("讲述列表", selection: $scope) {
            ForEach(TerminalLibraryScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("libraryScopePicker")
    }
}
#endif
