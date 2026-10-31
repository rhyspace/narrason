import SwiftUI
import NarrasonTerminalCore

struct LocalMacNarrationPlayer: View {
    @ObservedObject var model: LocalMacModel
    @ObservedObject var player: AudioPlayerController
    private let openApplication: (() -> Void)?
    private let showsPlaybackDetails: Bool
    init(model: LocalMacModel, openApplication: (() -> Void)? = nil, showsPlaybackDetails: Bool = true) {
        self.model = model; self.player = model.player; self.openApplication = openApplication
        self.showsPlaybackDetails = showsPlaybackDetails
    }
    var body: some View {
        TerminalNarrationPlayer(
            title: model.hasActiveNarration ? model.playerTitle : "Narrason", identity: model.playerIdentity, configuration: model.configuration,
            characterCounts: model.characterCountsText,
            currentTime: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }),
            duration: player.duration, isPlaying: player.isPlaying,
            canPlay: model.configurationReady && (player.isLoaded || (!model.isGenerating && model.configurationReady)), canStop: player.isLoaded || model.isGenerating,
            canSeek: player.isLoaded, density: .compact,
            togglePlayback: {
                if player.isLoaded { model.togglePlayback() }
                else { model.narrateClipboard(presentApplication: openApplication == nil) }
            },
            stop: model.stopPlayback, skip: { player.skip(by: $0) },
            artwork: model.playerIdentity.avatar(in: model.configuration, isNarrating: model.hasActiveNarration),
            artworkAction: openApplication ?? { model.narrateClipboard() },
            artworkActionLabel: openApplication == nil ? "朗读剪贴板" : "打开 Narrason App",
            identityLine: model.hasActiveNarration ? nil : model.configurationReady ? (model.message ?? "播放按钮朗读剪贴板") : "尚未导入配置",
            artworkConnectionStatus: model.connectionStatus,
            playbackActionLabel: player.isLoaded ? (player.isPlaying ? "暂停播放" : "继续播放") : model.isGenerating ? "正在生成讲述" : "朗读最近复制的文字",
            showsPlaybackDetails: showsPlaybackDetails,
            isFavorite: model.playerIsFavorite, canFavorite: player.isLoaded, toggleFavorite: model.togglePlayerFavorite,
            artworkAccessory: { EmptyView() }
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

}

struct NarrasonGlassSurface: ViewModifier {
    var cornerRadius: CGFloat = 24

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

