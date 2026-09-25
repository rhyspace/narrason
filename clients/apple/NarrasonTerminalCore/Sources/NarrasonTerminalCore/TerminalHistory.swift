import Foundation

public struct TerminalHistoryEntry: Codable, Identifiable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let title: String
    /// Lucide icon name selected from the completed article; absent on older recordings.
    public let iconName: String?
    public let script: String
    /// `nil` is retained for recordings created before original text was saved.
    public let originalText: String?
    public let sampleRate: Int
    /// Duration of the completed mono Int16 PCM recording, in seconds.
    public let durationSeconds: Double?
    public let voice: String
    public let speed: Double
    public let compression: Double
    public let inputChars: Int
    public let statistics: TerminalTextStatistics?
}

/// Completed recordings only. Each package can include its source text so a
/// listener can compare it with the generated oralization script later.
public struct TerminalHistoryStore: Sendable {
    /// The one Documents container shared by the iPhone, iPad, and macOS app.
    /// This identifier must also be present in both app targets' iCloud capability.
    public static let iCloudContainerIdentifier = "iCloud.com.caoyunyu.narrason"

    public enum Location: Sendable, Equatable {
        case iCloud
        case localFallback
        case custom
    }

    public let directory: URL
    public let location: Location

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
            location = .custom
        } else if let container = FileManager.default.url(forUbiquityContainerIdentifier: Self.iCloudContainerIdentifier) {
            self.directory = container
                .appendingPathComponent("Documents", isDirectory: true)
                .appendingPathComponent("Narrason/History/v1", isDirectory: true)
            location = .iCloud
        } else {
            self.directory = Self.localHistoryDirectory
            location = .localFallback
        }
    }

    private static var localHistoryDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Narrason/History", isDirectory: true)
    }

    fileprivate var stagingDirectory: URL {
        if location == .custom {
            return directory.appendingPathComponent(".staging", isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Narrason/History-Staging", isDirectory: true)
    }

    public func entries() throws -> [TerminalHistoryEntry] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try coordinateReading(directory) { root in
            try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
                .filter { !$0.lastPathComponent.hasPrefix(".") }
                // record.json is deliberately the last published file. A package
                // which did not finish syncing therefore never becomes visible.
                .compactMap { package in
                    guard let record = try? decoder.decode(TerminalHistoryEntry.self, from: Data(contentsOf: package.appendingPathComponent("record.json"))) else {
                        return nil
                    }
                    let originalText = try? String(contentsOf: package.appendingPathComponent("original.txt"), encoding: .utf8)
                    let audioSize = try? package.appendingPathComponent("audio.pcm")
                        .resourceValues(forKeys: [.fileSizeKey]).fileSize
                    let durationSeconds = record.durationSeconds ?? audioSize.flatMap { size in
                        record.sampleRate > 0 && size > 0 ? Double(size) / Double(record.sampleRate * 2) : nil
                    }
                    return TerminalHistoryEntry(
                        id: record.id,
                        createdAt: record.createdAt,
                        title: record.title,
                        iconName: record.iconName,
                        script: record.script,
                        originalText: originalText,
                        sampleRate: record.sampleRate,
                        durationSeconds: durationSeconds,
                        voice: record.voice,
                        speed: record.speed,
                        compression: record.compression,
                        inputChars: record.inputChars,
                        statistics: record.statistics
                    )
                }
                .sorted { $0.createdAt > $1.createdAt }
        }
    }

    public func wavData(for entry: TerminalHistoryEntry) throws -> Data {
        let audioURL = directory.appendingPathComponent(entry.id.uuidString.lowercased()).appendingPathComponent("audio.pcm")
        try requestDownloadIfNeeded(audioURL)
        let pcm = try coordinateReading(audioURL) { try Data(contentsOf: $0) }
        guard !pcm.isEmpty, pcm.count % 2 == 0 else { throw NarrasonTerminalError.service("历史音频不完整。") }
        var model = try PCMStreamModel(sampleRate: entry.sampleRate)
        _ = model.append(pcm)
        return model.wavData()
    }

    /// Removes exactly one completed recording package. The caller is expected
    /// to stop playback first when this is the currently loaded recording.
    public func delete(_ entry: TerminalHistoryEntry) throws {
        let fileManager = FileManager.default
        try coordinateWriting(directory) { root in
            let package = root.appendingPathComponent(entry.id.uuidString.lowercased(), isDirectory: true)
            guard fileManager.fileExists(atPath: package.path) else {
                throw NarrasonTerminalError.service("这条历史记录已不存在。")
            }
            try fileManager.removeItem(at: package)
        }
    }

    fileprivate func publish(staging: URL, id: UUID) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try coordinateWriting(directory) { root in
            let destination = root.appendingPathComponent(id.uuidString.lowercased(), isDirectory: true)
            guard !fileManager.fileExists(atPath: destination.path) else {
                throw NarrasonTerminalError.service("历史记录标识重复。")
            }
            try fileManager.createDirectory(at: destination, withIntermediateDirectories: false)
            try fileManager.copyItem(at: staging.appendingPathComponent("audio.pcm"), to: destination.appendingPathComponent("audio.pcm"))
            try fileManager.copyItem(at: staging.appendingPathComponent("script.txt"), to: destination.appendingPathComponent("script.txt"))
            try fileManager.copyItem(at: staging.appendingPathComponent("original.txt"), to: destination.appendingPathComponent("original.txt"))
            // Commit marker: this is intentionally copied last.
            try fileManager.copyItem(at: staging.appendingPathComponent("record.json"), to: destination.appendingPathComponent("record.json"))
        }
        try fileManager.removeItem(at: staging)
    }

    private func requestDownloadIfNeeded(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        if values.isUbiquitousItem == true,
           values.ubiquitousItemDownloadingStatus != URLUbiquitousItemDownloadingStatus.current {
            try FileManager.default.startDownloadingUbiquitousItem(at: url)
        }
    }

    private func coordinateReading<Value>(_ url: URL, _ operation: (URL) throws -> Value) throws -> Value {
        guard location == .iCloud else { return try operation(url) }
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var result: Result<Value, Error>?
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
            result = Result { try operation(coordinatedURL) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw NarrasonTerminalError.service("无法读取历史记录。") }
        return try result.get()
    }

    private func coordinateWriting<Value>(_ url: URL, _ operation: (URL) throws -> Value) throws -> Value {
        guard location == .iCloud else { return try operation(url) }
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var result: Result<Value, Error>?
        coordinator.coordinate(writingItemAt: url, options: [], error: &coordinationError) { coordinatedURL in
            result = Result { try operation(coordinatedURL) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw NarrasonTerminalError.service("无法保存历史记录。") }
        return try result.get()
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
        staging = store.stagingDirectory.appendingPathComponent(".pending-" + id.uuidString.lowercased())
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
    func finish(request: TerminalSpeechRequest, statistics: TerminalTextStatistics?, resolvedPersonaID: String? = nil, effectiveSpeed: Double? = nil, effectiveCompression: Double? = nil, iconName: String? = nil) -> String? {
        do {
            if let failure { return failure }
            guard sampleRate > 0, byteCount > 0, byteCount % 2 == 0 else { return "收到的音频不完整" }
            try handle?.close(); handle = nil
            let entry = TerminalHistoryEntry(id: id, createdAt: Date(), title: title.isEmpty ? String(script.prefix(36)) : title, iconName: iconName,
                script: script, originalText: nil, sampleRate: sampleRate, durationSeconds: Double(byteCount) / Double(sampleRate * 2), voice: resolvedPersonaID ?? request.voice, speed: effectiveSpeed ?? request.speed ?? NarrasonTerminalContract.defaultSpeed,
                compression: effectiveCompression ?? statistics?.targetRatio ?? request.oralizationRatio ?? NarrasonTerminalContract.defaultCompression, inputChars: request.input.count, statistics: statistics)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(entry).write(to: staging.appendingPathComponent("record.json"), options: .atomic)
            try script.write(to: staging.appendingPathComponent("script.txt"), atomically: true, encoding: .utf8)
            try request.input.write(to: staging.appendingPathComponent("original.txt"), atomically: true, encoding: .utf8)
            try store.publish(staging: staging, id: id)
            return nil
        } catch { return error.localizedDescription }
    }
}
