import AVFAudio
import Foundation
import NarrasonTerminalCore

@MainActor
final class AudioPlayerController: NSObject, ObservableObject {
    @Published private(set) var isLoaded = false
    @Published private(set) var isPlaying = false
    @Published var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0
    var onPaused: (() -> Void)?
    var onResumed: (() -> Void)?

    private var player: AVAudioPlayer?
    private var streamEngine: AVAudioEngine?
    private var streamNode: AVAudioPlayerNode?
    private var streamSampleRate: Double = 0
    private var pcmModel: PCMStreamModel?
    private var streamPlaybackOffset: TimeInterval = 0
    private var streamFinished = false
    private var pendingStreamBuffers = 0
    private var streamGeneration = 0
    private var progressTimer: Timer?

    func load(data: Data) throws {
        stop()
        let player = try AVAudioPlayer(data: data)
        player.delegate = self
        player.prepareToPlay()
        self.player = player
        currentTime = 0
        duration = player.duration
        isLoaded = true
        play()
    }

    func beginPCMStream(sampleRate: Int) throws {
        stop()
        guard sampleRate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 1) else {
            throw AudioPlayerError.invalidPCMFormat
        }
        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.start()
        node.play()
        streamEngine = engine
        streamNode = node
        streamSampleRate = Double(sampleRate)
        pcmModel = try PCMStreamModel(sampleRate: sampleRate)
        streamPlaybackOffset = 0
        streamFinished = false
        pendingStreamBuffers = 0
        currentTime = 0
        duration = 0
        isLoaded = true
        isPlaying = true
        onResumed?()
        startProgressTimer()
    }

    func appendPCM(_ data: Data) throws {
        guard streamNode != nil, streamSampleRate > 0 else {
            throw AudioPlayerError.streamNotStarted
        }
        guard var model = pcmModel else { throw AudioPlayerError.streamNotStarted }
        let alignedPCM = model.append(data)
        pcmModel = model
        guard !alignedPCM.isEmpty else { return }
        duration = model.duration
        try scheduleStreamPCM(alignedPCM)
    }

    func finishPCMStream() {
        streamFinished = true
        if pendingStreamBuffers == 0 { finishStreamPlayback() }
    }

    func togglePlayback() {
        isPlaying ? pause() : play()
    }

    func play() {
        if let streamNode {
            streamNode.play()
            isPlaying = true
            startProgressTimer()
            return
        }
        guard let player else { return }
        if player.currentTime >= player.duration { player.currentTime = 0 }
        player.play()
        isPlaying = true
        onResumed?()
        startProgressTimer()
    }

    func pause() {
        streamNode?.pause()
        player?.pause()
        isPlaying = false
        onPaused?()
        progressTimer?.invalidate()
        progressTimer = nil
    }

    func stop() {
        streamNode?.stop()
        streamEngine?.stop()
        streamNode = nil
        streamEngine = nil
        streamSampleRate = 0
        pcmModel = nil
        streamPlaybackOffset = 0
        streamFinished = false
        pendingStreamBuffers = 0
        streamGeneration += 1
        player?.stop()
        player = nil
        player?.currentTime = 0
        currentTime = 0
        duration = 0
        isLoaded = false
        isPlaying = false
        progressTimer?.invalidate()
        progressTimer = nil
    }

    func seek(to time: TimeInterval) {
        if streamNode != nil {
            seekStream(to: time)
            return
        }
        guard let player else { return }
        let bounded = min(max(time, 0), player.duration)
        player.currentTime = bounded
        currentTime = bounded
    }

    func skip(by seconds: TimeInterval) {
        seek(to: currentTime + seconds)
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        isPlaying = false
        currentTime = flag ? duration : player.currentTime
        progressTimer?.invalidate()
        progressTimer = nil
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        isPlaying = false
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func startProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let node = self.streamNode,
                   let nodeTime = node.lastRenderTime,
                   let playerTime = node.playerTime(forNodeTime: nodeTime) {
                    self.currentTime = min(self.streamPlaybackOffset + Double(playerTime.sampleTime) / playerTime.sampleRate, self.duration)
                    self.isPlaying = node.isPlaying
                } else if let player = self.player {
                    self.currentTime = player.currentTime
                    self.isPlaying = player.isPlaying
                }
            }
        }
    }

    private func finishStreamPlayback() {
        let completedModel = pcmModel
        streamNode?.stop()
        streamEngine?.stop()
        streamNode = nil
        streamEngine = nil
        streamSampleRate = 0
        streamPlaybackOffset = 0
        streamFinished = false
        pendingStreamBuffers = 0
        streamGeneration += 1
        progressTimer?.invalidate()
        progressTimer = nil
        guard let completedModel, !completedModel.archive.isEmpty else {
            isPlaying = false
            return
        }
        do {
            let archivedPlayer = try AVAudioPlayer(data: completedModel.wavData(), fileTypeHint: "public.wav")
            archivedPlayer.delegate = self
            archivedPlayer.prepareToPlay()
            archivedPlayer.currentTime = archivedPlayer.duration
            player = archivedPlayer
            duration = archivedPlayer.duration
            currentTime = archivedPlayer.duration
        } catch {
            player = nil
        }
        isPlaying = false
    }

    private func seekStream(to time: TimeInterval) {
        guard streamSampleRate > 0, let pcmModel else { return }
        let bounded = min(max(time, 0), duration)
        let wasPlaying = isPlaying
        let alignedOffset = pcmModel.byteOffset(at: bounded)

        streamGeneration += 1
        streamNode?.stop()
        streamEngine?.stop()
        streamNode = nil
        streamEngine = nil
        pendingStreamBuffers = 0
        streamPlaybackOffset = Double(alignedOffset / MemoryLayout<Int16>.size) / streamSampleRate
        currentTime = streamPlaybackOffset

        do {
            try startStreamEngine()
            let receivedTail = pcmModel.pcm(fromByteOffset: alignedOffset)
            if !receivedTail.isEmpty { try scheduleStreamPCM(receivedTail) }
            if !wasPlaying {
                streamNode?.pause()
                isPlaying = false
                progressTimer?.invalidate()
                progressTimer = nil
            } else {
                isPlaying = true
                startProgressTimer()
            }
        } catch {
            stop()
        }
    }

    private func startStreamEngine() throws {
        guard streamSampleRate > 0,
              let format = AVAudioFormat(standardFormatWithSampleRate: streamSampleRate, channels: 1) else {
            throw AudioPlayerError.invalidPCMFormat
        }
        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.start()
        node.play()
        streamEngine = engine
        streamNode = node
    }

    private func scheduleStreamPCM(_ pcm: Data) throws {
        guard let node = streamNode,
              let format = AVAudioFormat(standardFormatWithSampleRate: streamSampleRate, channels: 1) else {
            throw AudioPlayerError.streamNotStarted
        }
        let frameCount = AVAudioFrameCount(pcm.count / MemoryLayout<Int16>.size)
        guard frameCount > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let samples = buffer.floatChannelData?[0] else {
            throw AudioPlayerError.invalidPCMFormat
        }
        buffer.frameLength = frameCount
        pcm.withUnsafeBytes { rawBuffer in
            for index in 0..<Int(frameCount) {
                let sample = rawBuffer.loadUnaligned(fromByteOffset: index * 2, as: Int16.self)
                samples[index] = Float(Int16(littleEndian: sample)) / Float(Int16.max)
            }
        }
        let generation = streamGeneration
        pendingStreamBuffers += 1
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.streamGeneration == generation else { return }
                self.pendingStreamBuffers = max(0, self.pendingStreamBuffers - 1)
                if self.streamFinished && self.pendingStreamBuffers == 0 {
                    self.finishStreamPlayback()
                }
            }
        }
    }

    private static func wavData(pcm: Data, sampleRate: Int) -> Data {
        var data = Data(count: 44)
        data.replaceSubrange(0..<4, with: Data("RIFF".utf8))
        data.writeUInt32LE(UInt32(36 + pcm.count), at: 4)
        data.replaceSubrange(8..<12, with: Data("WAVE".utf8))
        data.replaceSubrange(12..<16, with: Data("fmt ".utf8))
        data.writeUInt32LE(16, at: 16)
        data.writeUInt16LE(1, at: 20)
        data.writeUInt16LE(1, at: 22)
        data.writeUInt32LE(UInt32(sampleRate), at: 24)
        data.writeUInt32LE(UInt32(sampleRate * 2), at: 28)
        data.writeUInt16LE(2, at: 32)
        data.writeUInt16LE(16, at: 34)
        data.replaceSubrange(36..<40, with: Data("data".utf8))
        data.writeUInt32LE(UInt32(pcm.count), at: 40)
        data.append(pcm)
        return data
    }
}

extension AudioPlayerController: @preconcurrency AVAudioPlayerDelegate {}

private enum AudioPlayerError: LocalizedError {
    case invalidPCMFormat
    case streamNotStarted

    var errorDescription: String? {
        switch self {
        case .invalidPCMFormat: "无法建立实时 PCM 播放格式。"
        case .streamNotStarted: "实时播放器尚未准备好。"
        }
    }
}

private extension Data {
    mutating func writeUInt16LE(_ value: UInt16, at offset: Int) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { replaceSubrange(offset..<(offset + 2), with: $0) }
    }

    mutating func writeUInt32LE(_ value: UInt32, at offset: Int) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { replaceSubrange(offset..<(offset + 4), with: $0) }
    }
}
