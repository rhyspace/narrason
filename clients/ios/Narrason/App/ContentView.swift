import NarrasonTerminalCore
import SwiftUI

private enum ListeningTheme {
    static let accent = Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255)
    static let background = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let libraryBackground = Color(uiColor: .systemBackground)
}

struct ContentView: View {
    @ObservedObject var manager: NarrationManager
    @State private var selectedTab = ListeningTab.history
    @Environment(\.scenePhase) private var scenePhase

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
        .onAppear { manager.refreshHistory() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { manager.refreshHistory() }
        }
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
                || ($0.originalText?.localizedStandardContains(query) ?? false)
        }
        return newestFirst ? matches : Array(matches.reversed())
    }

    var body: some View {
        NavigationStack {
            List {
                if manager.historyEntries.isEmpty {
                    Section { emptyLibrary }
                } else if entries.isEmpty {
                    Section { emptySearch }
                } else {
                    if search.isEmpty, let latest = manager.historyEntries.first {
                        Section {
                            recentEpisode(latest)
                                .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 22, trailing: 20))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        } header: {
                            sectionHeader("继续收听")
                        }
                    }

                    Section {
                        ForEach(entries) { entry in
                            HistoryEpisodeRow(
                                entry: entry,
                                persona: manager.personas.first(where: { $0.id == entry.voice })?.name ?? entry.voice,
                                selected: manager.selectedHistoryID == entry.id,
                                manager: manager
                            )
                            .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 16))
                            .listRowBackground(ListeningTheme.libraryBackground)
                        }
                    } header: {
                        HStack(spacing: 7) {
                            Text(search.isEmpty ? "最近讲述" : "搜索结果")
                            Text("\(entries.count)")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            Spacer()
                            if search.isEmpty {
                                Menu {
                                    Picker("排列顺序", selection: $newestFirst) {
                                        Text("最新在前").tag(true)
                                        Text("最早在前").tag(false)
                                    }
                                } label: {
                                    Label(newestFirst ? "最新在前" : "最早在前", systemImage: "arrow.up.arrow.down")
                                        .font(.caption.weight(.medium))
                                }
                                .textCase(nil)
                            }
                        }
                        .padding(.trailing, 4)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(ListeningTheme.libraryBackground)
            .navigationTitle("声音库")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索标题或口播内容")
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) { FloatingNarrationPlayer(manager: manager) }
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

    private func recentEpisode(_ entry: TerminalHistoryEntry) -> some View {
        HStack(spacing: 16) {
            Button { manager.replayHistory(entry) } label: {
                EpisodeArtwork(entry: entry, size: 118)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: manager.selectedHistoryID == entry.id && manager.player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(ListeningTheme.accent)
                            .frame(width: 34, height: 34)
                            .background(.white, in: Circle())
                            .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
                            .padding(7)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("播放 \(entry.title)")

            NavigationLink {
                HistoryEpisodeDetail(entry: entry, manager: manager)
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    Text(entry.title)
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
                    HStack(spacing: 8) {
                        Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                        Spacer(minLength: 8)
                        Text("\(entry.statistics?.oralizedChars ?? entry.script.count) 字 · \(EpisodeDuration.label(entry.durationSeconds))")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("打开 \(entry.title) 的文字详情")
        }
    }
}

private struct HistoryEpisodeRow: View {
    let entry: TerminalHistoryEntry
    let persona: String
    let selected: Bool
    @ObservedObject var manager: NarrationManager

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            EpisodeArtwork(entry: entry, size: 66)
            NavigationLink {
                HistoryEpisodeDetail(entry: entry, manager: manager)
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.title)
                        .font(.body.weight(.semibold))
                        .lineLimit(2)
                        .foregroundStyle(.primary)
                    HStack(spacing: 6) {
                        Text(persona).lineLimit(1)
                        Text("·")
                        Text("\(entry.statistics?.oralizedChars ?? entry.script.count) 字")
                        Text("·")
                        Text(EpisodeDuration.label(entry.durationSeconds))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { manager.replayHistory(entry) } label: {
                Image(systemName: selected && manager.player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ListeningTheme.accent)
                    .frame(width: 38, height: 38)
                    .background(ListeningTheme.accent.opacity(0.1), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(selected && manager.player.isPlaying ? "暂停 \(entry.title)" : "播放 \(entry.title)")
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                manager.deleteHistory(entry)
            } label: {
                Label("删除", systemImage: "trash")
            }
            .accessibilityLabel("删除 \(entry.title)")
        }
    }
}

private enum EpisodeDuration {
    static func label(_ seconds: Double?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return "时长未知" }
        let total = Int(seconds.rounded())
        let minutes = total / 60
        let remainder = total % 60
        if minutes >= 60 {
            return String(format: "%d:%02d:%02d", minutes / 60, minutes % 60, remainder)
        }
        return String(format: "%d:%02d", minutes, remainder)
    }
}

private struct EpisodeArtwork: View {
    let entry: TerminalHistoryEntry
    let size: CGFloat

    private var gradient: LinearGradient {
        let palettes: [[Color]] = [
            [ListeningTheme.accent, Color(red: 0.30, green: 0.26, blue: 0.69)],
            [Color(red: 0.43, green: 0.33, blue: 0.80), Color(red: 0.63, green: 0.40, blue: 0.83)],
            [Color(red: 0.22, green: 0.39, blue: 0.74), ListeningTheme.accent]
        ]
        let index = entry.id.uuidString.utf8.reduce(0) { partialResult, byte in
            partialResult + Int(byte)
        } % palettes.count
        return LinearGradient(colors: palettes[index], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        ZStack {
            gradient
            Text(LucideArtwork.glyph(for: entry.iconName))
                .font(.custom("lucide", size: size * 0.43))
                .foregroundStyle(.white)
                .frame(width: size * 0.58, height: size * 0.58)
                .shadow(color: .black.opacity(0.16), radius: size * 0.06, y: size * 0.025)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.16, style: .continuous))
        .accessibilityHidden(true)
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
    @State private var selectedText = HistoryTextTab.original

    private var currentText: String {
        switch selectedText {
        case .original:
            entry.originalText ?? "这条较早的记录只保存了音频与口播稿，未保留原文。"
        case .script:
            entry.script
        }
    }

    private var persona: String {
        manager.personas.first(where: { $0.id == entry.voice })?.name ?? entry.voice
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                    Text(entry.title).font(.title2.bold())
                    HStack(spacing: 8) {
                        DetailMetadata(text: persona, systemImage: "person.wave.2")
                        DetailMetadata(text: "\(entry.statistics?.oralizedChars ?? entry.script.count) 字", systemImage: "textformat")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .background(ListeningTheme.surface, in: RoundedRectangle(cornerRadius: 24))

                Button {
                    manager.replayHistory(entry)
                } label: {
                    Label(manager.selectedHistoryID == entry.id && manager.player.isPlaying ? "正在播放" : "播放这段讲述", systemImage: manager.selectedHistoryID == entry.id && manager.player.isPlaying ? "speaker.wave.2.fill" : "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .foregroundStyle(.white)
                        .background(ListeningTheme.accent, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("播放 \(entry.title)")

                VStack(alignment: .leading, spacing: 12) {
                    Text(selectedText.rawValue).font(.headline)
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
                .padding(20)
                .background(ListeningTheme.surface, in: RoundedRectangle(cornerRadius: 24))
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 20)
        }
        .background(ListeningTheme.background)
        .navigationTitle("讲述详情")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HistoryTextTabBar(selection: $selectedText)
        }
    }
}

private struct DetailMetadata: View {
    let text: String
    let systemImage: String

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}

private struct HistoryTextTabBar: View {
    @Binding var selection: HistoryTextTab

    var body: some View {
        HStack(spacing: 8) {
            ForEach(HistoryTextTab.allCases) { tab in
                Button {
                    selection = tab
                } label: {
                    Text(tab.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .foregroundStyle(selection == tab ? .white : .secondary)
                        .background(selection == tab ? ListeningTheme.accent : .clear, in: Capsule())
                }
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .buttonStyle(.plain)
        .padding(6)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(ListeningTheme.accent.opacity(0.12), lineWidth: 1))
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .padding(.bottom, 8)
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
                                Button(NarrasonTerminalContract.autoPersonaName) { settings.selectedPersonaId = NarrasonTerminalContract.autoPersonaID }
                                ForEach(manager.personas) { persona in
                                    Button(persona.name) { settings.selectedPersonaId = persona.id }
                                }
                            }
                            settingMenu("压缩", settings.compressionRatio.map(NarrasonTerminalContract.compressionLabel) ?? NarrasonTerminalContract.automaticSettingName) {
                                Button(NarrasonTerminalContract.automaticSettingName) { settings.compressionRatio = nil }
                                ForEach(NarrasonTerminalContract.compressionOptions, id: \.value) { option in
                                    Button(option.label) { settings.compressionRatio = option.value }
                                }
                            }
                            settingMenu("语速", settings.speed.map(NarrasonTerminalContract.speedLabel) ?? NarrasonTerminalContract.automaticSettingName) {
                                Button(NarrasonTerminalContract.automaticSettingName) { settings.speed = nil }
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
        if settings.selectedPersonaId == NarrasonTerminalContract.autoPersonaID { return NarrasonTerminalContract.autoPersonaName }
        return manager.personas.first(where: { $0.id == settings.selectedPersonaId })?.name ?? "等待服务"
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
