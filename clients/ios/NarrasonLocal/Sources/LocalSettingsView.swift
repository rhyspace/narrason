import SwiftUI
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
    var body: some View {
        NavigationStack {
            NarrasonPageViewport { _, _ in
                settingsForm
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
                Text("人物、模型和口播规则由 Mac 编辑并发布。每次新朗读读取最新可用版本；同步未完成时继续使用已缓存配置。")
            }
            Section {
                LabeledContent("当前文件夹", value: folderName ?? "未选择 · 历史暂存本机")
                Button("选择 iCloud Drive / Narrason 文件夹…") { choosingFolder = true }
            } header: { Text("iCloud 共享") } footer: {
                Text("请选择 Mac 发布配置使用的同一个 Narrason 文件夹。配置和历史通过 iCloud 同步，Mac 无需保持运行。")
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
            Section("关于") { LabeledContent("应用", value: "Narrason Local"); LabeledContent("版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0") }
        }
        .scrollDismissesKeyboard(.immediately).scrollContentBackground(.hidden)
        .background(ListeningTheme.background)
    }
}

struct LocalReaderCatalog: View {
    @ObservedObject var manager: NarrationManager
    @ObservedObject private var config = LocalIOSConfiguration.shared
    var body: some View {
        NavigationStack {
            NarrasonPageViewport { _, _ in
                readerList
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var readerList: some View {
        List {
            Section {
                ForEach(config.snapshot?.readers ?? [], id: \.id) { reader in
                    HStack(spacing: 12) {
                        TerminalPersonaAvatar(avatar: TerminalPlayerIdentity(personaID: reader.id).avatar(in: manager.configuration), size: 44)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(reader.name).font(.headline)
                                if reader.id == config.snapshot?.defaultReaderID { Text("默认").font(.caption).foregroundStyle(ListeningTheme.accent) }
                            }
                            if !reader.value["tags"].array.isEmpty {
                                Text(reader.value["tags"].array.map(\.string).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }.padding(.vertical, 4)
                }
            } header: { Text("人物") } footer: { Text("人物配置与 Mac 保持一致，请在 Mac 端编辑。") }
            if config.snapshot == nil { Text(config.status).foregroundStyle(.secondary) }
        }
        .scrollContentBackground(.hidden).background(ListeningTheme.background)
    }
}
