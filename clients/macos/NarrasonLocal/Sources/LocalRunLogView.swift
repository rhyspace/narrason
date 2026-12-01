import AppKit
import NarrasonLibraryCore
import NarrasonLocalSettings
import SwiftUI
import NarrasonTerminalCore

@MainActor
final class LocalRunLogSync: ObservableObject {
    static let shared = LocalRunLogSync()
    @Published var records: [TerminalConfigurationValue] = []
    @Published var status = "尚未启用统一资料库。"
    private var refreshing = false
    private var displayedLibraryID: UUID?
    private let deviceID: UUID
    init() {
        deviceID = UserDefaults.standard.string(forKey: "NarrasonLocal.runLogs.deviceID").flatMap(UUID.init(uuidString:)) ?? UUID()
        UserDefaults.standard.set(deviceID.uuidString, forKey: "NarrasonLocal.runLogs.deviceID")
    }
    static func selfTest() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = root.appendingPathComponent("Library")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        let context = try LibraryAdoption.adopt(root: library, inventory: LibraryInventory.scan(root: library), reportDirectory: root.appendingPathComponent("Reports"))
        let store = LibraryRunLogs(context: context, deviceID: UUID(), localRoot: root.appendingPathComponent("Cache"))
        let record: TerminalConfigurationValue = .object(["id": .string(UUID().uuidString), "libraryID": .string(context.id.uuidString), "status": .string("succeeded")])
        try store.append(record)
        guard try store.records() == [record] else { throw LibraryError("运行记录往返验证失败。") }
        var foreign = record; foreign["libraryID"] = .string(UUID().uuidString)
        do { try store.append(foreign) } catch { print("Shared log self-test passed: round trip and foreign-library rejection."); return }
        throw LibraryError("错误接收了另一资料库的运行记录。")
    }
    func refresh() {
        let selectedID = LibrarySelection.selectedID
        if displayedLibraryID != selectedID { records = []; status = "正在读取当前资料库…"; displayedLibraryID = selectedID }
        guard !refreshing else { return }
        refreshing = true
        Task {
            defer { refreshing = false; if selectedID != LibrarySelection.selectedID { refresh() } }
            do {
                let context = try LibrarySelection.current()
                let id = deviceID
                let rows = try await Task.detached(priority: .utility) {
                    let store = LibraryRunLogs(context: context, deviceID: id)
                    try? store.flush()
                    return try store.records()
                }.value
                guard selectedID == LibrarySelection.selectedID else { return }
                records = rows; status = "当前资料库：" + context.root.lastPathComponent + " · " + context.id.uuidString.prefix(8) + " · \(rows.count) 条运行记录"
            } catch { if selectedID == LibrarySelection.selectedID { records = []; status = error.localizedDescription } }
        }
    }
}

struct LocalRunLogView: View {
    @ObservedObject private var store = LocalRunLogSync.shared
    @State private var filter = "all"
    @State private var modelFilter = "all"
    @State private var selected: String?
    private var rows: [TerminalConfigurationValue] { store.records.filter { (filter == "all" || $0["status"].string == filter) && (modelFilter == "all" || $0["result", "providerModel"].string == modelFilter) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text("运行记录").font(.headline); Spacer(); Button("刷新", action: store.refresh) }
            Text(store.status).font(.caption).foregroundStyle(.secondary)
            Text("每请求一条记录；仅显示当前资料库。未发布记录按资料库隔离保存在设备上，不保存正文或密钥。")
                .font(.caption).foregroundStyle(.secondary)
            Text("共 \(store.records.count) 条 · 成功 \(store.records.filter { $0["status"].string == "succeeded" }.count) · 失败 \(store.records.filter { $0["status"].string == "failed" }.count)")
            HStack {
                Picker("状态", selection: $filter) { Text("全部").tag("all"); Text("成功").tag("succeeded"); Text("失败").tag("failed"); Text("已取消").tag("cancelled"); Text("执行中").tag("running") }
                Picker("模型", selection: $modelFilter) { Text("全部").tag("all"); Text("3.1 Flash").tag("qwen-audio-3.1-tts-flash"); Text("3.0 Flash").tag("qwen-audio-3.0-tts-flash"); Text("3.0 Plus").tag("qwen-audio-3.0-tts-plus") }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, record in
                Button { selected = record["id"].string } label: {
                    HStack {
                        VStack(alignment: .leading) { Text(record["requestedAt"].string); Text(record["request", "personaName"].string + " · " + record["source"].string).font(.caption) }
                        Spacer()
                        Text(record["status"].string)
                        Text("\(record["request", "inputChars"].number.map { String(Int($0)) } ?? "—") → \(record["result", "textStats", "oralizedChars"].number.map { String(Int($0)) } ?? "—") 字")
                        Text(record["result", "providerModel"].string).font(.caption)
                    }.padding(8).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if selected == record["id"].string {
                    Text(details(record)).font(.system(.caption, design: .monospaced)).textSelection(.enabled).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                }
                Divider()
            }
            if rows.isEmpty { Text("暂无匹配记录。启用此版本后的请求会生成运行记录；历史音频不补造性能数据。").foregroundStyle(.secondary) }
        }.task {
            store.refresh()
            while !Task.isCancelled { do { try await Task.sleep(for: .seconds(10)) } catch { return }; store.refresh() }
        }
    }
    private func details(_ record: TerminalConfigurationValue) -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(record)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}
