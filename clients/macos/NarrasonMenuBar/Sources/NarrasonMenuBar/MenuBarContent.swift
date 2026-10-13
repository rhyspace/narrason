import Foundation
import NarrasonTerminalCore
import SwiftUI

struct ShortcutSettingsView: View {
    @ObservedObject var model: MenuBarModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("全局快捷键").font(.headline)
                Spacer()
                Button("恢复默认快捷键") { model.resetShortcuts() }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("App 在后台时也可以使用。点击右侧按键框后按下新的组合键，按 Esc 取消录制。")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 28) {
                shortcutRow(title: "开始播放", shortcut: model.startNarrationShortcut, action: .startNarration)
                shortcutRow(title: "暂停 / 继续", shortcut: model.togglePlaybackShortcut, action: .togglePlayback)
            }

            if let shortcutMessage = model.shortcutMessage {
                Text(shortcutMessage)
                    .font(.caption2)
                    .foregroundStyle(shortcutMessage.hasPrefix("两个") ? .red : .secondary)
            }

        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onDisappear {
            model.finishShortcutRecording()
        }
    }

    private func shortcutRow(title: String, shortcut: NarrasonShortcut, action: ShortcutAction) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.caption.weight(.medium))
            Spacer()
            ShortcutRecorderButton(
                shortcut: shortcut,
                isRecording: model.activeShortcutAction == action,
                onBegin: {
                    model.beginShortcutRecording(for: action)
                }
            )
        }
        .frame(maxWidth: .infinity)
    }
}

private struct ShortcutRecorderButton: View {
    let shortcut: NarrasonShortcut
    let isRecording: Bool
    let onBegin: () -> Void

    var body: some View {
        Button(action: onBegin) {
            Text(isRecording ? "按下组合键…" : shortcut.displayName)
                .font(.caption.weight(.medium))
                .foregroundStyle(isRecording ? Color.accentColor : .primary)
                .frame(width: 112, height: 28)
                .background(
                    (isRecording ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor)),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(isRecording ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: isRecording ? 1.5 : 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRecording ? "录制快捷键" : "快捷键 \(shortcut.displayName)")
        .accessibilityValue(isRecording ? "按下组合键" : shortcut.displayName)
    }
}

struct MacNarrationPlayer: View {
    @ObservedObject var model: MenuBarModel
    @ObservedObject var player: AudioPlayerController
    private let openApplication: (() -> Void)?
    private let showsPlaybackDetails: Bool
    init(model: MenuBarModel, openApplication: (() -> Void)? = nil, showsPlaybackDetails: Bool = true) {
        self.model = model; self.player = model.player; self.openApplication = openApplication
        self.showsPlaybackDetails = showsPlaybackDetails
    }
    var body: some View {
        TerminalNarrationPlayer(
            title: model.hasActiveNarration ? model.playerTitle : "Narrason", identity: model.playerIdentity, configuration: model.configuration,
            characterCounts: model.characterCountsText,
            currentTime: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }),
            duration: player.duration, isPlaying: player.isPlaying,
            canPlay: model.clientEnabled && (player.isLoaded || (!model.isGenerating && model.selectedClipboardEntry != nil)), canStop: player.isLoaded || model.isGenerating,
            canSeek: player.isLoaded, density: .compact,
            togglePlayback: {
                if player.isLoaded { model.togglePlayback() }
                else { model.narrateSelectedClipboard() }
            },
            stop: model.stopPlayback, skip: { player.skip(by: $0) },
            artwork: model.playerIdentity.avatar(in: model.configuration, isNarrating: model.hasActiveNarration),
            artworkAction: openApplication,
            artworkActionLabel: "打开 Narrason 主 App · " + model.connectionDescription,
            identityLine: model.hasActiveNarration ? nil : model.clientEnabled ? (model.message ?? "播放按钮朗读剪贴板") : "客户端已关闭",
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

extension MenuBarModel {
    var connectionStatus: TerminalConnectionStatus {
        guard clientEnabled else { return .disconnected }
        return switch serviceState {
        case .online(true): .connected
        case .online(false), .restarting, .checking: .checking
        case .offline, .restartFailed: .disconnected
        }
    }
    var connectionDescription: String {
        guard clientEnabled else { return "客户端已关闭" }
        return switch serviceState {
        case .online(true): "服务已连接"
        case .online(false): "服务已连接，配置未完成"
        case .checking: "正在检查连接"
        case .restarting: "服务正在重启"
        case .offline: "无法连接服务"
        case .restartFailed: "服务重启失败"
        }
    }

}

/// Use the platform material, including its system accessibility behavior.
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

/// Retain app/start/resume/cancel actions when the mini-player is hidden.
struct MenuBarContent: View {
    @ObservedObject var model: MenuBarModel
    @ObservedObject private var player: AudioPlayerController
    let openApplication: () -> Void
    init(model: MenuBarModel, openApplication: @escaping () -> Void) {
        self.model = model; self.player = model.player; self.openApplication = openApplication
    }
    var body: some View {
        TerminalMiniPlayerHost(isPlaying: player.isPlaying) {
            MacNarrationPlayer(model: model, openApplication: openApplication)
        } idle: {
            MacNarrationPlayer(model: model, openApplication: openApplication, showsPlaybackDetails: false)
        }
        .padding(8).frame(width: 320)
        .tint(LibraryTheme.accent)
    }
}
