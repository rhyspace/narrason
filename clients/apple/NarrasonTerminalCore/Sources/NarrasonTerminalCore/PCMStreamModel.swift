import Foundation

public struct PCMStreamModel: Sendable {
    public let sampleRate: Int
    public private(set) var archive = Data()
    private var pending = Data()

    public init(sampleRate: Int) throws {
        guard sampleRate > 0 else { throw NarrasonTerminalError.service("PCM 采样率无效。") }
        self.sampleRate = sampleRate
    }

    public var duration: TimeInterval {
        Double(archive.count / NarrasonTerminalContract.pcmBytesPerSample) / Double(sampleRate)
    }

    public mutating func append(_ data: Data) -> Data {
        var combined = pending
        combined.append(data)
        let alignment = NarrasonTerminalContract.pcmBytesPerSample
        let byteCount = combined.count - combined.count % alignment
        pending = Data(combined.dropFirst(byteCount))
        let aligned = Data(combined.prefix(byteCount))
        archive.append(aligned)
        return aligned
    }

    public func byteOffset(at time: TimeInterval) -> Int {
        let bounded = min(max(time, 0), duration)
        let raw = min(archive.count, Int((bounded * Double(sampleRate)).rounded(.down)) * NarrasonTerminalContract.pcmBytesPerSample)
        return raw - raw % NarrasonTerminalContract.pcmBytesPerSample
    }

    public func pcm(fromByteOffset offset: Int) -> Data {
        Data(archive.dropFirst(min(max(0, offset), archive.count)))
    }

    public func wavData() -> Data {
        var data = Data(count: 44)
        data.replaceSubrange(0..<4, with: Data("RIFF".utf8))
        data.writeUInt32LE(UInt32(36 + archive.count), at: 4)
        data.replaceSubrange(8..<12, with: Data("WAVE".utf8))
        data.replaceSubrange(12..<16, with: Data("fmt ".utf8))
        data.writeUInt32LE(16, at: 16)
        data.writeUInt16LE(1, at: 20)
        data.writeUInt16LE(UInt16(NarrasonTerminalContract.pcmChannels), at: 22)
        data.writeUInt32LE(UInt32(sampleRate), at: 24)
        data.writeUInt32LE(UInt32(sampleRate * NarrasonTerminalContract.pcmBytesPerSample), at: 28)
        data.writeUInt16LE(UInt16(NarrasonTerminalContract.pcmBytesPerSample), at: 32)
        data.writeUInt16LE(UInt16(NarrasonTerminalContract.pcmBytesPerSample * 8), at: 34)
        data.replaceSubrange(36..<40, with: Data("data".utf8))
        data.writeUInt32LE(UInt32(archive.count), at: 40)
        data.append(archive)
        return data
    }
}

private extension Data {
    mutating func writeUInt16LE(_ value: UInt16, at offset: Int) {
        var value = value.littleEndian
        Swift.withUnsafeBytes(of: &value) { replaceSubrange(offset..<(offset + 2), with: $0) }
    }

    mutating func writeUInt32LE(_ value: UInt32, at offset: Int) {
        var value = value.littleEndian
        Swift.withUnsafeBytes(of: &value) { replaceSubrange(offset..<(offset + 4), with: $0) }
    }
}
