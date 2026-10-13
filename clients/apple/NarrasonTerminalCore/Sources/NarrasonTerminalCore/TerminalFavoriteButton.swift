#if canImport(SwiftUI)
import SwiftUI

/// One star action shared by library rows and every Apple mini-player.
public struct TerminalFavoriteButton: View {
    private let isFavorite: Bool
    private let action: () -> Void
    public init(isFavorite: Bool, action: @escaping () -> Void) {
        self.isFavorite = isFavorite
        self.action = action
    }
    public var body: some View {
        Button(action: action) {
            Image(systemName: isFavorite ? "star.fill" : "star")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(isFavorite ? Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255) : .secondary)
                .frame(width: 30, height: 36)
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
