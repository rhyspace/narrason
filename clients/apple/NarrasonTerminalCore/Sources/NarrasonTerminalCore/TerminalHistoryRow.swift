import Foundation

public extension TerminalHistoryEntry {
    var playerIdentity: TerminalPlayerIdentity {
        TerminalPlayerIdentity(personaID: voice, compression: compression, speed: speed)
    }

    var durationLabel: String {
        guard let durationSeconds, durationSeconds.isFinite, durationSeconds >= 0 else { return "时长未知" }
        let total = Int(durationSeconds.rounded())
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

#if canImport(SwiftUI)
import SwiftUI

/// Apple library row with separate playback and detail actions.
public struct TerminalHistoryRow<ArticleArtwork: View>: View {
    private let entry: TerminalHistoryEntry
    private let configuration: TerminalConfiguration?
    private let isPlaying: Bool
    private let canPlay: Bool
    private let compact: Bool
    private let openDetail: () -> Void
    private let toggleFavorite: (() -> Void)?
    private let play: () -> Void
    private let articleArtwork: ArticleArtwork?

    public init(
        entry: TerminalHistoryEntry, configuration: TerminalConfiguration?,
        isPlaying: Bool, canPlay: Bool = true, compact: Bool = false,
        openDetail: @escaping () -> Void, play: @escaping () -> Void,
        toggleFavorite: (() -> Void)? = nil,
        articleArtwork: ((CGFloat) -> ArticleArtwork)? = Optional<(CGFloat) -> EmptyView>.none
    ) {
        self.entry = entry
        self.configuration = configuration
        self.isPlaying = isPlaying
        self.canPlay = canPlay
        self.compact = compact
        self.openDetail = openDetail
        self.toggleFavorite = toggleFavorite
        self.play = play
        self.articleArtwork = articleArtwork?(compact ? 54 : 66)
    }

    private var artworkSize: CGFloat { compact ? 54 : 66 }
    private var avatar: TerminalAvatar { entry.playerIdentity.avatar(in: configuration) }

    public var body: some View {
        HStack(spacing: 12) {
            if articleArtwork == nil {
                playbackButton {
                    TerminalHistoryAvatarPlaybackArtwork(avatar: avatar, size: artworkSize, isPlaying: isPlaying)
                }
            }
            Button(action: openDetail) {
                HStack(spacing: 12) {
                    if articleArtwork != nil {
                        TerminalPersonaAvatar(avatar: avatar, size: artworkSize)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(entry.readableTitle)
                            .font(.body.weight(.semibold))
                            .lineLimit(2)
                            .foregroundStyle(.primary)
                        HStack(spacing: 6) {
                            Text(entry.playerIdentity.persona(in: configuration)?.name ?? entry.voice).lineLimit(1)
                            Text("·")
                            Text("\(entry.statistics?.oralizedChars ?? entry.script.count) 字")
                            Text("·")
                            Text(entry.durationLabel)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Text("\(entry.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(entry.sourceTerminalLabel)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel("打开 \(entry.readableTitle) 的文字详情")
            if let toggleFavorite {
                TerminalFavoriteButton(isFavorite: entry.isFavorite, action: toggleFavorite)
            }
            if let articleArtwork {
                playbackButton {
                    TerminalHistoryPlaybackArtwork(size: artworkSize, isPlaying: isPlaying) {
                        articleArtwork
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
    }

    private func playbackButton<Label: View>(@ViewBuilder label: () -> Label) -> some View {
        Button(action: play, label: label)
            .disabled(!canPlay)
            .accessibilityLabel(isPlaying ? "暂停 \(entry.readableTitle)" : "播放 \(entry.readableTitle)")
    }
}

/// The avatar is the playback target, with the same corner badge at either list size.
public struct TerminalHistoryAvatarPlaybackArtwork: View {
    private let avatar: TerminalAvatar
    private let size: CGFloat
    private let isPlaying: Bool
    private let badgeSize: CGFloat

    public init(avatar: TerminalAvatar, size: CGFloat, isPlaying: Bool, badgeSize: CGFloat = 22) {
        self.avatar = avatar
        self.size = size
        self.isPlaying = isPlaying
        self.badgeSize = badgeSize
    }

    public var body: some View {
        TerminalPersonaAvatar(avatar: avatar, size: size)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: badgeSize * 0.36, weight: .bold))
                    .foregroundStyle(.tint)
                    .frame(width: badgeSize, height: badgeSize)
                    .background(.white, in: Circle())
                    .shadow(color: .black.opacity(0.16), radius: badgeSize * 0.18, y: badgeSize * 0.06)
                    .padding(badgeSize * 0.2)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
    }
}

/// Playback badge stays in the corner so the article artwork remains visible.
public struct TerminalHistoryPlaybackArtwork<Artwork: View>: View {
    private let size: CGFloat
    private let isPlaying: Bool
    private let artwork: Artwork

    public init(size: CGFloat, isPlaying: Bool, @ViewBuilder artwork: () -> Artwork) {
        self.size = size
        self.isPlaying = isPlaying
        self.artwork = artwork()
    }

    private var badgeSize: CGFloat { max(20, size * 0.35) }

    public var body: some View {
        artwork
            .frame(width: size, height: size)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: badgeSize * 0.43, weight: .bold))
                    .foregroundStyle(.primary)
                    .frame(width: badgeSize, height: badgeSize)
                    .modifier(TerminalHistoryBadgeSurface())
                    .padding(size * 0.06)
            }
    }
}

private struct TerminalHistoryBadgeSurface: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: Circle())
        } else {
            content.background(.ultraThinMaterial, in: Circle())
        }
    }
}
#endif
