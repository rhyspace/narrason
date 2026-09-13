import Foundation

public struct TerminalHistoryEntry: Codable, Identifiable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let title: String
    public let script: String
    public let sampleRate: Int
    public let voice: String
    public let speed: Double
    public let compression: Double
    public let inputChars: Int
    public let statistics: TerminalTextStatistics?
}

/// Completed recordings only. Original clipboard contents are never persisted.
public struct TerminalHistoryStore: Sendable {
    public let directory: URL
    public init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Narrason/History", isDirectory: true)
    }
    public func entries() throws -> [TerminalHistoryEntry] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { !$0.lastPathComponent.hasPrefix(".") }
            .compactMap { try? decoder.decode(TerminalHistoryEntry.self, from: Data(contentsOf: $0.appendingPathComponent("record.json"))) }
            .sorted { $0.createdAt > $1.createdAt }
    }
    public func wavData(for entry: TerminalHistoryEntry) throws -> Data {
        let pcm = try Data(contentsOf: directory.appendingPathComponent(entry.id.uuidString.lowercased()).appendingPathComponent("audio.pcm"))
        guard !pcm.isEmpty, pcm.count % 2 == 0 else { throw NarrasonTerminalError.service("历史音频不完整。") }
        var model = try PCMStreamModel(sampleRate: entry.sampleRate)
        _ = model.append(pcm)
        return model.wavData()
    }
}

final class TerminalHistoryRecording {
    let id = UUID()
    let store: TerminalHistoryStore
    let staging: URL
    var handle: FileHandle?
    var sampleRate = 0
    var byteCount = 0
    var script = ""
    var title = ""
    var failure: String?

    init(store: TerminalHistoryStore = TerminalHistoryStore()) {
        self.store = store
        staging = store.directory.appendingPathComponent(".pending-" + id.uuidString.lowercased())
        do {
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            let url = staging.appendingPathComponent("audio.pcm")
            try Data().write(to: url)
            handle = try FileHandle(forWritingTo: url)
        } catch { failure = error.localizedDescription }
    }
    deinit {
        try? handle?.close()
        try? FileManager.default.removeItem(at: staging)
    }
    func append(_ data: Data) {
        guard failure == nil else { return }
        do { try handle?.write(contentsOf: data); byteCount += data.count }
        catch { failure = error.localizedDescription }
    }
    func finish(request: TerminalSpeechRequest, statistics: TerminalTextStatistics?) -> String? {
        do {
            if let failure { return failure }
            guard sampleRate > 0, byteCount > 0, byteCount % 2 == 0 else { return "收到的音频不完整" }
            try handle?.close(); handle = nil
            let entry = TerminalHistoryEntry(id: id, createdAt: Date(), title: title.isEmpty ? String(script.prefix(36)) : title,
                script: script, sampleRate: sampleRate, voice: request.voice, speed: request.speed,
                compression: request.oralizationRatio, inputChars: request.input.count, statistics: statistics)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(entry).write(to: staging.appendingPathComponent("record.json"), options: .atomic)
            try script.write(to: staging.appendingPathComponent("script.txt"), atomically: true, encoding: .utf8)
            try FileManager.default.moveItem(at: staging, to: store.directory.appendingPathComponent(id.uuidString.lowercased()))
            return nil
        } catch { return error.localizedDescription }
    }
}
