import AppKit
import NarrasonLibraryCore
import NarrasonTerminalCore
import SwiftUI

struct LocalMacSettingsView: View {
    @ObservedObject var model: LocalMacModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("设置").font(.title2.bold())
                credentialSettings
                Divider()
                HStack {
                    Text("配置").font(.headline); Spacer()
                    Text(model.configurationReady ? "已保存在资料库" : "尚未导入").font(.caption).foregroundStyle(.secondary)
                    if !model.configurationReady { Button("导入配置…", action: model.importConfiguration) }
                    Button("导出配置…", action: model.exportConfiguration).disabled(!model.configurationReady)
                }
                Text("人物、模型、口语化规则和输出参数保存在当前资料库；两端共享人物，Mac 编辑全局设置。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text(model.configurationSyncStatus).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("检查同步") { Task { await model.publishSharedConfiguration() } }.disabled(!model.configurationReady)
                }
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("统一资料库").font(.headline)
                        Text(model.historyFolderName.map { "已选文件夹：\($0)" } ?? "尚未启用统一资料库")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Narrason（默认）") { model.chooseHistoryFolder(defaultFolder: true) }.buttonStyle(.borderedProminent)
                    Button("其他…") { model.chooseHistoryFolder(defaultFolder: false) }.buttonStyle(.bordered)
                }
                if let id = model.libraryID {
                    Text("资料库 ID：" + id.uuidString).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                } else {
                    Button("检查并启用现有资料库", action: model.adoptExistingLibrary)
                }
                Text("配置、录音、收藏、声音资源和运行记录共用这个身份。切换资料库不会自动导入另一库的资料。")
                    .font(.caption).foregroundStyle(.secondary)
                TerminalHistorySettingsView(refreshKey: model.historyRefreshID.uuidString, protectedEntryID: nil,
                    onLibraryChanged: { model.historyRefreshID = UUID() }).id(model.historyFolderName)
                Divider()
                Toggle("启用全局快捷键", isOn: Binding(get: { model.clientEnabled }, set: model.setClientEnabled)).toggleStyle(.switch)
                if let status = model.shortcutMessage { Text(status).font(.caption).foregroundStyle(.secondary) }
                shortcutSettings
                Divider()
                Text("讲述在本 App 内执行，直接连接阿里云百炼。").font(.caption).foregroundStyle(.secondary)
                if let message = model.message { Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }
        .onDisappear { model.finishRecording() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { model.refreshCredentialStatus() } }
    }

    private var credentialSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("阿里云百炼").font(.headline)
            Text("API Key 保存在本 App 的系统钥匙串中，配置导出不包含密钥。")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("按量付费 API Key").frame(width: 140, alignment: .leading)
                SecureField(model.apiKeyConfigured ? "已保存；输入以替换" : "输入 API Key", text: $model.apiKeyInput)
                    .textContentType(.password)
                Button("保存") { model.saveCredential(.payAsYouGo) }.disabled(model.apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            HStack {
                Text("Token Plan API Key").frame(width: 140, alignment: .leading)
                SecureField(model.tokenPlanKeyConfigured ? "已保存；输入以替换" : "可选，输入 API Key", text: $model.tokenPlanKeyInput)
                    .textContentType(.password)
                Button("保存") { model.saveCredential(.tokenPlan) }.disabled(model.tokenPlanKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let message = model.credentialMessage { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private var shortcutSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("全局快捷键").font(.headline); Spacer()
                Button("恢复默认快捷键", action: model.resetShortcuts).buttonStyle(.borderless).font(.caption)
            }
            Text("点击按键框后按下组合键，Esc 取消。首次启动默认关闭；开启后会检查快捷键冲突。")
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 28) {
                shortcutRow("朗读剪贴板", shortcut: model.startShortcut, action: .startNarration)
                shortcutRow("暂停 / 继续", shortcut: model.playbackShortcut, action: .togglePlayback)
            }
            Text("朗读快捷键读取当前剪贴板；再次触发停止生成。暂停 / 继续控制播放。")
                .font(.caption).foregroundStyle(.secondary)
        }.onDisappear { model.finishRecording() }
    }

    private func shortcutRow(_ title: String, shortcut: NarrasonShortcut, action: ShortcutAction) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.caption.weight(.medium)); Spacer()
            Button { model.beginRecording(action) } label: {
                Text(model.recording == action ? "按下组合键…" : shortcut.displayName)
                    .font(.caption.weight(.medium)).frame(width: 112, height: 28)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(model.recording == action ? Color.accentColor : Color(nsColor: .separatorColor)))
            }.buttonStyle(.plain)
        }.frame(maxWidth: .infinity)
    }
}

