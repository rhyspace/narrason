import Foundation
import NarrasonLibraryCore
import NarrasonTerminalCore

/// The device outbox is partitioned by library, never by the latest selection.
/// Legacy unassigned outboxes are retained locally and are not guessed into a library.
public struct LibraryRunLogs: Sendable {
    public let context: LibraryContext
    public let deviceID: UUID
    private let outbox: URL
    public init(context: LibraryContext, deviceID: UUID, localRoot: URL? = nil) {
        self.context = context; self.deviceID = deviceID
        outbox = context.localDirectory("RunLogOutbox", base: localRoot)
    }
    public func append(_ record: TerminalConfigurationValue) throws {
        guard UUID(uuidString: record["id"].string) != nil, UUID(uuidString: record["libraryID"].string) == context.id else {
            throw TerminalReaderError("运行记录不属于此资料库，未发布。")
        }
        try LocalConfigurationRepository.rejectCredentials(record)
        try FileManager.default.createDirectory(at: outbox, withIntermediateDirectories: true)
        let file = outbox.appendingPathComponent(record["id"].string + ".json")
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let envelope = TerminalConfigurationValue.object(["schemaVersion": .number(1), "libraryID": .string(context.id.uuidString),
            "deviceID": .string(deviceID.uuidString), "record": record])
        let data = try encoder.encode(envelope)
        if FileManager.default.fileExists(atPath: file.path) {
            guard try Data(contentsOf: file) == data else { throw TerminalReaderError("运行记录 ID 冲突，保留原待发布记录。") }
        } else { try data.write(to: file, options: .atomic) }
        try? flush()
    }
    public func flush() throws {
        try context.withAccess(writing: true) { _ in
            guard let files = try? FileManager.default.contentsOfDirectory(at: outbox, includingPropertiesForKeys: nil) else { return }
            let destination = context.runLogs.appendingPathComponent(deviceID.uuidString)
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            for file in files where file.pathExtension == "json" {
                let data = try Data(contentsOf: file)
                let envelope = try JSONDecoder().decode(TerminalConfigurationValue.self, from: data)
                guard UUID(uuidString: envelope["libraryID"].string) == context.id,
                      UUID(uuidString: envelope["record", "libraryID"].string) == context.id,
                      UUID(uuidString: envelope["record", "id"].string) != nil,
                      envelope["record", "id"].string + ".json" == file.lastPathComponent,
                      envelope["deviceID"].string == deviceID.uuidString else { continue }
                let target = destination.appendingPathComponent(file.lastPathComponent)
                if FileManager.default.fileExists(atPath: target.path) {
                    guard try Data(contentsOf: target) == data else { throw TerminalReaderError("运行记录 ID 冲突，保留本地待发布副本。") }
                } else { try data.write(to: target, options: .atomic) }
                try FileManager.default.removeItem(at: file)
            }
        }
    }
    public func records() throws -> [TerminalConfigurationValue] {
        try context.withAccess(writing: false) { _ in
            guard FileManager.default.fileExists(atPath: context.runLogs.path) else { return [] }
            var records: [String: TerminalConfigurationValue] = [:]
            for device in try FileManager.default.contentsOfDirectory(at: context.runLogs, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) where UUID(uuidString: device.lastPathComponent) != nil {
                let values = try device.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard values.isDirectory == true, values.isSymbolicLink != true else { continue }
                for file in try FileManager.default.contentsOfDirectory(at: device, includingPropertiesForKeys: [.fileSizeKey, .isSymbolicLinkKey]) where file.pathExtension == "json" {
                    let values = try file.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey])
                    guard values.isSymbolicLink != true, (values.fileSize ?? Int.max) < 2_000_000,
                          let raw = try? Data(contentsOf: file), let value = try? JSONDecoder().decode(TerminalConfigurationValue.self, from: raw) else { continue }
                    // Earlier iOS wrote bare records; earlier Mac used envelopes without libraryID.
                    let record = value["record"] == .null ? value : value["record"]
                    if let id = UUID(uuidString: value["libraryID"].string), id != context.id { continue }
                    if let id = UUID(uuidString: record["libraryID"].string), id != context.id { continue }
                    guard UUID(uuidString: record["id"].string) != nil else { continue }
                    records[record["id"].string] = record
                }
            }
            return records.values.sorted { $0["requestedAt"].string > $1["requestedAt"].string }
        }
    }
}
