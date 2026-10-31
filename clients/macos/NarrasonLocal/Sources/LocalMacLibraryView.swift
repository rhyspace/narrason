import AppKit
import NarrasonTerminalCore
import SwiftUI

enum LibraryTheme {
    static let accent = Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255)
}

struct LocalMacLibraryView: View {
    @ObservedObject var model: LocalMacModel
    @ObservedObject private var player: AudioPlayerController
    @State private var search = ""
    @State private var newestFirst = true
    @State private var scope: TerminalLibraryScope = .recent
    private var favoritesOnly: Bool { scope == .favorites }
    @State private var detailID: UUID?
    @State private var original = false
    @State private var deletion: TerminalHistoryEntry?

    init(model: LocalMacModel) { self.model = model; self.player = model.player; _scope = State(initialValue: model.savedForLaterID == nil ? .recent : .listenLater) }

    private var entries: [TerminalHistoryEntry] {
        TerminalLibraryBrowsing.entries(model.historyEntries, search: search, newestFirst: newestFirst, favoritesOnly: favoritesOnly)
    }
    private var detail: TerminalHistoryEntry? { model.historyEntries.first { $0.id == detailID } }
    private var continuation: TerminalHistoryEntry? {
        TerminalLibraryBrowsing.continuation(in: model.historyEntries, selectedID: model.selectedHistoryID)
    }

