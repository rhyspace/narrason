import Foundation

/// Read-only comparison for the explicit one-time legacy import. The package
/// UUID comes from record.json; filenames and creation dates are not identities.
public struct LibraryRecordingComparison: Codable, Sendable {
    public let identical: [UUID]
    public let missing: [UUID]
    public let conflicting: [UUID]
    public static func compare(source: URL, sourceInventory: LibraryInventory,
                               destination: URL, destinationInventory: LibraryInventory) throws -> Self {
        func packages(_ root: URL, _ inventory: LibraryInventory) throws -> [UUID: [String: String]] {
            struct ID: Decodable { let id: UUID }
            var result: [UUID: [String: String]] = [:]
            for file in inventory.files where (file.path.hasPrefix("History/") || file.path.hasPrefix("Favorites/")) && file.path.hasSuffix("/record.json") {
                let id = try JSONDecoder().decode(ID.self, from: Data(contentsOf: root.appendingPathComponent(file.path))).id
                let prefix = String(file.path.dropLast("record.json".count))
                let hashes = Dictionary(uniqueKeysWithValues: inventory.files.filter { $0.path.hasPrefix(prefix) }.map { (String($0.path.dropFirst(prefix.count)), $0.sha256) })
                guard hashes["audio.pcm"] != nil, hashes["script.txt"] != nil else { throw LibraryError("旧录音包不完整，未自动导入。") }
                if let previous = result[id], previous != hashes { throw LibraryError("同一来源库存在录音 ID 冲突，未自动导入。") }
                result[id] = hashes
            }
            return result
        }
        let incoming = try packages(source, sourceInventory), existing = try packages(destination, destinationInventory)
        var identical: [UUID] = [], missing: [UUID] = [], conflicting: [UUID] = []
        for id in incoming.keys.sorted(by: { $0.uuidString < $1.uuidString }) {
            if let current = existing[id] {
                if current == incoming[id] { identical.append(id) } else { conflicting.append(id) }
            } else { missing.append(id) }
        }
        return Self(identical: identical, missing: missing, conflicting: conflicting)
    }
}
