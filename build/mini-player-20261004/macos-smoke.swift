import AppKit
import SwiftUI
import NarrasonTerminalCore

struct PlayerFixture: View {
    @ObservedObject var player: AudioPlayerController
    let popover: Bool

    var body: some View {
        TerminalMiniPlayerHost(isPlaying: player.isPlaying) {
            controls(details: true)
        } idle: {
            if popover { controls(details: false) }
        }
        .frame(width: 320)
    }

    private func controls(details: Bool) -> some View {
        TerminalNarrationPlayer(
            title: "播放器显隐验证", identity: TerminalPlayerIdentity(personaID: "fixture", compression: 0.6, speed: 1),
            configuration: nil, characterCounts: "30 → 25 字",
            currentTime: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }),
            duration: player.duration, isPlaying: player.isPlaying,
            canPlay: player.isLoaded, canStop: player.isLoaded, canSeek: player.isLoaded,
            density: .compact, togglePlayback: player.togglePlayback, stop: player.stop,
            skip: { player.skip(by: $0) }, artwork: .appIcon,
            showsPlaybackDetails: details, artworkAccessory: { EmptyView() }
        ).padding(12)
    }
}

@main
@MainActor
struct Smoke {
    static func main() async throws {
        _ = NSApplication.shared
        let player = AudioPlayerController()
        let floating = NSHostingView(rootView: PlayerFixture(player: player, popover: false))
        let popover = NSHostingView(rootView: PlayerFixture(player: player, popover: true))
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var results: [[String: Any]] = []

        func measure(_ name: String, playing: Bool) async throws -> Double {
            try await Task.sleep(for: .milliseconds(300))
            floating.layoutSubtreeIfNeeded()
            popover.layoutSubtreeIfNeeded()
            let heights = [floating.fittingSize.height, popover.fittingSize.height]
            precondition(player.isPlaying == playing, "Incorrect playback state: \(name)")
            precondition(playing ? heights[0] > 80 : heights[0] < 1, "Incorrect floating visibility: \(name), \(heights)")
            precondition(playing ? heights[1] > 80 : heights[1] > 1 && heights[1] < 80, "Incorrect popover fallback: \(name), \(heights)")
            for (index, view) in [floating, popover].enumerated() where heights[index] > 1 {
                view.frame = NSRect(x: 0, y: 0, width: 320, height: heights[index])
                view.layoutSubtreeIfNeeded()
                if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    if let data = bitmap.representation(using: .png, properties: [:]) {
                        try data.write(to: output.appendingPathComponent("\(name)-\(index == 0 ? "floating" : "popover").png"))
                    }
                }
            }
            results.append(["state": name, "isPlaying": player.isPlaying, "isLoaded": player.isLoaded,
                            "position": player.currentTime, "floatingHeight": heights[0], "popoverHeight": heights[1]])
            print("\(name): playing=\(player.isPlaying), loaded=\(player.isLoaded), floating=\(heights[0]), popover=\(heights[1]), position=\(player.currentTime)")
            return player.currentTime
        }

        _ = try await measure("idle", playing: false)
        var pcm = try PCMStreamModel(sampleRate: 24000)
        _ = pcm.append(Data(repeating: 0, count: 24000 * 2 * 4))
        try player.load(data: pcm.wavData())
        _ = try await measure("playing", playing: true)
        player.seek(to: 1)
        player.pause()
        let pausedPosition = try await measure("paused", playing: false)
        precondition(player.isLoaded)
        player.togglePlayback()
        let resumedPosition = try await measure("resumed", playing: true)
        precondition(resumedPosition >= pausedPosition)
        player.seek(to: player.duration - 0.1)
        try await Task.sleep(for: .milliseconds(500))
        _ = try await measure("finished-loaded", playing: false)
        precondition(player.isLoaded)
        player.play()
        _ = try await measure("replaying", playing: true)
        player.stop()
        _ = try await measure("stopped", playing: false)
        precondition(!player.isLoaded)
        let data = try JSONSerialization.data(withJSONObject: results, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: output.appendingPathComponent("macos-smoke.json"))
    }
}
