import SwiftUI

/// Apple mini-players follow actual playback, independently of loaded audio or generation.
/// Playback managers remain owned by the platform adapter when this view hides its player.
public struct TerminalMiniPlayerHost<Player: View, Idle: View>: View {
    private let isPlaying: Bool
    private let player: Player
    private let idle: Idle

    public init(isPlaying: Bool, @ViewBuilder player: () -> Player, @ViewBuilder idle: () -> Idle) {
        self.isPlaying = isPlaying
        self.player = player()
        self.idle = idle()
    }

    public var body: some View {
        if isPlaying { player } else { idle }
    }
}

extension TerminalMiniPlayerHost where Idle == EmptyView {
    public init(isPlaying: Bool, @ViewBuilder player: () -> Player) {
        self.init(isPlaying: isPlaying, player: player, idle: { EmptyView() })
    }
}
