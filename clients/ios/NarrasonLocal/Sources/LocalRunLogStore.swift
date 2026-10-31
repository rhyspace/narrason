import Foundation
import NarrasonTerminalCore
import NarrasonLocalSettings

/// iOS publishes diagnostics but has no developer UI. Failed cloud writes remain
/// in its own outbox for retry; other clients' immutable records are never edited.
actor LocalRunLogStore {
    static let shared = LocalRunLogStore()
    private let directory: URL
    private let deviceID: String
    init() {
        directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NarrasonLocal/RunLogOutbox")
        let defaults = UserDefaults.standard
        deviceID = defaults.string(forKey: "NarrasonLocal.runLogs.deviceID") ?? UUID().uuidString
        defaults.set(deviceID, forKey: "NarrasonLocal.runLogs.deviceID")
    }
    func append(_ value: TerminalConfigurationValue) {
        guard UUID(uuidString: value["id"].string) != nil else { return }
        do {
            try LocalConfigurationRepository.rejectCredentials(value)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: directory.appendingPathComponent(value["id"].string + ".json"), options: .atomic)
            flush()
        } catch { /* Retain playback outcome even when diagnostics cannot be saved. */ }
    }
    func flush() {
        guard let root = try? LocalSharedFolder.selected(), let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        let granted = root.startAccessingSecurityScopedResource()
        defer { if granted { root.stopAccessingSecurityScopedResource() } }
        do {
            let destination = root.appendingPathComponent("RunLogs/" + deviceID)
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            for file in files where file.pathExtension == "json" {
                guard UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil else { continue }
                let data = try Data(contentsOf: file)
                let target = destination.appendingPathComponent(file.lastPathComponent)
                var error: NSError?
                var saved = false
                NSFileCoordinator().coordinate(writingItemAt: target, options: .forReplacing, error: &error) { url in
                    do {
                        if FileManager.default.fileExists(atPath: url.path) {
                            guard try Data(contentsOf: url) == data else { return }
                        } else { try data.write(to: url, options: .atomic) }
                        saved = true
                    } catch { saved = false }
                }
                if saved, error == nil { try? FileManager.default.removeItem(at: file) }
            }
        } catch { /* Offline/outbox retry on next foreground/config refresh. */ }
    }
}
