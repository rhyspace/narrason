import NarrasonTerminalCore
import SwiftUI

struct LocalMacLibraryView: View {
    @ObservedObject var model: LocalMacModel
    @ObservedObject var player: AudioPlayerController

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 16) {
                        Button(action: model.narrateClipboard) {
                            Image("NarrasonMark").resizable().scaledToFit().frame(width: 56, height: 56)
                        }
                        .buttonStyle(.plain)

                        .accessibilityLabel("朗读剪贴板")
                        .accessibilityIdentifier("narrate-clipboard")
                        .help("朗读剪贴板")
                        VStack(alignment: .leading, spacing: 6) {
                            Text(model.isRequestRunning ? "停止讲述" : "朗读剪贴板").font(.headline)
                            Text(model.narrationStatus).font(.callout).foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        Spacer()
                        if model.isRequestRunning { ProgressView().controlSize(.small) }
                    }
                    if let status = model.shortcutMessage {
                        Text(status).font(.caption).foregroundStyle(.secondary)
                    }
                    Divider()
                    HStack {
                        Text("播放历史").font(.title2.bold())
                        Spacer()
                        Button("刷新", action: model.refreshHistory)
                    }
                    if model.historyEntries.isEmpty {
                        ContentUnavailableView("暂无历史录音", systemImage: "books.vertical",
                            description: Text("可在设置中选择已有的历史文件夹。历史录音可以直接播放，无需重新生成。"))
                    }
                    LazyVStack(spacing: 12) {
                        ForEach(model.historyEntries) { entry in
                            Button { model.replayHistory(entry) } label: {
                                HStack(spacing: 16) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(entry.readableTitle).font(.headline).lineLimit(2)
                                        Text("\(entry.voice) · \(entry.durationLabel)").font(.caption).foregroundStyle(.secondary)
                                        Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    TerminalHistoryPlaybackArtwork(size: 48,
                                        isPlaying: model.selectedHistory?.id == entry.id && player.isPlaying) {
                                            Image("NarrasonMark").resizable().scaledToFit()
                                        }
                                }.contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel((model.selectedHistory?.id == entry.id && player.isPlaying ? "暂停 " : "播放 ") + entry.readableTitle)
                            Divider()
                        }
                    }
                }.padding(24)
            }
            if player.isLoaded {
                let entry = model.selectedHistory
                Divider()
                TerminalNarrationPlayer(title: entry?.readableTitle ?? model.liveTitle, identity: entry?.playerIdentity ?? model.liveIdentity,
                    configuration: nil,
                    characterCounts: entry.map { "\($0.inputChars) → \($0.statistics?.oralizedChars ?? $0.script.count) 字" } ?? model.liveCounts,
                    currentTime: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }),
                    duration: player.duration, isPlaying: player.isPlaying,
                    canPlay: player.isLoaded, canStop: player.isLoaded, canSeek: player.isLoaded,
                    togglePlayback: { player.togglePlayback() }, stop: { player.stop() },
                    skip: { player.skip(by: $0) })
                    .padding(20)
            }
        }
        .task { model.refreshHistory() }
    }
}
