import SwiftUI
import NarrasonEngineCore

/// Shared shell source used only by the two independent Local app targets.
struct LocalAppView: View {
    private let backend: any NarrationBackend
    @State private var probeID: UUID?
    @State private var status = "尚未检查"
    @State private var eventLabels: [String] = []

    init(backend: any NarrationBackend = LocalEngineBackend()) {
        self.backend = backend
    }

    var body: some View {
        TabView {
            NavigationStack {
                ContentUnavailableView("播客资料库尚未接入", systemImage: "books.vertical",
                                       description: Text("本轮不读取或迁移现有录音。"))
                    .navigationTitle("播客")
            }
            .tabItem { Label("播客", systemImage: "books.vertical") }

            NavigationStack {
                ContentUnavailableView("本地讲述准备中", systemImage: "text.alignleft",
                                       description: Text("人物路由、口播改写与 TTS 将通过共享引擎接入。"))
                    .navigationTitle("朗读")
            }
            .tabItem { Label("朗读", systemImage: "text.alignleft") }

            NavigationStack {
                Form {
                    Section {
                        HStack(spacing: 12) {
                            Image("NarrasonMark").resizable().scaledToFit().frame(width: 40, height: 40)
                            VStack(alignment: .leading) {
                                Text("Narrason Local").font(.headline)
                                Text("首轮独立端骨架").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        LabeledContent("执行后端", value: backend.kind == .local ? "本地引擎" : "旧远端占位")
                        Text("当前为离线引擎壳，不连接 Node 服务，也不会生成或播放音频。")
                            .foregroundStyle(.secondary)
                    }
                    Section("引擎状态") {
                        Text(status).accessibilityIdentifier("local-engine-status")
                        Button("检查本地引擎") { probeID = UUID() }
                            .disabled(probeID != nil)
                            .accessibilityIdentifier("local-engine-probe")
                        ForEach(Array(eventLabels.enumerated()), id: \.offset) { _, label in
                            Text(label).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Section("尚未接入") {
                        Text("完整口播 / Qwen TTS / PCM 播放 / 配置 v2 / 安全凭据 / 共享资料库 / 快捷指令与后台生命周期")
                            .foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)
                .navigationTitle("设置")
                .task(id: probeID) {
                    guard let id = probeID else { return }
                    await checkEngine(requestID: id)
                }
            }
            .tabItem { Label("设置", systemImage: "gearshape") }
        }
        .tint(Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255))
    }

    @MainActor
    private func checkEngine(requestID: UUID) async {
        status = "正在检查…"
        eventLabels = []
        // Memory-only fixture; never loads production configuration or credentials.
        let request = NarrationRequestSnapshot(requestID: requestID, libraryID: UUID(), configuration: .init(
            revision: "local-shell-fixture-p1", defaultPersonaID: "fixture",
            personaCandidates: [], textModelID: "unconfigured", speechModelID: "unconfigured",
            routing: .payAsYouGo, credentials: []
        ), input: "本地引擎壳检查。")
        let stream = await backend.events(for: request)
        for await event in stream {
            guard !Task.isCancelled else {
                await backend.cancel(requestID: request.requestID)
                break
            }
            switch event.payload {
            case .accepted: eventLabels.append("accepted · 本地请求已接收")
            case .progress: eventLabels.append("progress · preparing")
            case .error(let failure):
                status = failure.message
                eventLabels.append("error · \(failure.code.rawValue)")
            case .completed: status = "生成已完成"
            case .script, .metadata, .audio: break
            }
        }
        if probeID == requestID { probeID = nil }
    }
}

#Preview { LocalAppView() }
