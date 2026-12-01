import Foundation

/// Run against the real Mac playback adapter with silent local PCM; no provider or credentials.
@main
struct MacAudioPlayerPauseCheck {
    @MainActor
    static func main() async throws {
        let player = AudioPlayerController()
        let pcm = Data(count: 24_000 * 2 * 2)
        try player.beginPCMStream(sampleRate: 24_000)
        try player.appendPCM(pcm)
        try await Task.sleep(for: .milliseconds(350))
        precondition(player.isLoaded && player.isPlaying, "PCM must begin playing")
        player.togglePlayback()
        let pausedTime = player.currentTime
        precondition(player.isLoaded && !player.isPlaying, "Pause must preserve loaded audio")
        // Generation may deliver more audio and close input while playback is paused.
        try player.appendPCM(pcm)
        player.finishPCMStream()
        try await Task.sleep(for: .milliseconds(400))
        precondition(!player.isPlaying, "Incoming PCM must not resume paused playback")
        precondition(abs(player.currentTime - pausedTime) < 0.1, "Paused progress must freeze")
        player.togglePlayback()
        try await Task.sleep(for: .milliseconds(400))
        precondition(player.isPlaying && player.currentTime > pausedTime, "PCM must resume from pause")
        player.pause()
        player.seek(to: 1)
        precondition(!player.isPlaying, "Seeking must preserve pause")
        player.togglePlayback()
        try await Task.sleep(for: .milliseconds(350))
        precondition(player.isPlaying && player.currentTime > 1, "Seeked PCM must resume")
        player.stop()
        precondition(!player.isLoaded && !player.isPlaying, "Stop must clear playback")
        print("PASS: streaming pause, incoming audio while paused, resume, paused seek, stop")
    }
}