struct LocalMacRootView: View {
    @ObservedObject var model: LocalMacModel
    @ObservedObject private var player: AudioPlayerController
    init(model: LocalMacModel) { self.model = model; self.player = model.player }
    var body: some View {
        LocalApplicationShell(section: $model.section, isPlayerVisible: player.isLoaded) {
            HStack(spacing: 10) {
                Button(action: model.narrateClipboard) { Image("NarrasonMark").resizable().scaledToFit().frame(width: 32, height: 32) }.buttonStyle(.plain).help("朗读剪贴板")
                VStack(alignment: .leading) {
                    Text("Narrason").font(.headline)
                    Text(model.configurationReady ? "本地配置" : "等待导入配置").font(.caption).foregroundStyle(.secondary)
                }
            }
        } actions: {
            HStack(spacing: 16) {
                Button(action: model.narrateClipboard) {
                    Label(model.isGenerating ? "取消讲述" : "朗读剪贴板", systemImage: model.isGenerating ? "stop.fill" : "waveform")
                }
                Button { model.lifecycle?(.restart) } label: { Image(systemName: "arrow.clockwise") }.help("重启 Narrason App")
                Button { model.lifecycle?(.quit) } label: { Image(systemName: "power") }.help("退出 Narrason")
            }.buttonStyle(.borderless).disabled(model.readers.isBusy)
        } library: {
            LocalMacLibraryView(model: model)
        } readers: {
            if model.configurationReady {
                TerminalReaderManagementView(store: model.readers, chooseAvatar: model.readers.chooseAvatar,
                    chooseMaster: model.readers.chooseMaster, beforeAudition: {}, cloudDeletionEnabled: true)
            } else {
                ContentUnavailableView("尚未保存配置", systemImage: "person.2", description: Text("请在设置中导入配置。"))
            }
        } settings: { LocalMacSettingsView(model: model) }
          developer: { LocalDeveloperView(model: model).id(model.libraryID) }
          player: {
            LocalMacNarrationPlayer(model: model, openApplication: { model.section = .library })
                .frame(width: 320)
                .modifier(NarrasonGlassSurface())
                .shadow(color: .black.opacity(0.12), radius: 16, y: 5)
                .padding(.bottom, 18)
          }
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(LibraryTheme.accent)
        .task { await model.start() }
        .onChange(of: model.section) { _, section in
            NSApp.keyWindow?.makeFirstResponder(nil)
            if section != .settings { model.finishRecording() }
            if section == .library { model.refreshHistory() }
            Task { await model.refreshPresentationConfiguration() }
        }
        .onChange(of: model.readers.isDirty) { _, dirty in
            if !dirty { Task { await model.refreshPresentationConfiguration() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .init("NarrasonLocalSharedFolderChanged"))) { _ in
            Task { await model.publishSharedConfiguration() }
        }
        .onReceive(player.$isPlaying) { if $0 { model.readers.stopPreview() } }
        .alert("讲述未完成", isPresented: Binding(get: { model.narrationError != nil }, set: { if !$0 { model.narrationError = nil } })) {
            Button("好", role: .cancel) { model.narrationError = nil }
        } message: { Text(model.narrationError ?? "") }
    }
}
