import Foundation
import NarrasonLibraryCore
import NarrasonLocalSettings
import NarrasonTerminalCore

/// Runs inside the signed application so old sandbox bookmarks retain their
/// owning identity. Audit is read-only; adopt adds only identity/recovery metadata.
@MainActor enum LibraryCheck {
    static func run(adopt: Bool, download: Bool = false) async -> Int32 {
        do {
            let defaults = UserDefaults.standard
            if let failure = defaults.dictionary(forKey: "Narrason.listenLater.lastFailure") {
                let data = try JSONSerialization.data(withJSONObject: failure, options: [.sortedKeys])
                print("ListenLaterFailure: " + String(decoding: data, as: UTF8.self))
            }
            let roots = try LibrarySelection.legacyRoots(defaults: defaults)
            var rows: [[String: Any]] = []
            for root in roots {
                let scope = root.startAccessingSecurityScopedResource()
                defer { if scope { root.stopAccessingSecurityScopedResource() } }
                var row = try metadata(root, requestDownloads: download)
                row["folder"] = root.lastPathComponent
                row["baseConfiguration"] = FileManager.default.fileExists(atPath: root.appendingPathComponent("Config/local-v1/HEAD.json").path)
                do {
                    let inventory = try LibraryInventory.scan(root: root); row["hashedFiles"] = inventory.files.count; row["bytes"] = inventory.totalBytes
                    let local = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Narrason")
                    let comparison = try LibraryRecordingComparison.compare(source: local, sourceInventory: LibraryInventory.scan(root: local), destination: root, destinationInventory: inventory)
                    row["legacyLocalComparison"] = ["identical": comparison.identical.count, "missing": comparison.missing.map(\.uuidString), "conflicting": comparison.conflicting.map(\.uuidString)]
                }
                catch { row["inventoryStatus"] = error.localizedDescription }
                let settings = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NarrasonLocal/Settings/configuration.json")
                if let data = try? Data(contentsOf: settings), let local = try? TerminalReaderConfiguration(responseData: data),
                   let shared = try? SharedConfigurationStore(root: root).readConfiguration() {
                    row["legacyGlobalDifferences"] = ["engine", "provider", "oralization", "output", "chunking", "server"].filter { local.value[$0] != shared.value[$0] }
                }
                if let context = try? LibraryContext(root: root) { row["libraryID"] = context.id.uuidString }
                rows.append(row)
            }
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            var output: [String: Any] = ["legacyLocal": try metadata(support.appendingPathComponent("Narrason"), requestDownloads: false), "legacyRoots": rows, "action": adopt ? "adopt" : download ? "download" : "audit"]
            if let current = try? LibrarySelection.current() { output["selectedLibraryID"] = current.id.uuidString }
            if adopt {
                let root = try LibrarySelection.legacyRoot()
                let scope = root.startAccessingSecurityScopedResource()
                defer { if scope { root.stopAccessingSecurityScopedResource() } }
                let inventory = try LibraryInventory.scan(root: root)
                let reports = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Narrason/LibraryMigrations")
                let local = support.appendingPathComponent("Narrason")
                let comparison = try LibraryRecordingComparison.compare(source: local, sourceInventory: LibraryInventory.scan(root: local), destination: root, destinationInventory: inventory)
                guard comparison.conflicting.isEmpty else { throw LibraryError("旧本地录音与共享录音存在 ID 冲突，未启用或导入。") }
                let legacyBackup = reports.appendingPathComponent("legacy-local-" + UUID().uuidString)
                try FileManager.default.createDirectory(at: legacyBackup, withIntermediateDirectories: true)
                let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
                let localInventory = try LibraryInventory.scan(root: local)
                try encoder.encode(localInventory).write(to: legacyBackup.appendingPathComponent("inventory.json"), options: .atomic)
                try encoder.encode(comparison).write(to: legacyBackup.appendingPathComponent("import-plan.json"), options: .atomic)
                for name in ["Config", "Avatars", "History", "Favorites", "RunLogs", "VoiceOperations"] {
                    let source = local.appendingPathComponent(name)
                    if FileManager.default.fileExists(atPath: source.path) { try FileManager.default.copyItem(at: source, to: legacyBackup.appendingPathComponent(name)) }
                }
                guard try LibraryInventory.scan(root: legacyBackup) == localInventory else { throw LibraryError("旧本地资料备份校验失败，未启用。") }
                let context = try LibraryAdoption.adopt(root: root, inventory: inventory, reportDirectory: reports)
                let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NarrasonLocal/Settings")
                try await LocalConfigurationRepository(directory: directory, sharedReaders: true).bootstrapLegacy(into: context)
                let configuration = try SharedConfigurationStore(context: context).readConfiguration()
                let after = try LibraryInventory.scan(root: root)
                let originalPaths = Set(inventory.files.map(\.path))
                guard inventory.files == after.files.filter({ originalPaths.contains($0.path) }) else { throw LibraryError("启用后资料发生变化，请核对迁移清单。") }
                // Explicit legacy adoption only; ordinary library selection never imports.
                if !comparison.missing.isEmpty { try TerminalHistoryStore(context: context).importLocalHistory() }
                let finalInventory = try LibraryInventory.scan(root: root)
                let finalComparison = try LibraryRecordingComparison.compare(source: local, sourceInventory: localInventory, destination: root, destinationInventory: finalInventory)
                guard finalComparison.missing.isEmpty, finalComparison.conflicting.isEmpty else { throw LibraryError("导入后对账不一致，旧资料已保留。") }
                try LibrarySelection.select(context)
                output["finalRecordings"] = finalInventory.files.filter { $0.path.hasSuffix("/record.json") }.count
                output["finalFiles"] = finalInventory.files.count
                output["legacyLocalBackup"] = legacyBackup.path
                output["legacyLocalIdentical"] = comparison.identical.count
                output["legacyLocalImported"] = comparison.missing.count
                output["selectedLibraryID"] = context.id.uuidString
                output["executionRevision"] = configuration.revision
                output["existingPayloadUnchanged"] = true
                output["recoveryReports"] = reports.path
            }
            let data = try JSONSerialization.data(withJSONObject: output, options: [.prettyPrinted, .sortedKeys])
            print(String(decoding: data, as: UTF8.self)); return 0
        } catch { print("Library check: " + error.localizedDescription); return 1 }
    }
    private static func metadata(_ root: URL, requestDownloads: Bool) throws -> [String: Any] {
        var files = 0, recordings = 0, downloadRequests = 0, bytes = 0
        for name in ["Config", "Avatars", "History", "Favorites", "RunLogs", "VoiceOperations"] {
            let folder = root.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: folder.path) else { continue }
            guard let iterator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .fileSizeKey], options: [], errorHandler: { _, _ in false }) else { throw LibraryError("无法读取资料库目录。") }
            for case let file as URL in iterator {
                let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey, .fileSizeKey])
                guard values.isRegularFile == true else { continue }
                files += 1; bytes += values.fileSize ?? 0
                if file.lastPathComponent == "record.json" { recordings += 1 }
                if values.isUbiquitousItem == true, values.ubiquitousItemDownloadingStatus != .current {
                    downloadRequests += 1
                    if requestDownloads { try FileManager.default.startDownloadingUbiquitousItem(at: file) }
                }
            }
        }
        return ["files": files, "recordings": recordings, "logicalBytes": bytes, "notCurrentFiles": downloadRequests]
    }

}
