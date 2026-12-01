import AVFAudio
import Combine
import Foundation
import MediaPlayer
import NarrasonTerminalCore
import UIKit

@MainActor
final class AudioPlaybackManager: NSObject, ObservableObject {
    @Published private(set) var isLoaded = false
    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0
    @Published private(set) var duration: TimeInterval = 0

    var onStopRequested: (() -> Void)?
    private var streamGeneration = UUID()
    var onPlaybackEnded: (() -> Void)?
    var onPlaybackProgress: ((TimeInterval, TimeInterval, Bool, Bool) -> Void)?
    var onPlaybackPaused: (() -> Void)?
    var onPlaybackResumed: (() -> Void)?
    var hasActivePlayback: Bool { engine != nil || archivedPlayer != nil }
    var isSeekable: Bool { archivedPlayer != nil }

    private var engine: AVAudioEngine?
    private var node: AVAudioPlayerNode?
    private var format: AVAudioFormat?
    private var sampleRate: Double = 0
    private var pcmModel: PCMStreamModel?
    private var pendingBuffers = 0
    private var streamFinished = false
    private var progressTimer: Timer?
    private var archivedPlayer: AVAudioPlayer?
    private var nowPlayingTitle = "正在生成口播稿…"
    private var nowPlayingArtist = ""
    private var nowPlayingAlbumTitle: String?
    private var nowPlayingArtwork: MPMediaItemArtwork?

    override init() {
        super.init()
        configureRemoteCommands()
    }

