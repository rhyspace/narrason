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
    init(model: MenuBarModel, openApplication: (() -> Void)? = nil) {
        self.model = model; self.player = model.player; self.openApplication = openApplication
    }
    var body: some View {
        TerminalNarrationPlayer(
            title: model.hasActiveNarration ? model.playerTitle : "Narrason", identity: model.playerIdentity, configuration: model.configuration,
            characterCounts: model.characterCountsText,
            currentTime: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }),
            duration: player.duration, isPlaying: player.isPlaying,
            canPlay: player.isLoaded, canStop: player.isLoaded || model.isGenerating,
            canSeek: player.isLoaded, density: .compact,
            togglePlayback: model.togglePlayback,
            stop: model.stopPlayback, skip: { player.skip(by: $0) },
            artwork: model.hasActiveNarration ? model.playerIdentity.avatar(in: model.configuration) : .appIcon,
            artworkAction: model.performPrimaryAction,
            artworkActionLabel: model.isGenerating ? "取消当前讲述" : "朗读最近复制的文字",
            canActivateArtwork: model.clientEnabled,
            identityLine: model.hasActiveNarration ? nil : model.clientEnabled ? (model.message ?? "点击封面朗读剪贴板") : "客户端已关闭",
            artworkAccessory: {
                if let openApplication {
                    Button(action: openApplication) {
                        Image(systemName: "macwindow")
                            .font(.system(size: 15, weight: .medium))
                            .frame(width: 25, height: 30)
                            .overlay(alignment: .bottomTrailing) {
                                Circle().fill(connectionColor).frame(width: 6, height: 6)
                                    .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1))
                                    .offset(x: 1, y: -3)
                            }
                    }
                    .help("打开 Narrason 主 App · " + connectionDescription)
                    .accessibilityLabel("打开 Narrason 主 App")
                    .accessibilityValue(connectionDescription)
                }
            }
        )
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var connectionColor: Color {
        guard model.clientEnabled else { return .secondary }
        return switch model.serviceState {
        case .online(true): .green
        case .online(false), .restarting: .orange
        case .offline, .restartFailed: .red
        case .checking: .secondary
        }
    }
    private var connectionDescription: String {
        guard model.clientEnabled else { return "客户端已关闭" }
        return switch model.serviceState {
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

/// The status-item popover contains only the compact player and its app entry.
struct MenuBarContent: View {
    @ObservedObject var model: MenuBarModel
    let openApplication: () -> Void
    var body: some View {
        MacNarrationPlayer(model: model, openApplication: openApplication)
            .padding(8).frame(width: 340)
        .tint(LibraryTheme.accent)
    }
}
