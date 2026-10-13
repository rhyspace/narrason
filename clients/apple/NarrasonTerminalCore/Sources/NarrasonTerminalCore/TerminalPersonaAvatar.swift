import Foundation

#if canImport(SwiftUI)
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Shared avatar decoding and appearance for Apple terminal playback controls.
public struct TerminalPersonaAvatar: View {
    private let usesAppIcon: Bool
    private let name: String
    private let size: CGFloat
    private let playing: Bool?
    private let picture: Image?

    public init(persona: TerminalPersona?, fallbackName: String, size: CGFloat = 40, playing: Bool? = false) {
        self.init(avatar: TerminalAvatar(persona: persona, fallbackName: fallbackName), size: size, playing: playing)
    }

    public init(avatar: TerminalAvatar, size: CGFloat = 40, playing: Bool? = nil) {
        self.usesAppIcon = avatar.usesAppIcon
        self.name = avatar.name
        self.size = size
        self.playing = playing
        if let data = avatar.imageData {
#if os(macOS)
            // AppKit's default interpolation softens high-resolution artwork at
            // list sizes. Keep the original pixels and use high-quality scaling.
            picture = NSImage(data: data).map { Image(nsImage: $0).interpolation(.high) }
#else
            picture = UIImage(data: data).map { Image(uiImage: $0) }
#endif
        } else { picture = nil }
    }

    private var appIcon: Image {
#if os(macOS)
        if let url = Bundle.main.url(forResource: "narrason-mark", withExtension: "png"),
           let image = NSImage(contentsOf: url) { return Image(nsImage: image).interpolation(.high) }
        return Image(systemName: "waveform")
#else
        return Image("NarrasonMark")
#endif
    }

    public var body: some View {
        ZStack {
            if usesAppIcon { appIcon.resizable().scaledToFit() }
            else if let picture { picture.resizable().scaledToFill() }
            else {
                Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255).opacity(0.14)
                Text(String(name.prefix(1))).font(.system(size: size * 0.45, weight: .medium))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: usesAppIcon ? size * 0.23 : size / 2))
        .overlay {
            if let playing {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .font(.system(size: size * 0.26, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(size * 0.13)
                    .background(.black.opacity(0.2), in: Circle())
            }
        }
        .accessibilityHidden(true)
    }
}
/// System media artwork uses the same avatar and fallback as the shared player.
public struct TerminalPlayerArtwork: View {
    private let avatar: TerminalAvatar

    public init(avatar: TerminalAvatar) { self.avatar = avatar }

    public var body: some View {
        ZStack {
            Color(red: 0.96, green: 0.95, blue: 1)
            TerminalPersonaAvatar(avatar: avatar, size: 224)
        }
        .frame(width: 256, height: 256)
    }
}
#endif
