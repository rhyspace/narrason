import NarrasonTerminalCore
import SwiftUI

private enum ListeningTheme {
    static let accent = Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255)
    static let background = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
}

struct ContentView: View {
    @ObservedObject var manager: NarrationManager
    @State private var selectedTab = ListeningTab.history

    private enum ListeningTab { case history, settings }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("历史", systemImage: "square.stack.fill", value: ListeningTab.history) {
                NarrationLibrary(manager: manager)
            }
            Tab("设置", systemImage: "slider.horizontal.3", value: ListeningTab.settings) {
                NarrasonSettingsPage(manager: manager)
            }
        }
        .tint(ListeningTheme.accent)
        .alert("历史记录", isPresented: Binding(
            get: { manager.historyError != nil },
            set: { if !$0 { manager.historyError = nil } }
        )) {
            Button("好", role: .cancel) { manager.historyError = nil }
        } message: { Text(manager.historyError ?? "") }
    }
}

private struct NarrationLibrary: View {
    @ObservedObject var manager: NarrationManager
    @State private var search = ""
    @State private var newestFirst = true

    private var entries: [TerminalHistoryEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = manager.historyEntries.filter {
            query.isEmpty || $0.title.localizedStandardContains(query) || $0.script.localizedStandardContains(query)
        }
        return newestFirst ? matches : Array(matches.reversed())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    HStack(spacing: 8) {
                        Image("NarrasonMark").resizable().scaledToFit().frame(width: 24, height: 24)
                        Text("NARRASON").font(.caption.weight(.semibold)).tracking(2)
                        Spacer()
                        Text("本地声音库").font(.caption).foregroundStyle(.secondary)
                    }
                    if manager.historyEntries.isEmpty {
                        emptyLibrary
                    } else {
                        if search.isEmpty, let latest = manager.historyEntries.first {
                            featured(latest)
                        }
                        HStack {
                            Text("全部讲述").font(.title3.bold())
                            Text("\(entries.count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            Spacer()
                            Menu {
                                Picker("排列顺序", selection: $newestFirst) {
                                    Text("最新在前").tag(true)
                                    Text("最早在前").tag(false)
                                }
                            } label: {
                                Label(newestFirst ? "最新在前" : "最早在前", systemImage: "arrow.up.arrow.down")
                                    .font(.caption.weight(.medium))
                            }
                        }
                        if entries.isEmpty {
                            ContentUnavailableView("没有找到相关讲述", systemImage: "magnifyingglass", description: Text("试试其他标题或内容关键词"))
                        }
                        ForEach(entries) { entry in
                            HistoryEpisodeRow(entry: entry,
                                persona: manager.personas.first(where: { $0.id == entry.voice })?.name ?? entry.voice,
                                selected: manager.selectedHistoryID == entry.id) {
                                manager.replayHistory(entry)
                            }
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(ListeningTheme.background)
            .navigationTitle("听过，还想听")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索标题或口播内容")
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) { FloatingNarrationPlayer(manager: manager) }
        }
    }

    private var emptyLibrary: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 18) {
                Image("NarrasonMark").resizable().scaledToFit().frame(width: 72, height: 72)
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
                Text("让文字成为声音，\n把喜欢的留下来。")
                    .font(.title2.bold()).lineSpacing(5)
                Text("每一次讲述，都会成为你的声音收藏。")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.85))
            }
            .foregroundStyle(.white)
            .padding(26)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [ListeningTheme.accent, Color(red: 0.32, green: 0.25, blue: 0.68)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 28))

            VStack(alignment: .leading, spacing: 14) {
                Text("开始你的第一段讲述").font(.headline)
                Label("复制想听的文字", systemImage: "document.on.clipboard")
                Label("运行「Narrate with Narrason」快捷指令", systemImage: "bolt")
                Label("生成完成后，在这里离线重听", systemImage: "arrow.down.circle")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
        }
    }

    private func featured(_ entry: TerminalHistoryEntry) -> some View {
        Button { manager.replayHistory(entry) } label: {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("最近生成").font(.caption.weight(.semibold)).tracking(1)
                    Spacer()
                    Image("NarrasonMark").resizable().scaledToFit().frame(width: 46, height: 46)
                }
                Text(entry.title).font(.title2.bold()).lineLimit(3).multilineTextAlignment(.leading)
                Text(entry.script).font(.subheadline).lineLimit(2).multilineTextAlignment(.leading)
                    .foregroundStyle(.white.opacity(0.8))
                HStack {
                    Text(entry.createdAt.formatted(date: .abbreviated, time: .omitted)).font(.caption)
                    Spacer()
                    Label("再听一次", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.white.opacity(0.18), in: Capsule())
                }
            }
            .foregroundStyle(.white)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [ListeningTheme.accent, Color(red: 0.32, green: 0.25, blue: 0.68)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 28))
        }.buttonStyle(.plain)
    }
}

