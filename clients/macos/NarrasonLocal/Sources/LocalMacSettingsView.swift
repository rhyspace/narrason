import AppKit
import NarrasonTerminalCore
import SwiftUI

struct LocalMacSettingsView: View {
    @ObservedObject var model: LocalMacModel
    @State private var tab = 1
    @State private var confirmClientRemoval = false

    var body: some View {
        VStack(spacing: 14) {
            Picker("设置", selection: $tab) {
                Text("服务端").tag(0)
                Text("客户端").tag(1)
            }.pickerStyle(.segmented).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if tab == 0 { serverSettings } else { clientSettings }
                }.frame(maxWidth: .infinity, alignment: .topLeading).padding(.bottom, 150)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if let message = model.message { Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
        }
        .padding(24)
        .alert("卸载客户端？", isPresented: $confirmClientRemoval) {
            Button("取消", role: .cancel) {}
            Button("卸载", role: .destructive) { model.uninstallClient() }
        } message: { Text("关闭本 App 的客户端并清除连接和快捷键设置。配置副本和播客库保留；旧 Narrason App 不受影响。") }
        .onDisappear { model.finishRecording() }
    }

    private var serverSettings: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("服务器配置基线").font(.title2.bold()); Spacer()
                Text(model.configurationReady ? "已保存独立副本" : "尚未保存").foregroundStyle(.secondary)
            }
            Text("模型、口语化规则与音频输出沿用保存时的服务器配置，本轮保留在原网页中编辑。稍后再迁移这些设置到 App。")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("打开服务器网页设置", action: model.openWebSettings)
                Button("保存服务器配置副本") { Task { await model.captureServerBaseline() } }.disabled(model.configurationReady)
                Button("导出本地配置", action: model.exportConfiguration).disabled(!model.configurationReady)
            }
            Text("原 Node 服务的安装、启停、重启与卸载继续由旧 App 管理；Narrason Local 不操作它。")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Button("检查本地引擎", action: model.checkEngine)
            Text("当前只迁移设置，口播与 TTS 引擎仍为明确的未实现状态。")
                .font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var clientSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("本地客户端").font(.title2.bold())
                HStack(spacing: 6) {
                    Circle().fill(model.clientEnabled ? .green : .secondary).frame(width: 7, height: 7)
                    Text(model.clientEnabled ? "客户端已开启" : "客户端已关闭").font(.caption)
                }
                Spacer()
                if model.clientInstalled {
                    if !model.clientEnabled { Button("卸载客户端") { confirmClientRemoval = true }.frame(width: 96, alignment: .trailing) }
                    else { Color.clear.frame(width: 96, height: 1) }
                } else { Button("安装客户端", action: model.installClient).frame(width: 96, alignment: .trailing) }
                Toggle("开启客户端", isOn: Binding(get: { model.clientEnabled }, set: model.setClientEnabled))
                    .toggleStyle(.switch).disabled(!model.clientInstalled).frame(width: 128, alignment: .trailing)
            }
            if model.clientInstalled {
                HStack {
                    TextField("服务地址", text: $model.serverAddress)
                    Button(model.connecting ? "正在连接…" : "保存并连接") { Task { await model.saveAndConnect() } }.disabled(model.connecting)
                }
                Text("此地址保留原网页入口和配置来源；本地引擎不会通过它自动回退生成。")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("历史存储").font(.headline)
                        Text(model.historyFolderName.map { "已选文件夹：\($0)" } ?? "未选择 · 历史暂存本机")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Narrason（默认）") { model.chooseHistoryFolder(defaultFolder: true) }.buttonStyle(.borderedProminent)
                    Button("其他…") { model.chooseHistoryFolder(defaultFolder: false) }.buttonStyle(.bordered)
                }
                Text("选择文件夹后沿用原有合并和保留策略。新 App 首次启动使用自己的本机存储，不自动接管旧资料库。")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                TerminalHistorySettingsView(refreshKey: model.historyRefreshID.uuidString, protectedEntryID: nil,
                    onLibraryChanged: { model.historyRefreshID = UUID() }).id(model.historyFolderName)
                Divider()
                shortcutSettings.disabled(!model.clientEnabled)
            } else { Text("安装客户端模块后可配置连接、播客库与全局快捷键。").foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var shortcutSettings: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("全局快捷键").font(.headline); Spacer()
                Button("恢复默认快捷键", action: model.resetShortcuts).buttonStyle(.borderless).font(.caption)
            }
            Text("点击按键框后按下组合键，Esc 取消。为与旧 App 并存，新客户端首次启动默认关闭；开启后会检查快捷键冲突。")
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 28) {
                shortcutRow("开始播放", shortcut: model.startShortcut, action: .startNarration)
                shortcutRow("暂停 / 继续", shortcut: model.playbackShortcut, action: .togglePlayback)
            }
            Text("本轮只保存并接线快捷键；完整讲述与播放将在引擎实现后启用。")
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
    var body: some View {
        TerminalApplicationShell(section: $model.section, isPlaying: false) {
            HStack(spacing: 10) {
                Image("NarrasonMark").resizable().scaledToFit().frame(width: 32, height: 32)
                VStack(alignment: .leading) {
                    Text("Narrason Local").font(.headline)
                    Text(model.configurationReady ? "独立配置副本" : "等待配置基线").font(.caption).foregroundStyle(.secondary)
                }
            }
        } actions: {
            HStack(spacing: 16) {
                Button { model.lifecycle?(.restart) } label: { Image(systemName: "arrow.clockwise") }.help("重启 Narrason Local App")
                Button { model.lifecycle?(.quit) } label: { Image(systemName: "power") }.help("退出 Narrason Local")
            }.buttonStyle(.borderless).disabled(model.readers.isBusy)
        } library: {
            ContentUnavailableView("播客播放稍后接入", systemImage: "books.vertical", description: Text("本轮先迁移设置；可在设置中管理历史存储与保留策略。"))
        } readers: {
            if model.configurationReady {
                TerminalReaderManagementView(store: model.readers, chooseAvatar: model.readers.chooseAvatar,
                    chooseMaster: model.readers.chooseMaster, beforeAudition: {}, localSettingsOnly: true)
            } else {
                ContentUnavailableView("尚未保存配置", systemImage: "person.2", description: Text("请在设置的服务端页保存配置基线。"))
            }
        } settings: { LocalMacSettingsView(model: model) }
          player: { EmptyView() }
        .task { await model.start() }
    }
}
