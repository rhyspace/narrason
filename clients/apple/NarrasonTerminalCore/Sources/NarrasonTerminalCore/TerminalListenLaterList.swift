#if canImport(SwiftUI)
import SwiftUI

/// Text-only intake. Playing explicitly delegates to the existing terminal pipeline.
public struct TerminalListenLaterList: View {
    public let search: String
    public let newestFirst: Bool
    public let canPlay: Bool
    public let play: (String) -> Void
    @State private var entries: [TerminalListenLaterEntry] = []
    @State private var detail: TerminalListenLaterEntry?
    @State private var deletion: TerminalListenLaterEntry?
    @State private var error: String?
    @Environment(\.scenePhase) private var scenePhase

    public init(search: String, newestFirst: Bool, canPlay: Bool = true, play: @escaping (String) -> Void) {
        self.search = search
        self.newestFirst = newestFirst
        self.canPlay = canPlay
        self.play = play
    }

    private var matches: [TerminalListenLaterEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = entries.filter { query.isEmpty || $0.text.localizedStandardContains(query) }
        return newestFirst ? filtered : Array(filtered.reversed())
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if matches.isEmpty {
                ContentUnavailableView(search.isEmpty ? "还没有稍后听内容" : "没有找到相关内容",
                    systemImage: "text.badge.plus",
                    description: Text("通过控制中心的“稍后听”保存剪贴板文字，播放时才生成讲述。"))
            }
            ForEach(matches) { entry in
                HStack(spacing: 12) {
                    Button { detail = entry } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(entry.title).font(.headline).lineLimit(2)
                            Text("\(entry.text.count) 字 · \(entry.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain)
                    Button { play(entry.text) } label: { Image(systemName: "play.circle.fill").font(.title2) }
                        .buttonStyle(.plain).disabled(!canPlay).accessibilityLabel("播放 \(entry.title)")
                    Button(role: .destructive) { deletion = entry } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless).accessibilityLabel("删除 \(entry.title)")
                }
                .padding(.vertical, 8)
                Divider()
            }
        }
        .onAppear(perform: reload)
        .onChange(of: scenePhase) { _, phase in if phase == .active { reload() } }
        .sheet(item: $detail) { entry in
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("稍后听").font(.headline)
                    Spacer()
                    Button("播放") { play(entry.text) }.disabled(!canPlay)
                    Button("完成") { detail = nil }
                }
                ScrollView { Text(entry.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            }.padding().frame(minWidth: 280, minHeight: 300)
        }
        .confirmationDialog("删除这条稍后听内容？", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }), titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                if let deletion {
                    do { try TerminalHistoryStore().deleteListenLater(deletion); reload() }
                    catch { self.error = error.localizedDescription }
                }
                deletion = nil
            }
        } message: { Text("删除会同步到使用同一播客库文件夹的 Apple 设备。") }
        .alert("稍后听", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("好", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
    }

    private func reload() {
        do { entries = try TerminalHistoryStore().listenLaterEntries() }
        catch { self.error = error.localizedDescription }
    }
}
#endif
