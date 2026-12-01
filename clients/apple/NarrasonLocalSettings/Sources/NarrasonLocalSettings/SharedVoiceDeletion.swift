import Foundation
import NarrasonTerminalCore

extension SharedReaderStore {
    static func voiceIDs(_ config: TerminalReaderConfiguration) -> Set<String> {
        Set(config.readers.flatMap { reader in
            reader.value["voice", "identities"].array.flatMap { sound -> [String] in
                ["flash31VoiceId", "flashVoiceId", "plusVoiceId"].map { sound[$0].string } +
                ["flash31Voices", "flashVoices", "plusVoices"].flatMap { key in sound[key].array.map { $0["voiceId"].string } }
            }
        }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
    }
    static func deletionSummary(_ catalog: TerminalConfigurationValue) -> TerminalCloudVoiceDeletion {
        let count = catalog["voiceDeletions"].array.filter { $0["state"].string != "deleted" }.count
        return .init(pendingCount: count, message: count == 0 ? "" : "配置已保存，但还有 \(count) 个百炼音色尚未删除，请重试云端删除。")
    }
    // A lease prevents two local processes from sending the same operation at once.
    // Tombstones in the same catalog transaction prevent stale editors resurrecting IDs.
    func claimDeletion(now: Date = Date(), excluding: Set<String> = []) throws -> (id: String, lease: String)? {
        try mutateDeletion { catalog in
            let refs = Self.voiceIDs(TerminalReaderConfiguration(value: .object(["personas":catalog["personas"]])))
            var entries = catalog["voiceDeletions"].array
            guard let index = entries.firstIndex(where: {
                $0["state"].string != "deleted" && !excluding.contains($0["voiceId"].string) && !refs.contains($0["voiceId"].string) &&
                ($0["leaseUntil"].number ?? 0) <= now.timeIntervalSince1970
            }) else { return nil }
            let lease = UUID().uuidString
            entries[index]["lease"] = .string(lease)
            entries[index]["leaseUntil"] = .number(now.timeIntervalSince1970 + 120)
            entries[index]["attempts"] = .number((entries[index]["attempts"].number ?? 0) + 1)
            catalog["voiceDeletions"] = .array(entries)
            return (entries[index]["voiceId"].string, lease)
        }
    }
    func finishDeletion(id: String, lease: String, succeeded: Bool) throws {
        try mutateDeletion { catalog in
            var entries = catalog["voiceDeletions"].array
            guard let index = entries.firstIndex(where: { $0["voiceId"].string == id && $0["lease"].string == lease }) else { return }
            entries[index]["state"] = .string(succeeded ? "deleted" : "pending")
            entries[index]["lease"] = .null
            entries[index]["leaseUntil"] = .number(0)
            // Never persist upstream error text: it may contain credentials or audio URLs.
            entries[index]["error"] = succeeded ? .null : .string("云端删除未确认，请重试。")
            catalog["voiceDeletions"] = .array(entries)
        }
    }
    private func mutateDeletion<T>(_ change: (inout TerminalConfigurationValue) throws -> T) throws -> T {
        let access = root.startAccessingSecurityScopedResource()
        defer { if access { root.stopAccessingSecurityScopedResource() } }
        return try coordinated {
            var catalog = try JSONDecoder().decode(TerminalConfigurationValue.self, from: Data(contentsOf: file))
            let result = try change(&catalog)
            catalog["revision"] = .string(UUID().uuidString)
            try persist(catalog)
            return result
        }
    }
}

enum CloudVoiceDeletionResponse {
    static func succeeded(status: Int, data: Data) -> Bool {
        guard let value = try? JSONDecoder().decode(TerminalConfigurationValue.self, from: data) else { return false }
        let code = value["code"].string
        if (200..<300).contains(status), code.isEmpty, value["output"] != .null { return true }
        guard status == 400 || status == 404 else { return false }
        if ["VoiceNotFound", "InvalidParameter.VoiceNotFound", "ResourceNotFound.Voice"].contains(code) { return true }
        let message = value["message"].string
        return message.range(of: "(?:voice(?:_id| id)?|音色).{0,100}(?:does not exist|not found|不存在)", options: [.regularExpression, .caseInsensitive]) != nil
    }
}
