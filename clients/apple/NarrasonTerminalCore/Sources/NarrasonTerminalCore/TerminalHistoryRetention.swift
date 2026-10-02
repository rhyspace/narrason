import Foundation

public struct TerminalHistoryRetentionPolicy: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable {
        case all, count, days
        public var title: String {
            switch self {
            case .all: "全部保留"
            case .count: "按条数"
            case .days: "按时间"
            }
        }
    }
    public var mode: Mode
    public var value: Int
    public var schemaVersion: Int = 1
    public static let unlimited = Self(mode: .all, value: 0)

    public init(mode: Mode, value: Int) { self.mode = mode; self.value = value }

    public func validate() throws {
        guard schemaVersion == 1 else { throw NarrasonTerminalError.service("播客库保留策略版本较新，请更新 App 后重试。") }
        guard mode == .all || (1...1_000_000).contains(value) else {
            throw NarrasonTerminalError.service("保留条数或天数必须为 1 到 1,000,000 的整数。")
        }
    }

    public func removals(from entries: [TerminalHistoryEntry], now: Date = Date(), protecting ids: Set<UUID> = []) -> [TerminalHistoryEntry] {
        // Invalid values never result in a destructive plan.
        guard (try? validate()) != nil else { return [] }
        let sorted = entries.sorted {
            $0.createdAt == $1.createdAt ? $0.id.uuidString < $1.id.uuidString : $0.createdAt > $1.createdAt
        }
        let candidates: [TerminalHistoryEntry]
        switch mode {
        case .all: candidates = []
        case .count: candidates = Array(sorted.dropFirst(value))
        case .days: candidates = sorted.filter { $0.createdAt < now.addingTimeInterval(-Double(value) * 86_400) }
        }
        return candidates.filter { !ids.contains($0.id) }
    }
}

public struct TerminalHistoryLibraryStatistics: Sendable {
    public let count: Int
    public let durationSeconds: Double
    public let unknownDurationCount: Int
    /// Logical size of completed packages, including cloud-only audio.
    public let totalBytes: Int64
    /// Allocated file bytes on this device; cloud placeholders can be smaller.
    public let allocatedBytes: Int64

    public var durationLabel: String {
        let seconds = Int(durationSeconds.rounded(.down))
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let remainder = seconds % 60
        return hours > 0 ? "\(hours) 小时 \(minutes) 分 \(remainder) 秒" : "\(minutes) 分 \(remainder) 秒"
    }
    public var sizeLabel: String { ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file) }
    public var allocatedSizeLabel: String { ByteCountFormatter.string(fromByteCount: allocatedBytes, countStyle: .file) }
}

public struct TerminalHistoryLibrarySnapshot: Sendable {
    public let policy: TerminalHistoryRetentionPolicy
    public let statistics: TerminalHistoryLibraryStatistics
    public let entries: [TerminalHistoryEntry]
}
