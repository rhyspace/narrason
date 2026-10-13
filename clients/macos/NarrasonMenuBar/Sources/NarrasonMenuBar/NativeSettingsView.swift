import AppKit
import NarrasonTerminalCore
import SwiftUI

struct NativeSettingsView: View {
    @ObservedObject var model: MenuBarModel
    @State private var tab = 0
    @State private var confirmServerRemoval = false
    @State private var confirmClientRemoval = false
    @State private var historyFolderName = TerminalHistoryStore.selectedFolderName
    @State private var historyFolderError: String?

    var body: some View {
        VStack(spacing: 14) {
            Picker("设置", selection: $tab) {
                Text("服务端").tag(0)
                Text("客户端").tag(1)
            }
            .pickerStyle(.segmented)
            .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if tab == 0 { serverSettings } else { clientSettings }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.bottom, 150)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let message = model.settingsMessage {
                Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            HStack {
                Text("服务端与客户端可独立运行，也可同时开启。").font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert("卸载服务端？", isPresented: $confirmServerRemoval) {
            Button("取消", role: .cancel) {}
            Button("卸载", role: .destructive) { model.manageServer(.uninstall) }
        } message: { Text("停止服务并删除独立服务端目录、程序、配置、密钥、录音、日志和启动项。客户端不受影响。旧版开发服务只移除启动注册，不删除项目源文件。") }
        .alert("卸载客户端？", isPresented: $confirmClientRemoval) {
            Button("取消", role: .cancel) {}
            Button("卸载", role: .destructive) { model.uninstallClient() }
        } message: { Text("停止播放、剪贴板监听和快捷键，清除客户端连接与快捷键设置。服务端不受影响。") }
        .onDisappear { model.finishShortcutRecording() }
    }

    private var serverSettings: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("本地服务端").font(.title2.bold())
                statusBadge(
                    model.isRestarting ? "正在重启" : model.serverRunning ? "服务已启动" : "服务已关闭",
                    color: model.isRestarting ? .orange : model.serverRunning ? .green : .secondary
                )
                Button {
                    model.restartService()
                } label: {
                    HStack(spacing: 5) {
                        TimelineView(.animation(paused: !model.isRestarting)) { context in
                            Image(systemName: "arrow.clockwise")
                                .rotationEffect(.degrees(model.isRestarting ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360 : 0))
                        }
                        Text(model.isRestarting ? "重启中" : "重启服务")
                    }
                }
                .buttonStyle(.borderless)
                .disabled(!model.serverRunning || model.isGenerating || model.isRestarting || model.serverBusy)
                Spacer(minLength: 8)
                if model.serverInstalled {
                    if !model.serverRunning {
                        Button("卸载服务端", role: .destructive) { confirmServerRemoval = true }
                            .frame(width: 96, alignment: .trailing)
                            .disabled(model.serverBusy || model.isRestarting)
                    } else {
                        Color.clear.frame(width: 96, height: 1).accessibilityHidden(true)
                    }
                } else {
                    Button("安装服务端") { model.manageServer(.install) }
                        .frame(width: 96, alignment: .trailing)
                        .disabled(model.serverBusy)
                }
                Toggle("开启服务端", isOn: Binding(
                    get: { model.serverRunning },
                    set: { model.manageServer($0 ? .start : .stop) }
                ))
                .toggleStyle(.switch)
                .disabled(!model.serverInstalled || model.serverBusy || model.isRestarting)
                .frame(width: 128, alignment: .trailing)
            }
            Text(model.serverInstalled ? (model.serverLegacy ? "已安装 · 旧版开发目录部署" : "已安装 · 独立服务端") : "未安装")
                .font(.callout).foregroundStyle(.secondary)
            Divider()
            Text("模型、口语化与音频输出在服务端网页中配置；人物与声音在顶部“朗读者”中管理。")
                .font(.callout).foregroundStyle(.secondary)
            Button("打开服务端网页设置") {
                NSWorkspace.shared.open(URL(string: "http://127.0.0.1:17831")!)
            }.disabled(!model.serverRunning)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var clientSettings: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("本地客户端").font(.title2.bold())
                statusBadge(model.clientEnabled ? "客户端已开启" : "客户端已关闭", color: model.clientEnabled ? .green : .secondary)
                Spacer()
                if model.clientInstalled {
                    if !model.clientEnabled {
                        Button("卸载客户端", role: .destructive) { confirmClientRemoval = true }
                            .frame(width: 96, alignment: .trailing)
                    } else {
                        Color.clear.frame(width: 96, height: 1).accessibilityHidden(true)
                    }
                    Toggle("开启客户端", isOn: Binding(get: { model.clientEnabled }, set: { model.setClientEnabled($0) }))
                        .toggleStyle(.switch)
                        .frame(width: 128, alignment: .trailing)
                } else {
                    Button("安装客户端") { model.installClient() }
                        .frame(width: 96, alignment: .trailing)
                    Toggle("开启客户端", isOn: .constant(false))
                        .toggleStyle(.switch)
                        .disabled(true)
                        .frame(width: 128, alignment: .trailing)
                }
            }
            if model.clientInstalled {
                HStack {
                    TextField("服务地址", text: $model.serverAddress)
                    Button("保存并连接") { model.saveServerAddress() }.disabled(model.isGenerating)
                }
                Text("可连接本机服务，或其他设备的 Tailnet HTTPS 地址。")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("历史存储").font(.headline)
                        Text(historyFolderName.map { "已选文件夹：\($0)" } ?? "未选择 · 历史暂存本机")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Narrason（默认）") { chooseDefaultHistoryFolder() }
                        .buttonStyle(.borderedProminent)
                    Button("其他…") { chooseHistoryFolder() }
                        .buttonStyle(.bordered)
                }
                if let historyFolderError {
                    Text(historyFolderError).font(.caption).foregroundStyle(.red)
                }
                Text("Narrason 使用 App 的共享 iCloud 文件夹；选择“其他”后，iPhone、iPad 与 Mac 需分别授权同一文件夹。切换时会合并旧位置及本机记录。")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                TerminalHistorySettingsView(
                    refreshKey: (historyFolderName ?? "local") + model.historyEntries.map { $0.id.uuidString }.joined(),
                    protectedEntryID: model.selectedHistoryID,
                    onLibraryChanged: { model.refreshHistory() }
                )
                .id(historyFolderName)
                Divider()
                ShortcutSettingsView(model: model).disabled(!model.clientEnabled)
            } else {
                Text("安装客户端模块后，可使用剪贴板讲述、播放器和全局快捷键。")
                    .foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statusBadge(_ title: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).font(.caption).foregroundStyle(color)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
    }

    private func chooseHistoryFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "使用此文件夹"
        panel.directoryURL = TerminalHistoryStore.historyFolderPickerStartDirectory
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        do {
            try TerminalHistoryStore.selectFolder(folder)
            historyFolderName = TerminalHistoryStore.selectedFolderName
            try TerminalHistoryStore().importLocalHistory()
            model.refreshHistory()
            historyFolderError = nil
        } catch {
            historyFolderError = error.localizedDescription
        }
    }

    private func chooseDefaultHistoryFolder() {
        do {
            try TerminalHistoryStore.selectDefaultICloudFolder()
            historyFolderName = TerminalHistoryStore.selectedFolderName
            model.refreshHistory()
            historyFolderError = nil
        } catch {
            historyFolderError = error.localizedDescription
        }
    }

}
