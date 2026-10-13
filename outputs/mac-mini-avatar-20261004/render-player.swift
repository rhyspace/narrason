import AppKit
import SwiftUI
import NarrasonTerminalCore

@main @MainActor struct PlayerAvatarCheck {
    static func main() throws {
        _ = NSApplication.shared
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let photo = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
        func config(_ bytes: Data?) throws -> TerminalConfiguration {
            let value: [String: Any] = ["activePersonaId": "reader", "personas": [["id": "reader", "name": "李易", "avatar": bytes.map { "data:image/jpeg;base64," + $0.base64EncodedString() } ?? "", "language": ["targetRatio": 0.6]]]]
            return try JSONDecoder().decode(TerminalConfiguration.self, from: JSONSerialization.data(withJSONObject: value))
        }
        func render(_ name: String, configuration: TerminalConfiguration?, mac: Bool = true, details: Bool = true, active: Bool = true, identity: TerminalPlayerIdentity = TerminalPlayerIdentity(personaID: "reader", compression: 0.6, speed: 1.1)) throws -> Data {
            let view = TerminalNarrationPlayer(
                title: "历史讲述标题", identity: identity, configuration: configuration,
                characterCounts: "1200 → 720 字", currentTime: .constant(42), duration: 180,
                isPlaying: true, canPlay: true, canStop: true, canSeek: true,
                density: .compact, togglePlayback: {}, stop: {}, skip: { _ in },
                artwork: mac ? identity.avatar(in: configuration, isNarrating: active) : nil, artworkConnectionStatus: mac ? .connected : nil,
                showsPlaybackDetails: details, isFavorite: false, toggleFavorite: {},
                artworkAccessory: { EmptyView() }
            ).padding(.horizontal, 12).padding(.vertical, 10).frame(width: 304)
                .background(Color.white).environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let image = renderer.cgImage else { fatalError("Player failed to render") }
            let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
            try png.write(to: root.appendingPathComponent(name + ".png"))
            print("\(name): \(image.width)x\(image.height)")
            return png
        }
        let populated = try config(photo)
        precondition(TerminalPlayerIdentity(personaID: "reader").avatar(in: populated).imageData == photo)
        let actual = try render("mac-player-avatar", configuration: populated)
        let fallback = try render("mac-player-no-avatar", configuration: config(nil))
        precondition(actual != fallback, "The primary artwork must show the configured reader avatar")
        _ = try render("mac-player-config-loading", configuration: nil)
        _ = try render("mac-player-pending-persona", configuration: populated, identity: TerminalPlayerIdentity())
        _ = try render("mac-idle-actions", configuration: populated, details: false, active: false)
        _ = try render("ios-style-persona-cover", configuration: populated, mac: false)
        let finished = try render("mac-finished-actions", configuration: populated, details: false, active: false)
        let stopped = try render("mac-stopped-actions", configuration: populated, details: false, active: false)
        precondition(finished == stopped)
        print("Passed primary-slot avatar, fallback, refresh, pending selection, idle and existing persona-cover render cases")
    }
}