    var body: some View {
        VStack(spacing: 0) {
            HSplitView {
                library.frame(minWidth: 390)
                if let detail {
                    detailView(detail).frame(minWidth: 300, idealWidth: 360)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(LibraryTheme.accent)
        .onAppear { model.refreshHistory() }
        .onChange(of: model.savedForLaterID) { _, id in if id != nil { scope = .listenLater } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refreshHistory() }
        .alert("历史记录", isPresented: Binding(get: { model.historyError != nil }, set: { if !$0 { model.historyError = nil } })) {
            Button("好", role: .cancel) { model.historyError = nil }
        } message: { Text(model.historyError ?? "") }
        .confirmationDialog("删除这条讲述？", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }), titleVisibility: .visible) {
            Button("删除录音与文字", role: .destructive) {
                if let deletion { model.deleteHistory(deletion) }
                deletion = nil
            }
            Button("取消", role: .cancel) { deletion = nil }
        } message: { Text("删除会同步到使用同一播客库文件夹的 Apple 设备。") }
    }

    private var library: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                libraryAccess
                    .padding(.bottom, 16)
                if search.isEmpty, let entry = continuation {
                    HStack(spacing: 18) {
                        TerminalPersonaAvatar(avatar: entry.playerIdentity.avatar(in: model.configuration), size: 104)
                        VStack(alignment: .leading, spacing: 8) {
                            Button { detailID = entry.id } label: { Text(entry.readableTitle).font(.headline).lineLimit(2).multilineTextAlignment(.leading) }
                                .buttonStyle(.plain)
                            Text(entry.script).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                            Text(metadata(entry)).font(.caption).foregroundStyle(.secondary)
                            Text(entry.sourceTerminalLabel).font(.caption2).foregroundStyle(.secondary)
                            playButton(entry)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.padding(.bottom, 30)
                }
                HStack(spacing: 8) {
                    TerminalLibraryScopePicker(scope: $scope)
                        .frame(maxWidth: 300)
                    Text("\(entries.count)").font(.caption).foregroundStyle(.secondary)
                        .accessibilityLabel("\(entries.count) 条讲述")
                        .opacity(scope == .listenLater ? 0 : 1)
                        .accessibilityHidden(scope == .listenLater)
                    Spacer(minLength: 0)
                    Picker("排序", selection: $newestFirst) {
                        Text("最新在前").tag(true)
                        Text("最早在前").tag(false)
                    }.labelsHidden().frame(width: 110)
                }.padding(.bottom, 12)
                if scope == .listenLater {
                    TerminalListenLaterList(search: search, newestFirst: newestFirst, canPlay: model.configurationReady && !model.isGenerating) { text in
                        model.narrateText(text)
                    }
                    .id(model.savedForLaterID)
                } else if model.historyEntries.isEmpty && !favoritesOnly {
                    empty("还没有讲述", symbol: "waveform", description: "完成的讲述会自动保存在这里，随时可以继续收听或查看文字。")
                } else if entries.isEmpty {
                    empty(favoritesOnly && search.isEmpty ? "还没有收藏" : "没有找到相关讲述", symbol: favoritesOnly ? "star" : "magnifyingglass", description: favoritesOnly && search.isEmpty ? "点击列表或播放器中的星标。收藏不会被自动清理。" : "试试其他标题或内容关键词")
                } else {
                    ForEach(entries) { entry in
                        TerminalHistoryRow(
                            entry: entry, configuration: model.configuration,
                            isPlaying: model.selectedHistoryID == entry.id && player.isPlaying,
                            canPlay: model.configurationReady && !model.isGenerating, compact: true,
                            openDetail: { detailID = entry.id }, play: { model.replayHistory(entry) },
                            toggleFavorite: { model.toggleFavorite(entry) }
                        ) { size in
                            LucideArtworkView(name: entry.iconName, id: entry.id, size: size)
                        }
                        .padding(10)
                        .background(detailID == entry.id ? LibraryTheme.accent.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 10))
                        .contextMenu {
                            Button("播放") { model.replayHistory(entry) }
                            Button("查看文字") { detailID = entry.id }
                            Button("删除", role: .destructive) { deletion = entry }
                        }
                        Divider().padding(.leading, 78)
                    }
                }
            }.padding(24).padding(.bottom, 150)
        }
    }

    private var libraryAccess: some View {
        HStack(spacing: 12) {
            if search.isEmpty, continuation != nil {
                Text("继续收听").font(.title3.bold()).fixedSize()
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索标题或口播内容", text: $search)
                    .textFieldStyle(.plain).accessibilityLabel("搜索标题或口播内容")
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel("清除搜索")
                }
            }
            .padding(8).frame(minWidth: 140, maxWidth: 240)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            Button { model.refreshHistory() } label: { Image(systemName: "arrow.clockwise") }
                .help("刷新播客库").accessibilityLabel("刷新播客库")
        }
    }

    private func empty(_ title: String, symbol: String, description: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 38)).foregroundStyle(LibraryTheme.accent)
            Text(title).font(.title3.bold())
            Text(description).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(.vertical, 100)
    }

    private func metadata(_ entry: TerminalHistoryEntry) -> String {
        let persona = model.configuration?.personas.first { $0.id == entry.voice }?.name ?? entry.voice
        let duration = entry.durationLabel
        return "\(persona) · \(entry.statistics?.oralizedChars ?? entry.script.count) 字 · \(duration)"
    }

    private func playButton(_ entry: TerminalHistoryEntry) -> some View {
        let playing = model.selectedHistoryID == entry.id && player.isPlaying
        return Button { model.replayHistory(entry) } label: {
            TerminalHistoryPlaybackArtwork(size: 54, isPlaying: playing) {
                LucideArtworkView(name: entry.iconName, id: entry.id, size: 54)
            }
        }.buttonStyle(.plain)
            .disabled(!model.configurationReady || model.isGenerating)
            .accessibilityLabel("\(playing ? "暂停" : "播放") \(entry.readableTitle)")
    }

    private func detailView(_ entry: TerminalHistoryEntry) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { detailID = nil } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).help("返回播客库").accessibilityLabel("返回播客库")
                Picker("文字", selection: $original) {
                    Text("原文").tag(true)
                    Text("口播稿").tag(false)
                }.pickerStyle(.segmented).labelsHidden()
                Button { model.replayHistory(entry) } label: {
                    Image(systemName: model.selectedHistoryID == entry.id && player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.body.weight(.semibold))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .disabled(!model.configurationReady || model.isGenerating)
                    .help(model.selectedHistoryID == entry.id && player.isPlaying ? "暂停" : "播放")
                    .accessibilityLabel("\(model.selectedHistoryID == entry.id && player.isPlaying ? "暂停" : "播放") \(entry.readableTitle)")
            }.padding(20)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(entry.readableTitle).font(.title2.bold())
                    Text(metadata(entry)).font(.caption).foregroundStyle(.secondary)
                    if original {
                        if let text = entry.readableOriginalText { MarkdownDocumentView(markdown: text) }
                        else { Text("这条较早的录音未保存原文。").foregroundStyle(.secondary) }
                    } else {
                        Text(entry.script).font(.body).lineSpacing(7).textSelection(.enabled)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(24)
            }
        }.background(Color(nsColor: .textBackgroundColor))
    }
}
