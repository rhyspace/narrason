import Foundation
import NarrasonTerminalCore
import SwiftUI

struct MenuBarContent: View {
    @ObservedObject var model: MenuBarModel
    @ObservedObject private var player: AudioPlayerController
    var openSettings: () -> Void
    @State private var openSetting: SettingMenu?

    init(model: MenuBarModel, openSettings: @escaping () -> Void) {
        self.openSettings = openSettings
        self.model = model
        self.player = model.player
    }

    var body: some View {
        VStack(spacing: 0) {
            serviceHeader
            if model.clientEnabled {
                Divider()
                miniPlayer
                Divider()
                requestSettings
            }
        }
        .alert("历史记录", isPresented: Binding(get: { model.historyError != nil }, set: { if !$0 { model.historyError = nil } })) {
            Button("好", role: .cancel) { model.historyError = nil }
        } message: { Text(model.historyError ?? "") }
        .frame(width: 288)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { model.refreshHistory() }
        .popover(item: $openSetting, arrowEdge: .bottom) { setting in
            settingPopover(for: setting)
        }
    }

    private var serviceHeader: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text("Narrason").font(.headline)
                    Button(action: openSettings) { Image(systemName: "gearshape").font(.caption) }
                        .buttonStyle(.plain).help("设置")
                }
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                    Text(statusText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: 100, alignment: .leading)

            Button(action: model.performPrimaryAction) {
                ZStack(alignment: .bottomTrailing) {
                    NarrasonMark().padding(6)
                    Image(systemName: primarySymbol)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255), in: Circle())
                        .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 2))
                        .offset(x: 2, y: 2)
                }
                .frame(width: 50, height: 50)
                .background(activePlayback ? Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255).opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(activePlayback ? Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255).opacity(0.28) : .clear))
                .scaleEffect(activePlayback ? 0.94 : 1)
            }
            .buttonStyle(.plain)
            .disabled(!model.clientEnabled)
            .help(primaryActionHelp)
            .accessibilityLabel(primaryActionHelp)

            Button {
                openSetting = .clipboard
            } label: {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("历史记录")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 3) {
                        Text("\(model.historyEntries.count) 条")
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 64, alignment: .trailing)
            }
            .buttonStyle(.plain)
            .disabled(!model.clientEnabled || model.isGenerating)
            .help("播放已保存的讲述")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var miniPlayer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 9) {
                NarrasonMark().frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 3) {
                    Text("讲述播放器")
                        .font(.caption.weight(.semibold))
                    ScrollingSubtitle(text: model.subtitleText, isActive: activePlayback)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: model.togglePlayback) {
                    Image(systemName: playerSymbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255).opacity(player.isLoaded ? 1 : 0.4), in: Circle())
                }
                .disabled(!player.isLoaded)
                .keyboardShortcut(.space, modifiers: [])
                .accessibilityLabel(player.isPlaying ? "暂停播放" : "继续播放")
                Button {
                    if model.isGenerating { model.cancelGeneration() }
                    player.stop()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 10))
                        .frame(width: 22, height: 30)
                }
                .disabled(!player.isLoaded && !model.isGenerating)
                .accessibilityLabel("停止播放")
            }
            HStack {
                Text(model.characterCountsText).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(Self.time(player.currentTime)) / \(Self.time(player.duration))")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            HStack(spacing: 7) {
                Button { player.skip(by: -15) } label: {
                    Image(systemName: "gobackward.15").frame(width: 25, height: 25)
                }
                .disabled(!player.isLoaded)
                .accessibilityLabel("后退 15 秒")
                Slider(value: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }), in: 0...max(player.duration, 1))
                    .controlSize(.mini)
                    .disabled(!player.isLoaded)
                    .accessibilityLabel("播放进度")
                Button { player.skip(by: 15) } label: {
                    Image(systemName: "goforward.15").frame(width: 25, height: 25)
                }
                .disabled(!player.isLoaded)
                .accessibilityLabel("前进 15 秒")
            }
            .font(.system(size: 12, weight: .semibold))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var requestSettings: some View {
        HStack(spacing: 8) {
            settingsButton(title: "人物", value: selectedPersonaName, setting: .persona)
            settingsButton(title: "压缩", value: model.selectedCompressionRatio.map(Self.ratio) ?? NarrasonTerminalContract.automaticSettingName, setting: .compression)
            settingsButton(title: "语速", value: model.selectedSpeed.map(NarrasonTerminalContract.speedLabel) ?? NarrasonTerminalContract.automaticSettingName, setting: .speed)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .disabled(model.isGenerating || model.configuration == nil)
    }

    private func settingsButton(title: String, value: String, setting: SettingMenu) -> some View {
        Button {
            openSetting = setting
        } label: {
            HStack(spacing: 3) {
                Text("\(title)：\(value)")
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 8)
        }
        .buttonStyle(.borderless)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func settingPopover(for setting: SettingMenu) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(setting.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.top, 8)
            switch setting {
            case .clipboard:
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        if model.historyEntries.isEmpty { Text("生成完成后自动保存").font(.caption).padding(10) }
                        ForEach(model.historyEntries) { entry in
                            Button {
                                model.replayHistory(entry)
                                openSetting = nil
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.title).lineLimit(2)
                                    Text(entry.createdAt.formatted()).font(.caption2).foregroundStyle(.secondary)
                                }.font(.caption).frame(maxWidth: .infinity, alignment: .leading).padding(10).contentShape(Rectangle())
                            }
                        }
                    }
                }.frame(maxHeight: 280)
            case .persona:
                Button {
                    model.selectedPersonaId = NarrasonTerminalContract.autoPersonaID
                    openSetting = nil
                } label: {
                    menuChoice(NarrasonTerminalContract.autoPersonaName, selected: model.selectedPersonaId == NarrasonTerminalContract.autoPersonaID)
                }
                ForEach(model.configuration?.personas ?? [], id: \.id) { persona in
                    Button {
                        model.selectedPersonaId = persona.id
                        openSetting = nil
                    } label: {
                        menuChoice(persona.name, selected: model.selectedPersonaId == persona.id)
                    }
                }
            case .compression:
                Button {
                    model.selectedCompressionRatio = nil
                    openSetting = nil
                } label: {
                    menuChoice(NarrasonTerminalContract.automaticSettingName, selected: model.selectedCompressionRatio == nil)
                }
                ForEach(model.compressionRatios, id: \.self) { value in
                    Button {
                        model.selectedCompressionRatio = value
                        openSetting = nil
                    } label: {
                        menuChoice(Self.ratio(value), selected: model.selectedCompressionRatio == value)
                    }
                }
            case .speed:
                Button {
                    model.selectedSpeed = nil
                    openSetting = nil
                } label: {
                    menuChoice(NarrasonTerminalContract.automaticSettingName, selected: model.selectedSpeed == nil)
                }
                ForEach(model.speeds, id: \.self) { value in
                    Button {
                        model.selectedSpeed = value
                        openSetting = nil
                    } label: {
                        menuChoice(NarrasonTerminalContract.speedLabel(value), selected: model.selectedSpeed == value)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.bottom, 6)
        .frame(width: settingMenuWidth(for: setting))
    }

    private func settingMenuWidth(for setting: SettingMenu) -> CGFloat {
        switch setting {
        case .clipboard:
            return 260
        case .persona:
            // Keep the menu close to the longest visible persona name without
            // allowing an unusually long name to turn it into a wide panel.
            let longestName = model.configuration?.personas.map(\.name.count).max() ?? 0
            return min(max(96, CGFloat(longestName) * 14 + 46), 168)
        case .compression, .speed:
            return 92
        }
    }

    private func clipboardChoice(_ entry: ClipboardEntry, index: Int) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.clipboardPreview(entry.text))
                    .font(.caption)
                    .lineLimit(1)
                Text("\(index == 0 ? "最新" : "第 \(index + 1) 条") · \(entry.text.count) 字 · \(entry.capturedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if model.selectedClipboardEntryId == entry.id {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }

    private func menuChoice(_ title: String, selected: Bool) -> some View {
        SettingMenuChoice(title: title, selected: selected)
    }

    private var activePlayback: Bool { model.isGenerating || player.isPlaying }
    private var primarySymbol: String { model.isGenerating ? "stop.fill" : "waveform" }
    private var playerSymbol: String { player.isPlaying ? "pause.fill" : "play.fill" }
    private var primaryActionHelp: String {
        if model.isGenerating { return "取消本次讲述" }
        return model.selectedClipboardEntry == nil ? "最近复制中没有文字" : "朗读所选复制内容"
    }
    private var clipboardSelectionLabel: String {
        guard let entry = model.selectedClipboardEntry, let position = model.selectedClipboardPosition else { return "暂无" }
        let positionText = position == 1 ? "最新" : "第\(position)条"
        return "\(positionText) · \(entry.text.count)字"
    }
    private var selectedPersonaName: String {
        let id = model.selectedPersonaId
        if id == NarrasonTerminalContract.autoPersonaID { return NarrasonTerminalContract.autoPersonaName }
        return model.configuration?.personas.first(where: { $0.id == id })?.name ?? "等待服务"
    }
    private var statusColor: Color {
        if !model.clientEnabled { return model.serverRunning ? .green : .secondary }
        return switch model.serviceState { case .checking, .restarting: .orange; case .online(true): .green; case .online(false): .orange; case .offline, .restartFailed: .red }
    }
    private var statusText: String {
        if !model.clientEnabled { return model.serverRunning ? "服务端运行中" : "模块已关闭" }
        return switch model.serviceState { case .checking: "检查服务中"; case .restarting: "正在重启"; case .online(true): "服务正常"; case .online(false): "等待配置"; case .offline: "服务未运行"; case .restartFailed: "重启失败" }
    }
    private static func time(_ value: TimeInterval) -> String {
        guard value.isFinite, value >= 0 else { return "0:00" }
        let seconds = Int(value.rounded(.down))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
    private static func ratio(_ value: Double) -> String { NarrasonTerminalContract.compressionLabel(value) }
    private static func clipboardPreview(_ text: String) -> String {
        let collapsed = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let preview = String(collapsed.prefix(28))
        return collapsed.count > preview.count ? preview + "…" : preview
    }
}

private struct SettingMenuChoice: View {
    let title: String
    let selected: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            if selected {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.semibold))
            }
        }
        .foregroundStyle(isHovered ? Color(nsColor: .selectedMenuItemTextColor) : Color.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .background(
            isHovered ? Color.accentColor : .clear,
            in: RoundedRectangle(cornerRadius: 4, style: .continuous)
        )
        .onHover { isHovered = $0 }
    }
}

