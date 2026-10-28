import NarrasonTerminalCore
import SwiftUI
import UniformTypeIdentifiers

private enum ListeningTheme {
    static let accent = Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255)
    static let background = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let libraryBackground = Color(uiColor: .systemBackground)
}

struct ContentView: View {
    @ObservedObject var manager: NarrationManager
    @ObservedObject private var player: AudioPlaybackManager
    @State private var section = TerminalApplicationSection.library
    @StateObject private var readers: TerminalReaderEditorModel
    @ObservedObject private var settings = NarrasonSettings.shared
    @State private var keyboardVisible = false
    @Environment(\.scenePhase) private var scenePhase

    init(manager: NarrationManager) {
        self.manager = manager
        self.player = manager.player
        _readers = StateObject(wrappedValue: TerminalReaderEditorModel(
            serviceURL: manager.settings.serverURL ?? URL(string: "http://127.0.0.1:17831")!
        ) { [weak manager] in Task { await manager?.refreshPersonas() } })
    }

    var body: some View {
        TerminalApplicationShell(section: $section, isPlaying: player.isPlaying) {
            TerminalApplicationBrand(status: connectionStatus, description: connectionDescription)
        } actions: {
            EmptyView()
        } library: {
            NarrationLibrary(manager: manager)
        } readers: {
            IOSReaderManagementView(store: readers, manager: manager)
        } settings: {
            NarrasonSettingsPage(manager: manager)
        } player: {
            if !keyboardVisible {
                FloatingNarrationPlayer(manager: manager)
                    .frame(maxWidth: 440)
                    .shadow(color: .black.opacity(0.12), radius: 16, y: 5)
            }
        }
        .overlay(alignment: .top) {
            if manager.resolvingSharedLinks > 0 {
                ProgressView("正在提取正文…")
                    .padding(12)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 8)
                    .accessibilityLabel("正在提取正文，完成后继续操作")
            }
        }
        .background(ListeningTheme.libraryBackground)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardVisible = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardVisible = false }
        .onReceive(manager.player.$isPlaying) { if $0 { readers.stopPreview() } }
        .onChange(of: section) { _, section in
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            if section == .library { manager.refreshHistory() }
        }
        .onChange(of: manager.savedForLaterID) { _, id in
            if id != nil { section = .library }
        }
        .tint(ListeningTheme.accent)
        .alert("历史记录", isPresented: Binding(
            get: { manager.historyError != nil },
            set: { if !$0 { manager.historyError = nil } }
        )) {
            Button("好", role: .cancel) { manager.historyError = nil }
        } message: { Text(manager.historyError ?? "") }
        .alert("剪贴板操作失败", isPresented: Binding(
            get: { manager.clipboardNarrationError != nil },
            set: { if !$0 { manager.clipboardNarrationError = nil } }
        )) {
            Button("好", role: .cancel) { manager.clipboardNarrationError = nil }
        } message: { Text(manager.clipboardNarrationError ?? "") }
        .onAppear { manager.refreshHistory() }
        .task(id: settings.serverURL) {
            while !Task.isCancelled {
                await manager.refreshPersonas()
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                manager.refreshHistory()
                Task { await manager.testConnection(showError: false) }
            }
        }
    }

    private var connectionStatus: TerminalConnectionStatus {
        switch manager.connectionState {
        case .disconnected: .disconnected
        case .connecting: .checking
        case .connected: manager.serviceConfigured ? .connected : .checking
        }
    }

    private var connectionDescription: String {
        if manager.connectionState == .connected, !manager.serviceConfigured {
            return "服务已连接，配置未完成"
        }
        return manager.connectionState.label
    }

}

private struct NarrationLibrary: View {
    @ObservedObject var manager: NarrationManager
    @ObservedObject private var player: AudioPlaybackManager
    @State private var search = ""
    @State private var newestFirst = true
    @State private var scope: TerminalLibraryScope = .recent
    private var favoritesOnly: Bool { scope == .favorites }
    @State private var detailID: UUID?
    @State private var path: [UUID] = []
    @State private var selectedText = HistoryTextTab.original
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    init(manager: NarrationManager) {
        self.manager = manager
        self.player = manager.player
        _scope = State(initialValue: manager.savedForLaterID == nil ? .recent : .listenLater)
    }

    private var entries: [TerminalHistoryEntry] {
        TerminalLibraryBrowsing.entries(manager.historyEntries, search: search, newestFirst: newestFirst, favoritesOnly: favoritesOnly)
    }