private struct HistoryEpisodeRow: View {
    let entry: TerminalHistoryEntry
    let persona: String
    let selected: Bool
    let play: () -> Void

    var body: some View {
        Button(action: play) {
            HStack(alignment: .top, spacing: 14) {
                Image("NarrasonMark").resizable().scaledToFit()
                    .frame(width: 38, height: 38).padding(12)
                    .background(ListeningTheme.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 18))
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption2).foregroundStyle(.secondary)
                    Text(entry.title).font(.headline).lineLimit(2).foregroundStyle(.primary)
                    HStack(spacing: 6) {
                        Text(persona).lineLimit(1)
                        Text("·")
                        Text("\(entry.statistics?.oralizedChars ?? entry.script.count) 字")
                        Spacer(minLength: 0)
                        Image(systemName: selected ? "speaker.wave.2.fill" : "play.circle.fill")
                            .font(.title3).foregroundStyle(ListeningTheme.accent)
                    }.font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(14)
            .background(ListeningTheme.surface, in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(ListeningTheme.accent.opacity(selected ? 0.45 : 0), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("播放 \(entry.title)")
    }
}

private struct FloatingNarrationPlayer: View {
    @ObservedObject var manager: NarrationManager
    @ObservedObject private var player: AudioPlaybackManager

    init(manager: NarrationManager) {
        self.manager = manager
        self.player = manager.player
    }

    private var status: String {
        if player.isLoaded, !player.isPlaying, manager.state == .finished { return "播放完成 · 点按重听" }
        if player.isLoaded { return player.isPlaying ? "正在播放" : "已暂停 · 点按继续" }
        return manager.state == .idle ? "选择一段讲述，随时开始听" : manager.state.label
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Image("NarrasonMark").resizable().scaledToFit().frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 4) {
                    Text(manager.playbackTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(status).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Button { manager.togglePlayback() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.body.weight(.semibold)).frame(width: 44, height: 44)
                        .foregroundStyle(.white)
                        .background(ListeningTheme.accent.opacity(player.isLoaded ? 1 : 0.4), in: Circle())
                }
                .disabled(!player.isLoaded)
                .accessibilityLabel(player.isPlaying ? "暂停播放" : "继续播放")
                Button { manager.stopPlayback() } label: {
                    Image(systemName: "stop.fill").font(.caption).frame(width: 32, height: 44)
                }
                .disabled(!player.hasActivePlayback && manager.state == .idle)
                .accessibilityLabel("停止播放")
            }
            HStack {
                Text(manager.characterCountsText)
                Spacer()
                Text("\(time(player.currentTime)) / \(time(player.duration))")
            }.font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button { player.skip(by: -15) } label: {
                    Image(systemName: "gobackward.15").frame(width: 32, height: 32)
                }.disabled(!player.isSeekable).accessibilityLabel("后退 15 秒")
                Slider(value: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }), in: 0...max(player.duration, 1))
                    .disabled(!player.isSeekable).accessibilityLabel("播放进度")
                Button { player.skip(by: 15) } label: {
                    Image(systemName: "goforward.15").frame(width: 32, height: 32)
                }.disabled(!player.isSeekable).accessibilityLabel("前进 15 秒")
            }.font(.subheadline)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26))
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(ListeningTheme.accent.opacity(0.12), lineWidth: 1))
        .shadow(color: ListeningTheme.accent.opacity(0.12), radius: 16, y: 4)
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
        .accessibilityIdentifier("floatingPlayer")
    }

    private func time(_ value: TimeInterval) -> String {
        guard value.isFinite, value >= 0 else { return "0:00" }
        let seconds = Int(value)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

private struct NarrasonSettingsPage: View {
    @ObservedObject var manager: NarrationManager
    @ObservedObject private var settings = NarrasonSettings.shared
    @Environment(\.openURL) private var openURL
    @State private var isTesting = false
    @FocusState private var serverFieldFocused: Bool

    init(manager: NarrationManager) {
        self.manager = manager
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                appHeader

                Form {
                    Section("服务") {
                        TextField("https://narrason.tailnet.ts.net", text: $settings.serverAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .focused($serverFieldFocused)
                            .accessibilityLabel("Server Address")

                        HStack(spacing: 12) {
                            Button {
                                serverFieldFocused = false
                                isTesting = true
                                Task {
                                    await manager.testConnection()
                                    isTesting = false
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "network")
                                        .font(.caption)
                                    Text("测试连接")
                                    if isTesting {
                                        ProgressView()
                                            .controlSize(.small)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Self.accent)
                            .disabled(isTesting)
                            .accessibilityIdentifier("testConnection")

                            Button {
                                serverFieldFocused = false
                                if let url = settings.serverURL {
                                    openURL(url)
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Spacer(minLength: 0)
                                    Image(systemName: "safari")
                                    Text("前往配置")
                                }
                                .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Self.accent)
                            .disabled(isTesting || settings.serverURL == nil)
                            .accessibilityIdentifier("openConfiguration")
                        }
                    }

                    Section("讲述") {
                        HStack(spacing: 6) {
                            settingMenu("人物", selectedPersonaName) {
                                ForEach(manager.personas) { persona in
                                    Button(persona.name) { settings.selectedPersonaId = persona.id }
                                }
                            }
                            settingMenu("压缩", NarrasonTerminalContract.compressionLabel(settings.compressionRatio)) {
                                ForEach(NarrasonTerminalContract.compressionOptions, id: \.value) { option in
                                    Button(option.label) { settings.compressionRatio = option.value }
                                }
                            }
                            settingMenu("语速", NarrasonTerminalContract.speedLabel(settings.speed)) {
                                ForEach(NarrasonTerminalContract.speedOptions, id: \.value) { option in
                                    Button(option.label) { settings.speed = option.value }
                                }
                            }
                        }
                        .buttonStyle(.borderless)
                    }

                    Section("关于") {
                        LabeledContent("版本", value: appVersion)
                    }
                }
                .scrollDismissesKeyboard(.immediately)
                .scrollContentBackground(.hidden)
            }
            .background(ListeningTheme.background)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .safeAreaInset(edge: .bottom, spacing: 0) { FloatingNarrationPlayer(manager: manager) }
            .tint(Self.accent)
            .alert("连接失败", isPresented: Binding(
                get: { manager.connectionTestError != nil },
                set: { if !$0 { manager.connectionTestError = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(manager.connectionTestError ?? "")
            }
        }
    }

    private var appHeader: some View {
        HStack(spacing: 12) {
            Image("NarrasonMark")
                .resizable()
                .scaledToFit()
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text("Narrason")
                    .font(.title3.weight(.semibold))
                Label(manager.connectionState.label, systemImage: manager.connectionState.symbol)
                    .font(.caption)
                    .foregroundStyle(manager.connectionState.color)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }


    private func settingMenu<Content: View>(_ title: String, _ value: String, @ViewBuilder content: () -> Content) -> some View {
        Menu(content: content) {
            HStack(spacing: 2) {
                Text("\(title)：\(value)")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity)
    }

    private var selectedPersonaName: String {
        manager.personas.first(where: { $0.id == settings.selectedPersonaId })?.name ?? "等待服务"
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    private static let accent = ListeningTheme.accent
}

private extension WebSocketConnectionState {
    var label: String {
        switch self {
        case .disconnected: "未连接"
        case .connecting: "连接中"
        case .connected: "已连接"
        }
    }

    var symbol: String {
        switch self {
        case .disconnected: "circle"
        case .connecting: "circle.dotted"
        case .connected: "checkmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .disconnected: .secondary
        case .connecting: .orange
        case .connected: .green
        }
    }
}

#Preview {
    ContentView(manager: .shared)
}
