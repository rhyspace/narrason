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
            Button {
                feedback = nil
                model.narrateClipboard(presentApplication: false)
            } label: {
                HStack(spacing: 10) {
                    Image("NarrasonMark").resizable().scaledToFit().frame(width: 26, height: 26)
                    Text(model.isGenerating ? "停止生成" : "现在就读")
                        .font(.system(size: 16, weight: .semibold))
                }
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(.white)
                .background(Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255), in: RoundedRectangle(cornerRadius: 12))
                .contentShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("menubar-read-now")

            HStack(spacing: 8) {
                Button("稍后读") {
                    do { try saveForLater(); feedback = "已保存到稍后听" }
                    catch { feedback = error.localizedDescription }
                }
                .accessibilityIdentifier("menubar-read-later")
                Button("打开 APP", action: openApplication)
                    .accessibilityIdentifier("menubar-open-app")
            }
            .buttonStyle(LocalMenuBarSecondaryStyle())

            if let feedback {
                Text(feedback).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error = model.narrationError {
                Text(error).font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            TerminalMiniPlayerHost(isPlaying: player.isPlaying) {
                LocalMacNarrationPlayer(model: model, openApplication: openApplication)
            } idle: {
                LocalMacNarrationPlayer(model: model, openApplication: openApplication, showsPlaybackDetails: false)
            }
        }
        .padding(12)
        .frame(width: 320)
        .tint(LibraryTheme.accent)
    }
}

private struct LocalMenuBarSecondaryStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(Color.primary.opacity(configuration.isPressed ? 0.12 : 0.05), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}