private enum SettingMenu: String, Identifiable {
    case clipboard, persona, compression, speed

    var id: String { rawValue }
    var title: String {
        switch self {
        case .clipboard: "历史记录"
        case .persona: "人物"
        case .compression: "压缩"
        case .speed: "语速"
        }
    }
}

struct ShortcutSettingsView: View {
    @ObservedObject var model: MenuBarModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("全局快捷键")
                .font(.headline)
            Text("App 在后台时也可以使用。点击右侧按键框后按下新的组合键，按 Esc 取消录制。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            shortcutRow(
                title: "开始播放",
                shortcut: model.startNarrationShortcut,
                action: .startNarration
            )
            shortcutRow(
                title: "暂停 / 继续",
                shortcut: model.togglePlaybackShortcut,
                action: .togglePlayback
            )

            if let shortcutMessage = model.shortcutMessage {
                Text(shortcutMessage)
                    .font(.caption2)
                    .foregroundStyle(shortcutMessage.hasPrefix("两个") ? .red : .secondary)
            }

            Button("恢复默认快捷键") {
                model.resetShortcuts()
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(width: 260, alignment: .leading)
        .onDisappear {
            model.finishShortcutRecording()
        }
    }

    private func shortcutRow(title: String, shortcut: NarrasonShortcut, action: ShortcutAction) -> some View {
        HStack {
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

private struct ScrollingSubtitle: View {
    let text: String
    let isActive: Bool
    @State private var offset: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            Text(text)
                .font(.caption)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .offset(x: offset)
                .onAppear { restart(width: proxy.size.width) }
                .onChange(of: text) { _, _ in restart(width: proxy.size.width) }
                .onChange(of: isActive) { _, _ in restart(width: proxy.size.width) }
        }
        .frame(height: 15)
        .clipped()
        .foregroundStyle(isActive ? .primary : .secondary)
    }

    private func restart(width: CGFloat) {
        guard isActive else { offset = 0; return }
        offset = width
        let distance = max(width, CGFloat(text.count) * 6.5)
        withAnimation(.linear(duration: max(6, Double(distance) / 18)).repeatForever(autoreverses: false)) {
            offset = -distance
        }
    }
}
