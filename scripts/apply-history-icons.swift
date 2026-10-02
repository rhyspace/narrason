import Foundation
import CryptoKit

// Explicit, one-time metadata repair. Never modifies audio, script, or original.
let arguments = CommandLine.arguments
guard arguments.count == 3 else { fatalError("Usage: swift apply-history-icons.swift <library> <plan-directory>") }
let library = URL(fileURLWithPath: arguments[1]).standardizedFileURL
let output = URL(fileURLWithPath: arguments[2]).standardizedFileURL
let plan = try JSONSerialization.jsonObject(with: Data(contentsOf: output.appendingPathComponent("plan.json"))) as! [[String: Any]]
let backup = output.appendingPathComponent("metadata-backup", isDirectory: true)
try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
var changed = 0, skipped = 0
for item in plan where item["status"] as? String == "ready" {
    guard let id = item["id"] as? String, UUID(uuidString: id) != nil,
          let icon = item["iconName"] as? String,
          let expected = item["originalHash"] as? String else { skipped += 1; continue }
    let target = library.appendingPathComponent(id).appendingPathComponent("record.json")
    guard target.path == item["path"] as? String else { skipped += 1; continue }
    var coordinationError: NSError?
    var operationError: Error?
    let coordinator = NSFileCoordinator(filePresenter: nil)
    coordinator.coordinate(writingItemAt: target, options: .forReplacing, error: &coordinationError) { url in
        do {
            let data = try Data(contentsOf: url)
            let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard hash == expected else { skipped += 1; return }
            var record = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            if record["iconName"] as? String == icon { skipped += 1; return }
            let backupFile = backup.appendingPathComponent("\(id)-record.json")
            if FileManager.default.fileExists(atPath: backupFile.path) {
                guard try Data(contentsOf: backupFile) == data else { skipped += 1; return }
            } else { try data.write(to: backupFile, options: .atomic) }
            record["iconName"] = icon
            let replacement = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
            try replacement.write(to: url, options: .atomic)
            changed += 1
        } catch { operationError = error }
    }
    if coordinationError != nil || operationError != nil { skipped += 1; print("write failed: \(id)") }
}
print("Updated \(changed); unchanged/skipped \(skipped). Backups: \(backup.path)")
