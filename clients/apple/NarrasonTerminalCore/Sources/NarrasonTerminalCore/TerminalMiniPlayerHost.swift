import SwiftUI

/// Keep the player visible while audio is loaded, including while paused.
/// Playback managers remain owned by the platform adapter when this view hides its player.
public struct TerminalMiniPlayerHost<Player: View, Idle: View>: View {
    private let isPlayerVisible: Bool
    private let player: Player
    private let idle: Idle

    public init(isPlayerVisible: Bool, @ViewBuilder player: () -> Player, @ViewBuilder idle: () -> Idle) {
        self.isPlayerVisible = isPlayerVisible
        self.player = player()
        self.idle = idle()
    }

    public var body: some View {
        if isPlayerVisible { player } else { idle }
    }
}

extension TerminalMiniPlayerHost where Idle == EmptyView {
    public init(isPlayerVisible: Bool, @ViewBuilder player: () -> Player) {
        self.init(isPlayerVisible: isPlayerVisible, player: player, idle: { EmptyView() })
    }
}
