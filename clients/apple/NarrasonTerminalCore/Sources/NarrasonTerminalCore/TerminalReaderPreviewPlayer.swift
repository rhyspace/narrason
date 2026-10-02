import AVFAudio
import Combine
import Foundation

/// Auditions are independent from narration history and system Now Playing metadata.
@MainActor
public final class TerminalReaderPreviewPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published public private(set) var isLoaded = false
    @Published public private(set) var isPlaying = false
    @Published public private(set) var currentTime: Double = 0
    @Published public private(set) var duration: Double = 0
    private var player: AVAudioPlayer?
    private var timer: Timer?

    public func load(data: Data) throws {
        stop()
        #if os(iOS)
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try AVAudioSession.sharedInstance().setActive(true)
        #endif
        let audio = try AVAudioPlayer(data: data)
        audio.delegate = self
        audio.prepareToPlay()
        player = audio
        duration = audio.duration
        isLoaded = true
        play()
    }
    private func play() {
        guard let player else { return }
        if player.currentTime >= player.duration { player.currentTime = 0 }
        isPlaying = player.play()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let player = self.player else { return }
                self.currentTime = player.currentTime
            }
        }
    }
    public func pause() {
        player?.pause(); isPlaying = false
        timer?.invalidate(); timer = nil
    }
    public func togglePlayback() { isPlaying ? pause() : play() }
    public func seek(to time: Double) {
        guard let player else { return }
        player.currentTime = min(max(0, time), player.duration)
        currentTime = player.currentTime
    }
    public func stop() {
        player?.stop(); player = nil
        timer?.invalidate(); timer = nil
        isLoaded = false; isPlaying = false; currentTime = 0; duration = 0
    }
    public nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isPlaying = false; self.currentTime = self.duration
            self.timer?.invalidate(); self.timer = nil
        }
    }
}
