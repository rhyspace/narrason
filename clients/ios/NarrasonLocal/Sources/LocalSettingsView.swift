import SwiftUI
import NarrasonLibraryCore
import UniformTypeIdentifiers
import NarrasonTerminalCore

/// Configuration editing belongs to Mac. This page only grants folder access,
/// refreshes the read-only snapshot and stores this device's credentials.
struct NarrasonSettingsPage: View {
    @ObservedObject var manager: NarrationManager
    @ObservedObject private var config = LocalIOSConfiguration.shared
    @State private var choosingFolder = false
    @State private var payg = ""
    @State private var token = ""
    @State private var folderName = TerminalHistoryStore.selectedFolderName
    @AppStorage(ClipboardControlDiagnostics.resultKey) private var lastControlResult = "Narrason 后台尚未收到操作"
    var body: some View {
        NavigationStack {
            NarrasonPageViewport { barEdge, barInset in
                settingsForm
                    .padding(barEdge, barInset)
            }
            .toolbar(.hidden, for: .navigationBar)
            .tint(ListeningTheme.accent)
            .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
                do {
                    try TerminalHistoryStore.selectFolder(result.get())
                    folderName = TerminalHistoryStore.selectedFolderName
                    manager.refreshHistory()
                    Task { await manager.refreshPersonas() }
                } catch { manager.historyError = error.localizedDescription }
            }
            .fileDialogDefaultDirectory(TerminalHistoryStore.historyFolderPickerStartDirectory)
        }
    }

    private var settingsForm: some View {
        Form {
            Section {
                Text(config.status).font(.subheadline)
                if let revision = config.snapshot?.revision { LabeledContent("配置版本", value: String(revision.prefix(8))) }
                Button(config.refreshing ? "正在读取…" : "读取最新配置") { Task { await manager.refreshPersonas() } }.disabled(config.refreshing)
            } header: { Text("Mac 配置") } footer: {
                Text("人物可在本机编辑；模型和口播规则由 Mac 编辑并发布。每次新朗读读取最新可用版本；同步未完成时继续使用已缓存配置。")
            }
            Section {
                LabeledContent("当前文件夹", value: folderName ?? "尚未启用统一资料库")
                if let id = LibrarySelection.selectedID { LabeledContent("资料库 ID", value: id.uuidString).textSelection(.enabled) }
                Button("选择 iCloud Drive / Narrason 文件夹…") { choosingFolder = true }
            } header: { Text("统一资料库") } footer: {
                Text("请选择 Mac 发布配置使用的同一个 Narrason 文件夹。配置、录音、收藏、声音资源和运行记录共用资料库 ID。切换文件夹不会自动导入另一库资料，Mac 无需保持运行。")
            }
            Section {
                SecureField(config.paygPresent ? "按量付费 API Key · 已保存" : "按量付费 API Key", text: $payg)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("保存按量付费 Key") { config.saveKey(payg, profile: .payAsYouGo); payg = "" }.disabled(payg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                SecureField(config.tokenPresent ? "Token Plan API Key · 已保存" : "Token Plan API Key", text: $token)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("保存 Token Plan Key") { config.saveKey(token, profile: .tokenPlan); token = "" }.disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if !config.credentialStatus.isEmpty { Text(config.credentialStatus).font(.caption) }
            } header: { Text("本设备 API Key") } footer: {
                Text("Key 保存在本设备钥匙串中，不进入共享配置。密钥跨设备同步以后接入。讲述直接连接阿里云百炼。")
            }
            Section("历史存储") {
                TerminalHistorySettingsView(refreshKey: (folderName ?? "local") + manager.historyEntries.map { $0.id.uuidString }.joined(), protectedEntryID: manager.state == .idle ? nil : manager.selectedHistoryID, onLibraryChanged: manager.refreshHistory)
            }
            Section("控制中心") {
                Text(lastControlResult).font(.subheadline).textSelection(.enabled)
                Text("后台读取受系统粘贴授权限制。可在控制中心添加“快捷指令”，选择“获取剪贴板 → 现在读”的两步工作流；系统取好文字后，Narrason 在后台开始播放。稍后读使用同样的接入方式。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("关于") { LabeledContent("应用", value: "Narrason"); LabeledContent("版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0") }
        }
        .scrollDismissesKeyboard(.immediately).scrollContentBackground(.hidden)
        .background(ListeningTheme.background)
    }
}
