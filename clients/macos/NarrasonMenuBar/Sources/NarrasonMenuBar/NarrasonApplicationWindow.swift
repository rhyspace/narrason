import AppKit
import NarrasonTerminalCore
import SwiftUI

@MainActor
final class NarrasonApplicationNavigation: ObservableObject {
    @Published var section: TerminalApplicationSection = .library
    let readers: ReaderManagementModel
    init(model: MenuBarModel) {
        readers = ReaderManagementModel(serviceURL: model.serviceURL) { [weak model] in
            Task { await model?.refresh() }
        }
    }
}

struct NarrasonApplicationWindow: View {
    @ObservedObject var model: MenuBarModel
    @ObservedObject var navigation: NarrasonApplicationNavigation

    @ObservedObject private var readers: ReaderManagementModel
    @ObservedObject private var player: AudioPlayerController
    init(model: MenuBarModel, navigation: NarrasonApplicationNavigation) {
        self.model = model; self.navigation = navigation; self.readers = navigation.readers
        self.player = model.player
    }

    var body: some View {
        TerminalApplicationShell(section: $navigation.section, isPlaying: player.isPlaying) {
            TerminalApplicationBrand(status: model.connectionStatus, description: model.connectionDescription)
        } actions: {
            HStack(spacing: 16) {
                Button(action: model.performPrimaryAction) {
                    Label(model.isGenerating ? "取消讲述" : "朗读剪贴板", systemImage: model.isGenerating ? "stop.fill" : "waveform")
                }
                .disabled(!model.clientEnabled || (!model.isGenerating && model.selectedClipboardEntry == nil))
                .help("朗读最近复制的文字")
                HStack(spacing: 12) {
                    Button { NSApp.keyWindow?.makeFirstResponder(nil); model.restartApp() } label: { Image(systemName: "arrow.clockwise").font(.system(size: 15)) }
                        .help("重启 Narrason App").accessibilityLabel("重启 Narrason App")
                    Button { NSApp.keyWindow?.makeFirstResponder(nil); model.quit() } label: { Image(systemName: "power").font(.system(size: 16)) }
                        .help("退出 Narrason").accessibilityLabel("退出 Narrason")
                }.buttonStyle(.borderless).disabled(readers.isBusy)
            }
        } library: {
            NarrationLibraryWindow(model: model)
        } readers: {
            ReaderManagementView(model: model, store: readers)
        } settings: {
            NativeSettingsView(model: model)
        } player: {
            MacNarrationPlayer(model: model, openApplication: { navigation.section = .library })
                .frame(width: 320)
                .modifier(NarrasonGlassSurface())
                .shadow(color: .black.opacity(0.12), radius: 16, y: 5)
                .padding(.bottom, 18)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(LibraryTheme.accent)
        .onReceive(model.player.$isPlaying) { if $0 { readers.stopPreview() } }
        .onChange(of: navigation.section) { _, section in
            NSApp.keyWindow?.makeFirstResponder(nil)
            if section != .settings { model.finishShortcutRecording() }
            if section == .library { model.refreshHistory() }
        }
    }
}
