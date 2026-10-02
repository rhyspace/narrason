#if canImport(SwiftUI)
import SwiftUI

/// Shared Apple player anatomy. Adapters supply playback state and actions only;
/// the host owns its glass surface and placement.
public struct TerminalNarrationPlayer<ArtworkAccessory: View>: View {
    public enum Density { case compact, regular }

    private let title: String
    private let identity: TerminalPlayerIdentity
    private let configuration: TerminalConfiguration?
    private let characterCounts: String
    private let duration: TimeInterval
    private let isPlaying: Bool
    private let canPlay: Bool
    private let canStop: Bool
    private let canSeek: Bool
    private let density: Density
    @Binding private var currentTime: TimeInterval
    private let togglePlayback: () -> Void
    private let stop: () -> Void
    private let skip: (TimeInterval) -> Void
    private let artwork: TerminalAvatar?
    private let artworkAction: (() -> Void)?
    private let artworkActionLabel: String
    private let canActivateArtwork: Bool
    private let artworkAccessory: ArtworkAccessory
    private let identityLine: String?

    public init(
        title: String, identity: TerminalPlayerIdentity, configuration: TerminalConfiguration?,
        characterCounts: String, currentTime: Binding<TimeInterval>, duration: TimeInterval,
        isPlaying: Bool, canPlay: Bool, canStop: Bool, canSeek: Bool,
        density: Density = .regular, togglePlayback: @escaping () -> Void,
        stop: @escaping () -> Void, skip: @escaping (TimeInterval) -> Void,
        artwork: TerminalAvatar? = nil, artworkAction: (() -> Void)? = nil,
        artworkActionLabel: String = "开始朗读", canActivateArtwork: Bool = true,
        identityLine: String? = nil, @ViewBuilder artworkAccessory: () -> ArtworkAccessory
    ) {
        self.title = title
        self.identity = identity
        self.configuration = configuration
        self.characterCounts = characterCounts
        _currentTime = currentTime
        self.duration = duration
        self.isPlaying = isPlaying
        self.canPlay = canPlay
        self.canStop = canStop
        self.canSeek = canSeek
        self.density = density
        self.togglePlayback = togglePlayback
        self.stop = stop
        self.skip = skip
        self.artwork = artwork
        self.artworkAction = artworkAction
        self.artworkActionLabel = artworkActionLabel
        self.canActivateArtwork = canActivateArtwork
        self.artworkAccessory = artworkAccessory()
        self.identityLine = identityLine
    }

    private var compact: Bool { density == .compact }
    private var accent: Color { Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255) }

    public var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: compact ? 9 : 12) {
                if let artworkAction {
                    Button(action: artworkAction) {
                        TerminalPersonaAvatar(avatar: artwork ?? identity.avatar(in: configuration), size: compact ? 32 : 42)
                    }
                    .disabled(!canActivateArtwork)
                    .accessibilityLabel(artworkActionLabel)
                    .help(artworkActionLabel)
                } else {
                    TerminalPersonaAvatar(avatar: artwork ?? identity.avatar(in: configuration), size: compact ? 32 : 42)
                }
                artworkAccessory
                VStack(alignment: .leading, spacing: compact ? 3 : 4) {
                    Text(title)
                        .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(identityLine ?? identity.displayName(in: configuration))
                        .help(identityLine ?? identity.displayName(in: configuration))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: togglePlayback) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(compact ? .system(size: 12, weight: .semibold) : .body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: compact ? 30 : 44, height: compact ? 30 : 44)
                        .background(accent.opacity(canPlay ? 1 : 0.4), in: Circle())
                }
                .disabled(!canPlay)
#if os(macOS)
                .keyboardShortcut(.space, modifiers: [])
#endif
                .accessibilityLabel(isPlaying ? "暂停播放" : "继续播放")
                Button(action: stop) {
                    Image(systemName: "stop.fill")
                        .font(compact ? .system(size: 10) : .caption)
                        .frame(width: compact ? 22 : 32, height: compact ? 30 : 44)
                }
                .disabled(!canStop)
                .accessibilityLabel("停止播放")
            }
            HStack(spacing: 6) {
                Text(characterCounts).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(identity.settingsLine).lineLimit(1).fixedSize()
                    .accessibilityLabel("压缩率与语速")
                    .accessibilityValue(identity.settingsLine)
                Text(TerminalPlayerInformation.timeline(current: currentTime, duration: duration))
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            HStack(spacing: compact ? 7 : 10) {
                Button { skip(-15) } label: {
                    Image(systemName: "gobackward.15")
                        .frame(width: compact ? 25 : 32, height: compact ? 25 : 32)
                }
                .disabled(!canSeek)
                .accessibilityLabel("后退 15 秒")
                Slider(value: $currentTime, in: 0...max(duration, 1))
#if os(macOS)
                    .controlSize(.mini)
#endif
                    .disabled(!canSeek)
                    .accessibilityLabel("播放进度")
                Button { skip(15) } label: {
                    Image(systemName: "goforward.15")
                        .frame(width: compact ? 25 : 32, height: compact ? 25 : 32)
                }
                .disabled(!canSeek)
                .accessibilityLabel("前进 15 秒")
            }
            .font(compact ? .system(size: 12, weight: .semibold) : .subheadline)
        }
        .buttonStyle(.plain)
    }
}

// Existing Apple hosts keep the same initializer and player appearance.
extension TerminalNarrationPlayer where ArtworkAccessory == EmptyView {
    public init(
        title: String, identity: TerminalPlayerIdentity, configuration: TerminalConfiguration?,
        characterCounts: String, currentTime: Binding<TimeInterval>, duration: TimeInterval,
        isPlaying: Bool, canPlay: Bool, canStop: Bool, canSeek: Bool,
        density: Density = .regular, togglePlayback: @escaping () -> Void,
        stop: @escaping () -> Void, skip: @escaping (TimeInterval) -> Void
    ) {
        self.init(title: title, identity: identity, configuration: configuration,
                  characterCounts: characterCounts, currentTime: currentTime, duration: duration,
                  isPlaying: isPlaying, canPlay: canPlay, canStop: canStop, canSeek: canSeek,
                  density: density, togglePlayback: togglePlayback, stop: stop, skip: skip,
                  artworkAccessory: { EmptyView() })
    }
}

#endif