    var body: some View {
        GeometryReader { geometry in
            let split = horizontalSizeClass == .regular && geometry.size.width >= 900
            HStack(spacing: 0) {
                NavigationStack(path: $path) {
                    libraryList(split: split)
                        .navigationDestination(for: UUID.self) { id in
                            if let entry = manager.historyEntries.first(where: { $0.id == id }) {
                                HistoryEpisodeDetail(entry: entry, manager: manager, selectedText: $selectedText) {
                                    path = []
                                    detailID = nil
                                }
                            }
                        }
                }
                .frame(maxWidth: split ? 380 : .infinity)
                if split {
                    Divider()
                    NavigationStack {
                        if let entry = manager.historyEntries.first(where: { $0.id == detailID }) {
                            HistoryEpisodeDetail(entry: entry, manager: manager, selectedText: $selectedText) {
                                detailID = nil
                            }
                                .id(entry.id)
                        } else {
                            ContentUnavailableView("选择一段讲述", systemImage: "text.book.closed", description: Text("在左侧打开记录，查看原文与口播稿。"))
                                .safeAreaPadding(.bottom, 170)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .onChange(of: manager.savedForLaterID) { _, id in
                if id != nil { scope = .listenLater }
            }
            .onChange(of: split) { _, wide in
                path = wide ? [] : detailID.map { [$0] } ?? []
            }
            .onChange(of: path) { _, path in
                if !split && path.isEmpty { detailID = nil }
            }
            .onChange(of: manager.historyEntries.map(\.id)) { _, ids in
                if let detailID, !ids.contains(detailID) { self.detailID = nil; path = [] }
            }
        }
    }

    private func openDetail(_ entry: TerminalHistoryEntry, split: Bool) {
        if detailID != entry.id { selectedText = .original }
        detailID = entry.id
        if !split { path = [entry.id] }
    }

    private func libraryList(split: Bool) -> some View {
        List {
            librarySearch
                .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 12, trailing: 20))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            if search.isEmpty, let latest = TerminalLibraryBrowsing.continuation(in: manager.historyEntries, selectedID: manager.selectedHistoryID) {
                Section {
                    sectionHeader("继续收听")
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 12, trailing: 20))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    recentEpisode(latest, split: split)
                        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 22, trailing: 20))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            }
            Section {
                episodeListHeading
                    .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 10, trailing: 20))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                if scope == .listenLater {
                    TerminalListenLaterList(search: search, newestFirst: newestFirst, canPlay: true) { text in
                        Task { do { try await manager.start(text: text) } catch { manager.historyError = error.localizedDescription } }
                    }
                    .id(manager.savedForLaterID)
                } else if manager.historyEntries.isEmpty && !favoritesOnly {
                    emptyLibrary
                } else if entries.isEmpty {
                    ContentUnavailableView(favoritesOnly && search.isEmpty ? "还没有收藏" : "没有找到相关讲述",
                        systemImage: favoritesOnly ? "star" : "magnifyingglass",
                        description: Text(favoritesOnly && search.isEmpty ? "点击列表或播放器中的星标，把讲述加入收藏夹。收藏不会被自动清理。" : "试试其他标题或内容关键词"))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(entries) { entry in
                        HistoryEpisodeRow(
                            entry: entry,
                            selected: manager.selectedHistoryID == entry.id,
                            isPlaying: player.isPlaying,
                            manager: manager,
                            openDetail: { openDetail(entry, split: split) }
                        )
                        .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 16))
                        .listRowBackground(split && detailID == entry.id ? ListeningTheme.accent.opacity(0.06) : ListeningTheme.libraryBackground)
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(ListeningTheme.libraryBackground)
        .toolbar(.hidden, for: .navigationBar)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .scrollDismissesKeyboard(.interactively)
        .safeAreaPadding(.bottom, 170)
    }

    private var librarySearch: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索标题或口播内容", text: $search)
                .accessibilityLabel("搜索标题或口播内容")
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).accessibilityLabel("清除搜索")
            }
        }
        .padding(10)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
    }

    private var episodeListHeading: some View {
        HStack(spacing: 8) {
            TerminalLibraryScopePicker(scope: $scope)
                .frame(maxWidth: 300)
            Text("\(entries.count)")
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                .accessibilityLabel("\(entries.count) 条讲述")
                .opacity(scope == .listenLater ? 0 : 1)
                .accessibilityHidden(scope == .listenLater)
            Spacer(minLength: 0)
            Menu {
                Picker("排列顺序", selection: $newestFirst) {
                    Text("最新在前").tag(true)
                    Text("最早在前").tag(false)
                }
            } label: {
                Label(newestFirst ? "最新在前" : "最早在前", systemImage: "arrow.up.arrow.down")
                    .font(.caption.weight(.medium)).fixedSize()
            }
        }
    }

    private var emptyLibrary: some View {
        ContentUnavailableView {
            Label("还没有讲述", systemImage: "waveform")
        } description: {
            Text("完成的讲述会自动保存在这里，随时可以继续收听或查看文字。")
        } actions: {
            Text("复制文字后运行「Narrate with Narrason」快捷指令即可开始。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 72)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private var emptySearch: some View {
        ContentUnavailableView("没有找到相关讲述", systemImage: "magnifyingglass", description: Text("试试其他标题或内容关键词"))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 72)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.title3.bold())
            .foregroundStyle(.primary)
            .textCase(nil)
            .padding(.leading, 4)
    }

    private func recentEpisode(_ entry: TerminalHistoryEntry, split: Bool) -> some View {
        HStack(spacing: 16) {
            Button { manager.replayHistory(entry) } label: {
                TerminalPersonaAvatar(avatar: entry.playerIdentity.avatar(in: manager.configuration), size: split ? 76 : 118)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: manager.selectedHistoryID == entry.id && player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(ListeningTheme.accent)
                            .frame(width: 34, height: 34)
                            .background(.white, in: Circle())
                            .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
                            .padding(7)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("播放 \(entry.readableTitle)")

            Button { openDetail(entry, split: split) } label: {
                VStack(alignment: .leading, spacing: 7) {
                    Text(entry.readableTitle)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    Text(entry.script)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            Text("\(entry.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(entry.sourceTerminalLabel)")
                            Spacer(minLength: 8)
                            Text("\(entry.statistics?.oralizedChars ?? entry.script.count) 字 · \(entry.durationLabel)")
                        }.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(entry.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(entry.sourceTerminalLabel)")
                            Text("\(entry.statistics?.oralizedChars ?? entry.script.count) 字 · \(entry.durationLabel)")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("打开 \(entry.readableTitle) 的文字详情")
        }
    }
}

private struct HistoryEpisodeRow: View {
    let entry: TerminalHistoryEntry
    let selected: Bool
    let isPlaying: Bool
    @ObservedObject var manager: NarrationManager

    let openDetail: () -> Void

    var body: some View {
        TerminalHistoryRow(
            entry: entry, configuration: manager.configuration,
            isPlaying: selected && isPlaying,
            openDetail: openDetail, play: { manager.replayHistory(entry) },
            toggleFavorite: { manager.toggleFavorite(entry) }
        ) { size in
            EpisodeArtwork(entry: entry, size: size)
        }
        .accessibilityElement(children: .contain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                manager.deleteHistory(entry)
            } label: {
                Label("删除", systemImage: "trash")
            }
            .accessibilityLabel("删除 \(entry.readableTitle)")
        }
    }
}

private struct EpisodeArtwork: View {
    let entry: TerminalHistoryEntry
    let size: CGFloat
    var body: some View {
        LucideArtworkView(name: entry.iconName, id: entry.id, size: size)
    }
}

private enum HistoryTextTab: String, CaseIterable, Identifiable {
    case original = "原文"
    case script = "口播稿"

    var id: Self { self }
}

private struct MarkdownDocumentView: View {
    let markdown: String

    private var blocks: [MarkdownBlock] {
        MarkdownDocumentParser.blocks(from: markdown)
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 16) {
            ForEach(blocks) { block in
                MarkdownBlockView(block: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
}

private struct MarkdownBlockView: View {
    let block: MarkdownBlock

    var body: some View {
        Group {
            switch block.kind {
            case let .heading(level, text):
                MarkdownInlineText(text)
                    .font(headingFont(for: level))
                    .padding(.top, level <= 2 ? 8 : 0)
            case let .paragraph(text):
                MarkdownInlineText(text)
                    .font(.body)
                    .lineSpacing(7)
            case let .list(items):
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(items) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 9) {
                            Text(item.marker)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(ListeningTheme.accent)
                                .frame(minWidth: item.isOrdered ? 22 : 12, alignment: .trailing)
                            MarkdownInlineText(item.text)
                                .font(.body)
                                .lineSpacing(5)
                        }
                        .padding(.leading, CGFloat(item.indentation) * 14)
                    }
                }
            case let .quote(text):
                HStack(alignment: .top, spacing: 12) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(ListeningTheme.accent)
                        .frame(width: 3)
                    MarkdownInlineText(text)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .lineSpacing(6)
                }
                .padding(.vertical, 4)
                .padding(.leading, 2)
            case let .code(source, language):
                VStack(alignment: .leading, spacing: 8) {
                    if let language, !language.isEmpty {
                        Text(language.uppercased())
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(source)
                            .font(.system(.footnote, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
                .padding(14)
                .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            case .divider:
                Rectangle()
                    .fill(ListeningTheme.accent.opacity(0.18))
                    .frame(height: 1)
                    .padding(.vertical, 7)
            case let .table(headers, rows):
                MarkdownTable(headers: headers, rows: rows)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func headingFont(for level: Int) -> Font {
        switch level {
        case 1: .title2.bold()
        case 2: .title3.bold()
        case 3: .headline
        default: .subheadline.weight(.semibold)
        }
    }
}

private struct MarkdownTable: View {
    let headers: [String]
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                tableRow(headers, header: true)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    Divider()
                    tableRow(row, header: false)
                }
            }
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(ListeningTheme.accent.opacity(0.12), lineWidth: 1)
            }
        }
    }

    private func tableRow(_ cells: [String], header: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(cells.enumerated()), id: \.offset) { index, cell in
                MarkdownInlineText(cell)
                    .font(header ? .subheadline.weight(.semibold) : .subheadline)
                    .frame(minWidth: 116, maxWidth: 180, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(header ? ListeningTheme.accent.opacity(0.08) : .clear)
                if index < cells.count - 1 {
                    Divider().frame(minHeight: 40)
                }
            }
        }
    }
}

private struct MarkdownInlineText: View {
    let source: String

    init(_ source: String) {
        self.source = source
    }

    private var attributed: AttributedString {
        (try? AttributedString(markdown: source)) ?? AttributedString(source)
    }

    var body: some View {
        Text(attributed)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MarkdownBlock: Identifiable {
    enum Kind {
        case heading(level: Int, text: String)
        case paragraph(String)
        case list([MarkdownListItem])
        case quote(String)
        case code(source: String, language: String?)
        case divider
        case table(headers: [String], rows: [[String]])
    }

    let id: Int
    let kind: Kind
}

private struct MarkdownListItem: Identifiable {
    let id: Int
    let marker: String
    let text: String
    let indentation: Int
    let isOrdered: Bool
}

private enum MarkdownDocumentParser {
    static func blocks(from markdown: String) -> [MarkdownBlock] {
        let lines = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var result: [MarkdownBlock] = []
        var index = 0

        func append(_ kind: MarkdownBlock.Kind) {
            result.append(MarkdownBlock(id: result.count, kind: kind))
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                index += 1
                continue
            }

            if trimmed.hasPrefix("```") {
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                index += 1
                var code: [String] = []
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[index])
                    index += 1
                }
                if index < lines.count { index += 1 }
                append(.code(source: code.joined(separator: "\n"), language: language.isEmpty ? nil : language))
                continue
            }

            if let heading = heading(in: trimmed) {
                append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            if isDivider(trimmed) {
                append(.divider)
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                var quote: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    quote.append(String(candidate.dropFirst()).trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                append(.quote(quote.joined(separator: "\n")))
                continue
            }

            if isTableStart(lines, at: index) {
                let headers = tableCells(in: lines[index])
                index += 2 // Skip the separator row.
                var rows: [[String]] = []
                while index < lines.count, lines[index].contains("|"), !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                    rows.append(tableCells(in: lines[index]))
                    index += 1
                }
                append(.table(headers: headers, rows: rows))
                continue
            }

            if listItem(in: line, id: 0) != nil {
                var items: [MarkdownListItem] = []
                while index < lines.count, let item = listItem(in: lines[index], id: items.count) {
                    items.append(item)
                    index += 1
                }
                append(.list(items))
                continue
            }

            var paragraph: [String] = []
            while index < lines.count {
                let candidate = lines[index]
                let candidateTrimmed = candidate.trimmingCharacters(in: .whitespaces)
                if candidateTrimmed.isEmpty || (!paragraph.isEmpty && startsNewBlock(lines, at: index)) {
                    break
                }
                paragraph.append(candidate)
                index += 1
            }
            append(.paragraph(paragraph.joined(separator: "\n")))
        }
        return result.isEmpty ? [MarkdownBlock(id: 0, kind: .paragraph(markdown))] : result
    }

    private static func startsNewBlock(_ lines: [String], at index: Int) -> Bool {
        let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("```")
            || heading(in: trimmed) != nil
            || isDivider(trimmed)
            || trimmed.hasPrefix(">")
            || isTableStart(lines, at: index)
            || listItem(in: lines[index], id: 0) != nil
    }

    private static func heading(in line: String) -> (level: Int, text: String)? {
        let count = line.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(count) else { return nil }
        let afterHashes = line.dropFirst(count)
        guard afterHashes.first == " " else { return nil }
        return (count, afterHashes.dropFirst().trimmingCharacters(in: .whitespaces))
    }

    private static func isDivider(_ line: String) -> Bool {
        let stripped = line.replacingOccurrences(of: " ", with: "")
        return stripped.count >= 3 && Set(stripped).count == 1 && ["-", "*", "_"].contains(stripped.first)
    }

    private static func isTableStart(_ lines: [String], at index: Int) -> Bool {
        guard index + 1 < lines.count, lines[index].contains("|") else { return false }
        let separator = lines[index + 1]
            .replacingOccurrences(of: "|", with: "")
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: " ", with: "")
        return !separator.isEmpty && Set(separator) == ["-"]
    }

    private static func tableCells(in line: String) -> [String] {
        var row = line.trimmingCharacters(in: .whitespaces)
        if row.hasPrefix("|") { row.removeFirst() }
        if row.hasSuffix("|") { row.removeLast() }
        return row.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func listItem(in line: String, id: Int) -> MarkdownListItem? {
        let indentation = line.prefix(while: { $0 == " " || $0 == "\t" }).count
        let content = line.trimmingCharacters(in: .whitespaces)
        if let marker = content.first, ["-", "*", "+"].contains(marker), content.dropFirst().first == " " {
            return MarkdownListItem(
                id: id,
                marker: "•",
                text: String(content.dropFirst(2)),
                indentation: indentation / 2,
                isOrdered: false
            )
        }
        guard let dot = content.firstIndex(of: "."), dot > content.startIndex else { return nil }
        let number = content[..<dot]
        guard number.allSatisfy(\.isNumber) else { return nil }
        let afterDot = content.index(after: dot)
        guard afterDot < content.endIndex, content[afterDot] == " " else { return nil }
        return MarkdownListItem(
            id: id,
            marker: "\(number).",
            text: String(content[content.index(after: afterDot)...]),
            indentation: indentation / 2,
            isOrdered: true
        )
    }
}

private struct HistoryEpisodeDetail: View {
    let entry: TerminalHistoryEntry
    @ObservedObject var manager: NarrationManager
    @Binding var selectedText: HistoryTextTab
    let onBack: () -> Void
    @ObservedObject private var player: AudioPlaybackManager

    init(entry: TerminalHistoryEntry, manager: NarrationManager, selectedText: Binding<HistoryTextTab>, onBack: @escaping () -> Void) {
        self.entry = entry
        self.manager = manager
        _selectedText = selectedText
        self.onBack = onBack
        self.player = manager.player
    }

    private var currentText: String {
        switch selectedText {
        case .original:
            entry.readableOriginalText ?? "这条较早的记录只保存了音频与口播稿，未保留原文。"
        case .script:
            entry.script
        }
    }

    private var persona: String {
        manager.personas.first(where: { $0.id == entry.voice })?.name ?? entry.voice
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回播客库")
                Picker("文字", selection: $selectedText) {
                    ForEach(HistoryTextTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }.pickerStyle(.segmented).labelsHidden()
                Button {
                    if manager.selectedHistoryID == entry.id, player.isLoaded {
                        manager.togglePlayback()
                    } else {
                        manager.replayHistory(entry)
                    }
                } label: {
                    Image(systemName: manager.selectedHistoryID == entry.id && player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(manager.selectedHistoryID == entry.id && player.isPlaying ? "暂停" : "播放") \(entry.readableTitle)")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(entry.readableTitle).font(.title2.bold())
                    Text("\(persona) · \(entry.statistics?.oralizedChars ?? entry.script.count) 字 · \(entry.durationLabel)")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("\(entry.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(entry.sourceTerminalLabel)")
                        .font(.caption).foregroundStyle(.secondary)
                    if selectedText == .original {
                        MarkdownDocumentView(markdown: currentText)
                    } else {
                        Text(currentText)
                            .font(.body)
                            .lineSpacing(7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
                .padding(.bottom, 170)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
        .background(ListeningTheme.libraryBackground)
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct FloatingNarrationPlayer: View {
    @ObservedObject var manager: NarrationManager
    @ObservedObject private var player: AudioPlaybackManager

    init(manager: NarrationManager) {
        self.manager = manager
        self.player = manager.player
    }

    var body: some View {
        TerminalNarrationPlayer(
            title: manager.playbackTitle, identity: manager.playerIdentity, configuration: manager.configuration,
            characterCounts: manager.characterCountsText,
            currentTime: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }),
            duration: player.duration, isPlaying: player.isPlaying,
            canPlay: player.isLoaded, canStop: player.hasActivePlayback || manager.state != .idle,
            canSeek: player.isSeekable,
            togglePlayback: manager.togglePlayback,
            stop: manager.stopPlayback, skip: { player.skip(by: $0) },
            isFavorite: manager.playerIsFavorite, canFavorite: player.isLoaded,
            toggleFavorite: manager.togglePlayerFavorite
        )
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
        .modifier(PlayerGlassSurface())
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
        .accessibilityIdentifier("floatingPlayer")
    }

}

private struct NarrasonSettingsPage: View {
    @ObservedObject var manager: NarrationManager
    @ObservedObject private var settings = NarrasonSettings.shared
    @Environment(\.openURL) private var openURL
    @State private var isChoosingHistoryFolder = false
    @State private var historyFolderName = TerminalHistoryStore.selectedFolderName
    @FocusState private var serverFieldFocused: Bool

    init(manager: NarrationManager) {
        self.manager = manager
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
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
                                Task {
                                    await manager.testConnection()
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "network")
                                        .font(.caption)
                                    Text("测试连接")
                                    if manager.isTestingConnection {
                                        ProgressView()
                                            .controlSize(.small)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Self.accent)
                            .disabled(manager.isTestingConnection)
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
                            .disabled(manager.isTestingConnection || settings.serverURL == nil)
                            .accessibilityIdentifier("openConfiguration")
                        }
                    }

                    Section {
                        LabeledContent("当前文件夹", value: historyFolderName ?? "未选择 · 暂存本机")
                        HStack(spacing: 12) {
                            Button("Narrason（默认）") {
                                do {
                                    try TerminalHistoryStore.selectDefaultICloudFolder()
                                    historyFolderName = TerminalHistoryStore.selectedFolderName
                                    manager.refreshHistory()
                                } catch {
                                    manager.historyError = error.localizedDescription
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("selectDefaultHistoryFolder")

                            Button("其他…") { isChoosingHistoryFolder = true }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("selectOtherHistoryFolder")
                        }
                    } header: {
                        Text("历史存储")
                    } footer: {
                        Text("Narrason 使用 App 的共享 iCloud 文件夹；选择“其他”后，iPhone、iPad 与 Mac 需分别授权同一文件夹。切换时会合并旧位置及本机记录。")
                    }

                    Section {
                        TerminalHistorySettingsView(
                            refreshKey: (historyFolderName ?? "local") + manager.historyEntries.map { $0.id.uuidString }.joined(),
                            protectedEntryID: manager.state == .idle ? nil : manager.selectedHistoryID,
                            onLibraryChanged: { manager.refreshHistory() }
                        )
                        .id(historyFolderName)
                    }

                    Section("关于") {
                        LabeledContent("版本", value: appVersion)
                    }
                }
                .scrollDismissesKeyboard(.immediately)
                .scrollContentBackground(.hidden)
                .frame(maxWidth: 820)
            }
            .frame(maxWidth: .infinity)
            .background(ListeningTheme.background)
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { historyFolderName = TerminalHistoryStore.selectedFolderName }
            .task { await manager.refreshPersonas() }
            .safeAreaPadding(.bottom, 170)
            .tint(Self.accent)
            .fileImporter(isPresented: $isChoosingHistoryFolder, allowedContentTypes: [.folder]) { result in
                do {
                    let folder = try result.get()
                    try TerminalHistoryStore.selectFolder(folder)
                    historyFolderName = TerminalHistoryStore.selectedFolderName
                    try TerminalHistoryStore().importLocalHistory()
                    manager.refreshHistory()
                } catch {
                    manager.historyError = error.localizedDescription
                }
            }
            .fileDialogDefaultDirectory(TerminalHistoryStore.historyFolderPickerStartDirectory)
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

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.0"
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
        case .disconnected: .red
        case .connecting: .orange
        case .connected: .green
        }
    }
}

#Preview {
    ContentView(manager: .shared)
}

private struct PlayerGlassSurface: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        } else {
            content.background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }
}
