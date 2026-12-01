#if canImport(SwiftUI)
import SwiftUI

/// One star action shared by library rows and every Apple mini-player.
public struct TerminalFavoriteButton: View {
    private let isFavorite: Bool
    private let action: () -> Void
    private let compact: Bool
    public init(isFavorite: Bool, compact: Bool = false, action: @escaping () -> Void) {
        self.isFavorite = isFavorite
        self.action = action
        self.compact = compact
    }
    public var body: some View {
        Button(action: action) {
            Image(systemName: isFavorite ? "star.fill" : "star")
                .font(.system(size: compact ? 12 : 16, weight: .medium))
                .foregroundStyle(isFavorite ? Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255) : .secondary)
                .frame(width: compact ? 26 : 30, height: compact ? 26 : 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isFavorite ? "取消收藏" : "收藏，免于自动清理")
        .accessibilityLabel(isFavorite ? "取消收藏" : "加入收藏夹")
        .accessibilityValue(isFavorite ? "已标星" : "未标星")
        .accessibilityIdentifier("favoriteButton")
    }
}
#endif