    func loadHistory(data: Data) throws {
        stop(notify: false)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)
        let player = try AVAudioPlayer(data: data)
        player.delegate = self
        player.prepareToPlay()
        archivedPlayer = player
        duration = player.duration
        currentTime = 0
        isLoaded = true
        play()
    }

    func beginPCMStream(sampleRate: Int) throws {
        stop(notify: false)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)

        guard sampleRate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 1) else {
            throw NarrasonError.service(code: "AUDIO_FAILED", message: "无法建立 PCM 播放格式。")
        }
        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.start()
        node.play()

        self.engine = engine
        self.node = node
        self.format = format
        self.sampleRate = Double(sampleRate)
        pcmModel = try PCMStreamModel(sampleRate: sampleRate)
        pendingBuffers = 0
        streamFinished = false
        currentTime = 0
        duration = 0
        isLoaded = true
        isPlaying = true
        onPlaybackResumed?()
        updateNowPlaying()
        notifyPlaybackProgress()
        startProgressTimer()
    }

    func updateNowPlayingMetadata(
        title: String? = nil,
        artist: String? = nil,
        inputCharacters: Int? = nil,
        oralizedCharacters: Int? = nil,
        artwork: UIImage? = nil
    ) {
        if let title, !title.isEmpty { nowPlayingTitle = title }
        if let artist { nowPlayingArtist = artist }
        if let inputCharacters {
            nowPlayingAlbumTitle = "\(inputCharacters) → \(oralizedCharacters.map(String.init) ?? "—") 字"
        } else if let oralizedCharacters, let current = nowPlayingAlbumTitle {
            let input = current.split(separator: " ").first.map(String.init) ?? "—"
            nowPlayingAlbumTitle = "\(input) → \(oralizedCharacters) 字"
        }
        if let artwork {
            nowPlayingArtwork = makeNowPlayingArtwork(from: artwork)
        }
        updateNowPlaying()
    }

    func appendPCM(_ data: Data) throws {
        guard let node, let format, sampleRate > 0 else {
            throw NarrasonError.service(code: "AUDIO_FAILED", message: "实时播放器尚未准备好。")
        }
        guard var model = pcmModel else {
            throw NarrasonError.service(code: "AUDIO_FAILED", message: "实时播放器尚未准备好。")
        }
        let aligned = model.append(data)
        pcmModel = model
        guard !aligned.isEmpty else { return }

        let frameCount = AVAudioFrameCount(aligned.count / MemoryLayout<Int16>.size)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let samples = buffer.floatChannelData?[0] else {
            throw NarrasonError.service(code: "AUDIO_FAILED", message: "无法解码 PCM 音频。")
        }
        buffer.frameLength = frameCount
        aligned.withUnsafeBytes { bytes in
            for index in 0..<Int(frameCount) {
                let value = bytes.loadUnaligned(fromByteOffset: index * 2, as: Int16.self)
                samples[index] = Float(Int16(littleEndian: value)) / Float(Int16.max)
            }
        }

        duration = model.duration
        pendingBuffers += 1
        let generation = streamGeneration
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, streamGeneration == generation else { return }
                pendingBuffers = max(0, pendingBuffers - 1)
                if streamFinished && pendingBuffers == 0 { completePlayback() }
            }
        }
        updateNowPlaying()
        notifyPlaybackProgress()
    }

    func togglePlayback() {
        isPlaying ? pause() : play()
    }

    func skip(by seconds: TimeInterval) {
        seek(to: currentTime + seconds)
    }

    func finishPCMStream() {
        streamFinished = true
        notifyPlaybackProgress()
        if pendingBuffers == 0 { completePlayback() }
    }

    func play() {
        if let node {
            node.play()
        } else if let archivedPlayer {
            if archivedPlayer.currentTime >= archivedPlayer.duration { archivedPlayer.currentTime = 0 }
            archivedPlayer.play()
        } else {
            return
        }
        isPlaying = true
        onPlaybackResumed?()
        startProgressTimer()
        updateNowPlaying()
        notifyPlaybackProgress()
    }

    func pause() {
        node?.pause()
        archivedPlayer?.pause()
        isPlaying = false
        onPlaybackPaused?()
        progressTimer?.invalidate()
        progressTimer = nil
        updateNowPlaying()
        notifyPlaybackProgress()
    }

    func stop(notify: Bool = true) {
        streamGeneration = UUID()
        node?.stop()
        engine?.stop()
        node = nil
        engine = nil
        format = nil
        sampleRate = 0
        pcmModel = nil
        pendingBuffers = 0
        streamFinished = false
        archivedPlayer?.stop()
        archivedPlayer = nil
        currentTime = 0
        duration = 0
        isLoaded = false
        isPlaying = false
        progressTimer?.invalidate()
        progressTimer = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        notifyPlaybackProgress()
        if notify { onPlaybackEnded?() }
    }

    private func completePlayback() {
        node?.stop()
        engine?.stop()
        node = nil
        engine = nil
        format = nil
        isPlaying = false
        currentTime = duration
        progressTimer?.invalidate()
        progressTimer = nil
        if let pcmModel, !pcmModel.archive.isEmpty {
            archivedPlayer = try? AVAudioPlayer(data: pcmModel.wavData())
            archivedPlayer?.delegate = self
            archivedPlayer?.prepareToPlay()
            archivedPlayer?.currentTime = archivedPlayer?.duration ?? 0
        }
        sampleRate = 0
        updateNowPlaying()
        notifyPlaybackProgress()
        onPlaybackEnded?()
    }

    private func startProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let node,
                   let renderTime = node.lastRenderTime,
                   let playerTime = node.playerTime(forNodeTime: renderTime) {
                    currentTime = min(Double(playerTime.sampleTime) / playerTime.sampleRate, duration)
                    isPlaying = node.isPlaying
                } else if let archivedPlayer {
                    currentTime = archivedPlayer.currentTime
                    isPlaying = archivedPlayer.isPlaying
                }
                updateNowPlaying()
                notifyPlaybackProgress()
            }
        }
    }

    private func notifyPlaybackProgress() {
        onPlaybackProgress?(currentTime, duration, isPlaying, streamFinished)
    }

    private func configureRemoteCommands() {
        let commands = MPRemoteCommandCenter.shared()
        commands.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }
        commands.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        commands.stopCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if let action = self?.onStopRequested { action() } else { self?.stop() }
            }
            return .success
        }
        commands.changePlaybackPositionCommand.isEnabled = true
        commands.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: event.positionTime) }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard hasActivePlayback else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: nowPlayingTitle,
            MPMediaItemPropertyArtist: nowPlayingArtist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let nowPlayingAlbumTitle { info[MPMediaItemPropertyAlbumTitle] = nowPlayingAlbumTitle }
        if let nowPlayingArtwork { info[MPMediaItemPropertyArtwork] = nowPlayingArtwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func seek(to time: TimeInterval) {
        guard let archivedPlayer else { return }
        archivedPlayer.currentTime = min(max(time, 0), archivedPlayer.duration)
        currentTime = archivedPlayer.currentTime
        updateNowPlaying()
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

private func makeNowPlayingArtwork(from image: UIImage) -> MPMediaItemArtwork {
    MPMediaItemArtwork(boundsSize: image.size) { _ in image }
}

extension AudioPlaybackManager: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            isPlaying = false
            currentTime = flag ? duration : 0
            progressTimer?.invalidate()
            progressTimer = nil
            updateNowPlaying()
            onPlaybackEnded?()
        }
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
