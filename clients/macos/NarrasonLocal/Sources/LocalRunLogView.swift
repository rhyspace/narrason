import AppKit
import SwiftUI
import NarrasonTerminalCore

@MainActor
final class LocalRunLogSync: ObservableObject {
    static let shared = LocalRunLogSync()
    @Published var records: [TerminalConfigurationValue] = []
    @Published var status = "运行记录暂存本机；请选择 iCloud Drive 中的共享目录。"
    private let bookmarkKey = "NarrasonLocal.runLogs.folder"
    private var refreshing = false
    private let deviceID: String
    init() {
        deviceID = UserDefaults.standard.string(forKey: "NarrasonLocal.runLogs.deviceID") ?? UUID().uuidString
        UserDefaults.standard.set(deviceID, forKey: "NarrasonLocal.runLogs.deviceID")
    }
    static func selfTest() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("run-log-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Shared")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bookmark = try folder.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        let local = root.appendingPathComponent("local.json")
        let firstID = UUID().uuidString, secondID = UUID().uuidString, deviceA = UUID().uuidString, deviceB = UUID().uuidString
        func write(_ id: String) throws {
            let value = TerminalConfigurationValue.array([.object(["id": .string(id), "status": .string("succeeded"), "requestedAt": .string("2026-10-30T00:00:00Z")])])
            try JSONEncoder().encode(value).write(to: local)
        }
        try write(firstID)
        let first = performSync(bookmark: bookmark, deviceID: deviceA, localLog: local)
        guard first.0.count == 1 else { throw TerminalReaderError("首条共享发布失败") }
        let original = try Data(contentsOf: folder.appendingPathComponent("RunLogs/" + deviceA + "/" + firstID + ".json"))
        try write(secondID)
        let second = performSync(bookmark: bookmark, deviceID: deviceB, localLog: local)
        guard second.0.count == 2 else { throw TerminalReaderError("跨设备聚合失败") }
        let repeated = performSync(bookmark: bookmark, deviceID: deviceB, localLog: local)
        guard repeated.0.count == 2, try Data(contentsOf: folder.appendingPathComponent("RunLogs/" + deviceA + "/" + firstID + ".json")) == original else { throw TerminalReaderError("不可变记录或去重失败") }
        print("Shared log publish/read/deduplicate/immutability: OK")
    }

    func chooseFolder() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.canCreateDirectories = true; panel.prompt = "共享运行记录"
        panel.message = "选择 iCloud Drive 中供各客户端共同使用的 Narrason 文件夹，记录会保存在其中的 RunLogs 子目录。"
        panel.directoryURL = TerminalHistoryStore.historyFolderPickerStartDirectory
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { UserDefaults.standard.set(try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil), forKey: bookmarkKey); refresh(); NotificationCenter.default.post(name: .init("NarrasonLocalSharedFolderChanged"), object: nil) }
        catch { status = error.localizedDescription }
    }
    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        let bookmark = UserDefaults.standard.data(forKey: bookmarkKey)
        let id = deviceID
        Task {
            let result = await Task.detached(priority: .utility) { Self.performSync(bookmark: bookmark, deviceID: id) }.value
            records = result.0; status = result.1
            if let refreshed = result.2 { UserDefaults.standard.set(refreshed, forKey: bookmarkKey) }
            refreshing = false
        }
    }
    nonisolated private static func performSync(bookmark: Data?, deviceID: String, localLog: URL? = nil) -> ([TerminalConfigurationValue], String, Data?) {
        let runtime = localLog ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NarrasonLocal/EngineRuntime/request-log.json")
        let local = (try? Data(contentsOf: runtime)).flatMap { try? JSONDecoder().decode(TerminalConfigurationValue.self, from: $0) }?.array ?? []
        var all = Dictionary(uniqueKeysWithValues: local.map { ($0["id"].string, $0) })
        guard let bookmark else { return (local, "运行记录暂存本机；请选择 iCloud Drive 中的共享目录。", nil) }
        var refreshedBookmark: Data?
        do {
            var stale = false
            let folder = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale)
            let access = folder.startAccessingSecurityScopedResource(); defer { if access { folder.stopAccessingSecurityScopedResource() } }
            if stale { refreshedBookmark = try folder.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) }
            let root = folder.appendingPathComponent("RunLogs")
            let own = root.appendingPathComponent(deviceID)
            try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
            for record in local where ["succeeded", "failed", "cancelled"].contains(record["status"].string) {
                guard UUID(uuidString: record["id"].string) != nil else { continue }
                let url = own.appendingPathComponent(record["id"].string + ".json")
                if FileManager.default.fileExists(atPath: url.path) { continue }
                let envelope = TerminalConfigurationValue.object(["schemaVersion": .number(1), "deviceID": .string(deviceID), "record": record])
                let data = try JSONEncoder().encode(envelope)
                var coordinationError: NSError?, writeError: Error?
                NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { destination in
                    do { try data.write(to: destination, options: .atomic) } catch { writeError = error }
                }
                if let error = coordinationError { throw error }; if let error = writeError { throw error }
            }
            let devices = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])
            for device in devices where UUID(uuidString: device.lastPathComponent) != nil {
                for url in (try? FileManager.default.contentsOfDirectory(at: device, includingPropertiesForKeys: [.fileSizeKey])) ?? [] where url.pathExtension == "json" {
                    try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                    var coordinationError: NSError?
                    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { source in
                        guard let size = try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 2_000_000,
                              let data = try? Data(contentsOf: source), let envelope = try? JSONDecoder().decode(TerminalConfigurationValue.self, from: data), envelope["schemaVersion"].number == 1 else { return }
                        let record = envelope["record"]
                        guard UUID(uuidString: record["id"].string) != nil else { return }
                        all[record["id"].string] = record
                    }
                }
            }
            let records = all.values.sorted { $0["requestedAt"].string > $1["requestedAt"].string }
            return (records, "共享目录：\(folder.lastPathComponent)/RunLogs · 已发布并读取 \(records.count) 条记录。iCloud 上传与其他设备下载由系统完成。", refreshedBookmark)
        } catch { return (local, "共享目录暂不可用，记录保留本机：" + error.localizedDescription, nil) }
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
            HStack { Text("运行记录").font(.headline); Spacer(); Button("选择 iCloud 共享目录…", action: store.chooseFolder); Button("刷新", action: store.refresh) }
            Text(store.status).font(.caption).foregroundStyle(.secondary)
            Text("每请求一条记录；不保存原文、口播全文或密钥。目录格式为 RunLogs/设备UUID/请求UUID.json，各端可独立发布与读取，不覆盖其他设备记录。")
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
