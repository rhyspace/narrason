import SwiftUI
import NarrasonTerminalCore

struct LocalMenuBarContent: View {
    @ObservedObject var model: LocalMacModel
    @ObservedObject private var player: AudioPlayerController
    let openApplication: () -> Void
    let saveForLater: () throws -> Void
    @State private var feedback: String?

    init(model: LocalMacModel, openApplication: @escaping () -> Void, saveForLater: @escaping () throws -> Void) {
        self.model = model
        self.player = model.player
        self.openApplication = openApplication
        self.saveForLater = saveForLater
    }

    var body: some View {
        VStack(spacing: 10) {
            LocalMacNarrationPlayer(model: model, openApplication: openApplication, menuBar: true,
                headerActions: AnyView(HStack(spacing: 2) {
                    iconButton("稍后读", symbol: "text.badge.plus", identifier: "menubar-read-later") {
                        do { try saveForLater(); feedback = "已保存到稍后听" }
                        catch { feedback = error.localizedDescription }
                    }
                    iconButton(playbackLabel, symbol: player.isPlaying ? "pause.fill" : "play.fill", identifier: "menubar-read-now") {
                        feedback = nil
                        if canResume { model.togglePlayback() }
                        else { model.narrateClipboard(presentApplication: false) }
                    }
                    .disabled(!canResume && (model.isGenerating || !model.configurationReady))
                    iconButton("终止", symbol: "stop.fill", identifier: "menubar-stop", action: model.stopPlayback)
                        .disabled(!player.isLoaded && !model.isGenerating)
                    iconButton(model.playerIsFavorite ? "取消标星" : "标星", symbol: model.playerIsFavorite ? "star.fill" : "star", identifier: "menubar-favorite", selected: model.playerIsFavorite, action: model.togglePlayerFavorite)
                        .disabled(!player.isLoaded)
                }))

            if let feedback {
                Text(feedback).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error = model.narrationError {
                Text(error).font(.caption).foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }


        }
        .padding(10)
        .frame(width: 250)
        .tint(LibraryTheme.accent)
    }

    private var canResume: Bool {
        player.isLoaded && (player.isPlaying || model.isGenerating || player.currentTime < player.duration)
    }

    private var playbackLabel: String {
        player.isPlaying ? "暂停" : canResume ? "继续播放" : model.isGenerating ? "正在生成" : "现在播"
    }

    private func iconButton(_ title: String, symbol: String, identifier: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 26, height: 26)
                .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(LocalMenuBarIconStyle(selected: selected))
        .accessibilityIdentifier(identifier)
        .accessibilityLabel(title)
        .help(title)
    }
}

private struct LocalMenuBarIconStyle: ButtonStyle {
    var selected = false
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(selected && isEnabled ? LibraryTheme.accent : Color.primary.opacity(isEnabled ? 0.65 : 0.25))
            .background(Color.primary.opacity(configuration.isPressed ? 0.12 : isHovered ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 7))
            .onHover { isHovered = $0 }
    }
}
