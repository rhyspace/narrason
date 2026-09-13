import AppKit
import SwiftUI

struct NativeSettingsView: View {
    @ObservedObject var model: MenuBarModel
    @State private var tab = 0
    @State private var confirmServerRemoval = false
    @State private var confirmClientRemoval = false

    var body: some View {
        VStack(spacing: 16) {
            Picker("设置", selection: $tab) {
                Text("服务端").tag(0)
                Text("客户端").tag(1)
            }.pickerStyle(.segmented)
            if tab == 0 { serverSettings } else { clientSettings }
            Spacer(minLength: 0)
            if let message = model.settingsMessage {
                Text(message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            HStack {
                Text("服务端与客户端可独立运行，也可同时开启。").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("退出 Narrason") { model.quit() }
            }
        }
        .padding(24)
        .frame(width: 580, height: 470)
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
            Text("本地服务端").font(.title2.bold())
            Text(model.serverRunning ? "服务已启动" : "服务已关闭").foregroundStyle(model.serverRunning ? .green : .secondary)
            Text(model.serverInstalled ? (model.serverLegacy ? "已安装 · 旧版开发目录部署" : "已安装 · 独立服务端") : "未安装")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button(model.serverInstalled ? "卸载服务端" : "安装服务端") {
                    if model.serverInstalled { confirmServerRemoval = true }
                    else { model.manageServer(.install) }
                }
                Button(model.serverRunning ? "停止服务" : "启动服务") {
                    model.manageServer(model.serverRunning ? .stop : .start)
                }.disabled(!model.serverInstalled)
                if model.serverBusy { ProgressView().controlSize(.small) }
            }.disabled(model.serverBusy)
            Divider()
            Text("模型、口语化、人格与音频输出继续在网页中配置。")
                .font(.callout).foregroundStyle(.secondary)
            Button("打开服务端网页设置") {
                NSWorkspace.shared.open(URL(string: "http://127.0.0.1:17831")!)
            }.disabled(!model.serverRunning)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var clientSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("本地客户端").font(.title2.bold())
                Spacer()
                if model.clientInstalled {
                    Toggle("开启客户端", isOn: Binding(get: { model.clientEnabled }, set: { model.setClientEnabled($0) }))
                        .toggleStyle(.switch)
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
                ShortcutSettingsView(model: model).disabled(!model.clientEnabled)
                Button("卸载客户端", role: .destructive) { confirmClientRemoval = true }
            } else {
                Text("安装客户端模块后，可使用剪贴板讲述、播放器和全局快捷键。")
                    .foregroundStyle(.secondary)
                Button("安装客户端") { model.installClient() }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
