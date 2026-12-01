import SwiftUI
import NarrasonTerminalCore

struct LocalMacNarrationPlayer: View {
    @ObservedObject var model: LocalMacModel
    @ObservedObject var player: AudioPlayerController
    private let openApplication: (() -> Void)?
    private let showsPlaybackDetails: Bool
    private let menuBar: Bool
    private let headerActions: AnyView?
    init(model: LocalMacModel, openApplication: (() -> Void)? = nil, showsPlaybackDetails: Bool = true, menuBar: Bool = false, headerActions: AnyView? = nil) {
        self.model = model; self.player = model.player; self.openApplication = openApplication
        self.showsPlaybackDetails = showsPlaybackDetails
        self.menuBar = menuBar
        self.headerActions = headerActions
    }
    private var favoriteAction: (() -> Void)? {
        if menuBar { return nil }
        return { model.togglePlayerFavorite() }
    }

    var body: some View {
        TerminalNarrationPlayer(
            title: model.hasActiveNarration ? model.playerTitle : "Narrason", identity: model.playerIdentity, configuration: model.playbackConfiguration,
            characterCounts: model.characterCountsText,
            currentTime: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }),
            duration: player.duration, isPlaying: player.isPlaying,
            canPlay: player.isLoaded || (!model.isGenerating && model.configurationReady), canStop: player.isLoaded || model.isGenerating,
            canSeek: player.isLoaded, density: menuBar ? .menuBar : .compact,
            togglePlayback: {
                if player.isLoaded { model.togglePlayback() }
                else { model.narrateClipboard(presentApplication: openApplication == nil) }
            },
            stop: model.stopPlayback, skip: { player.skip(by: $0) },
            artwork: model.playerIdentity.avatar(in: model.playbackConfiguration, isNarrating: menuBar ? player.isPlaying : model.hasActiveNarration),
            artworkAction: openApplication ?? { model.narrateClipboard() },
            artworkActionLabel: openApplication == nil ? "朗读剪贴板" : "打开 Narrason App",
            identityLine: menuBar ? (model.hasActiveNarration ? TerminalPlayerInformation.personaName(name: model.playerIdentity.persona(in: model.playbackConfiguration)?.name) : "Narrason") : model.hasActiveNarration ? nil : model.configurationReady ? (model.message ?? "播放按钮朗读剪贴板") : "尚未导入配置",
            artworkConnectionStatus: model.connectionStatus,
            playbackActionLabel: player.isLoaded ? (player.isPlaying ? "暂停播放" : "继续播放") : model.isGenerating ? "正在生成讲述" : "朗读最近复制的文字",
            showsPlaybackDetails: showsPlaybackDetails && (!menuBar || player.isLoaded || model.isGenerating),
            showsPlaybackControls: !menuBar,
            headerActions: headerActions,
            isFavorite: model.playerIsFavorite, canFavorite: player.isLoaded, toggleFavorite: favoriteAction,
            artworkAccessory: { EmptyView() }
        )
        .padding(.horizontal, menuBar ? 0 : 12)
        .padding(.vertical, menuBar ? 0 : 10)
    }

}

struct NarrasonGlassSurface: ViewModifier {
    var cornerRadius: CGFloat = 24

    func body(content: Content) -> some View {
        content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
