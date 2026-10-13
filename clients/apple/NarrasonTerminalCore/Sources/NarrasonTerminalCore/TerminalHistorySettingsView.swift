import SwiftUI

/// Shared Apple settings anatomy; adapters supply only lifecycle refresh and
/// the currently loaded recording to preserve during cleanup.
public struct TerminalHistorySettingsView: View {
    private let refreshKey: String
    private let protectedEntryID: UUID?
    private let onLibraryChanged: () -> Void
    private let store: TerminalHistoryStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var snapshot: TerminalHistoryLibrarySnapshot?
    @State private var mode: TerminalHistoryRetentionPolicy.Mode = .all
    @State private var limitText = "100"
    @State private var busy = false
    @State private var error: String?
    @State private var notice: String?
    @State private var pending: PendingChange?
    @State private var confirming = false

    private struct PendingChange {
        let store: TerminalHistoryStore
        let policy: TerminalHistoryRetentionPolicy
        let previous: TerminalHistoryRetentionPolicy
        let removalIDs: Set<UUID>
    }

    public init(refreshKey: String, protectedEntryID: UUID?, store: TerminalHistoryStore = TerminalHistoryStore(), onLibraryChanged: @escaping () -> Void) {
        self.refreshKey = refreshKey
        self.protectedEntryID = protectedEntryID
        self.onLibraryChanged = onLibraryChanged
        self.store = store
    }

    private var proposed: TerminalHistoryRetentionPolicy {
        let input = limitText.trimmingCharacters(in: .whitespacesAndNewlines)
        return .init(mode: mode, value: mode == .all || mode == .size ? 0 : (Int(input) ?? 0),
                     gigabytes: mode == .size ? Double(input.replacingOccurrences(of: ",", with: ".")) : nil)
    }
    private var protection: Set<UUID> { Set([protectedEntryID].compactMap { $0 }) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("播客库").font(.headline)
                Spacer()
                Button { Task { await reload(resetDraft: true) } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("刷新播客库统计与策略")
                .disabled(busy)
            }
            if let statistics = snapshot?.statistics {
                LabeledContent("当前记录", value: "\(statistics.count) 条")
                LabeledContent("音频总时长", value: statistics.durationLabel)
                LabeledContent("库文件大小", value: statistics.sizeLabel)
                LabeledContent("本机磁盘占用", value: statistics.allocatedSizeLabel)
                if statistics.unknownDurationCount > 0 {
                    Text("另有 \(statistics.unknownDurationCount) 条记录的时长暂不可用，未计入总时长。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if busy {
                ProgressView("正在读取播客库…")
            }
            Text("标星收藏不受条数、时间和容量限制；取消收藏后会重新参与自动清理。")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            HStack {
                Text("保留方式")
                Spacer()
                // Keep menu hit testing confined to its own label. An automatic
                // Picker can turn the enclosing Form row into a picker target,
                // swallowing the separate Save button's mouse/touch clicks.
                Menu {
                    ForEach(TerminalHistoryRetentionPolicy.Mode.allCases, id: \.self) { choice in
                        Button {
                            mode = choice
                            switch choice {
                            case .all, .count: limitText = "100"
                            case .days: limitText = "30"
                            case .size: limitText = "10"
                            }
                            notice = nil
                        } label: {
                            if mode == choice { Label(choice.title, systemImage: "checkmark") }
                            else { Text(choice.title) }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(mode.title)
                        Image(systemName: "chevron.down").font(.caption)
                    }
                    .padding(.vertical, 5)
                    .padding(.horizontal, 8)
                    .contentShape(Rectangle())
                }
                #if os(macOS)
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                #endif
                .fixedSize(horizontal: true, vertical: true)
                .accessibilityLabel("保留方式：\(mode.title)")
            }
            if mode != .all {
                HStack {
                    Text(mode == .size ? "保留容量" : mode == .count ? "保留最新" : "保留最近")
                    Spacer()
                    TextField(mode == .size ? "例如 0.5" : "正整数", text: $limitText)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 96)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel(mode == .size ? "保留容量（GB）" : mode == .count ? "保留条数" : "保留天数")
                        #if os(iOS)
                        .keyboardType(mode == .size ? .decimalPad : .numberPad)
                        #endif
                    Text(mode == .size ? "GB" : mode == .count ? "条" : "天")
                }
            }
            Text("所有限制均保留最近记录，从最旧的开始清理。时间按创建时刻计算，每天为 24 小时；容量按库文件大小计算，1 GB = 10 亿字节，支持小数。最新一条超过容量上限时仍保留该条。当前播放的记录暂时保留。启用后，刷新播客库或完成新讲述时清理。")
                .font(.caption).foregroundStyle(.secondary)
            Text("统计包含完整记录的音频、原文、口播稿和元数据；本机占用会随 iCloud 下载或释放空间变化。保留策略随当前历史文件夹共享。")
                .font(.caption).foregroundStyle(.secondary)
            Button("保存保留策略") { Task { await prepareSave() } }
                .buttonStyle(.bordered)
                .fixedSize()
                .disabled(busy || snapshot == nil || proposed == snapshot?.policy || (try? proposed.validate()) == nil)
            if busy, snapshot != nil { ProgressView().controlSize(.small) }
            if let notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
            if let error { Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
        }
        .buttonStyle(.borderless)
        .disabled(busy || confirming)
        .task(id: refreshKey) { await reload(resetDraft: snapshot == nil) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await reload(resetDraft: false) } }
        }
        .alert("启用播客库自动清理？", isPresented: $confirming) {
            Button("取消", role: .cancel) { pending = nil }
            Button("保存并清理", role: .destructive) {
                if let pending { Task { await apply(pending) } }
            }
        } message: {
            Text("现在将永久删除 \(pending?.removalIDs.count ?? 0) 条超限记录及其音频、原文和口播稿。此后会继续按该策略自动清理。若该文件夹通过 iCloud 共享，删除也会同步到其他设备。")
        }
    }

    @MainActor private func reload(resetDraft: Bool) async {
        guard !busy, !confirming else { return }
        busy = true
        defer { busy = false }
        let store = self.store
        let result = await Task.detached(priority: .utility) { Result { try store.librarySnapshot() } }.value
        switch result {
        case .success(let current):
            snapshot = current
            error = nil
            if resetDraft {
                mode = current.policy.mode
                limitText = current.policy.mode == .size ? String(current.policy.gigabytes ?? 10)
                    : current.policy.mode == .all ? "100" : String(current.policy.value)
            }
        case .failure(let failure): error = failure.localizedDescription
        }
    }

    @MainActor private func prepareSave() async {
        guard !busy else { return }
        let policy = proposed
        let ids = protection
        let store = self.store
        busy = true
        let result = await Task.detached(priority: .utility) { Result { try store.librarySnapshot() } }.value
        busy = false
        switch result {
        case .success(let current):
            guard current.policy == snapshot?.policy else {
                snapshot = current
                error = "保留策略已在其他设备修改，请刷新后重试。"
                return
            }
            let change = PendingChange(store: store, policy: policy, previous: current.policy,
                                       removalIDs: Set(policy.removals(from: current.entries, protecting: ids,
                                                                      packageBytes: current.packageBytes).map(\.id)))
            if policy.mode == .all { await apply(change) }
            else { pending = change; confirming = true }
        case .failure(let failure): error = failure.localizedDescription
        }
    }

    @MainActor private func apply(_ change: PendingChange) async {
        busy = true
        let ids = protection
        let result = await Task.detached(priority: .utility) {
            Result { try change.store.updateRetentionPolicy(change.policy, expectedPolicy: change.previous,
                                                           confirmedRemovalIDs: change.removalIDs, protecting: ids) }
        }.value
        busy = false
        pending = nil
        switch result {
        case .success(let count):
            notice = count > 0 ? "已保存，清理了 \(count) 条超限记录。" : "保留策略已保存。"
            error = nil
            onLibraryChanged()
            await reload(resetDraft: true)
        case .failure(let failure):
            error = "保存或清理未完成：\(failure.localizedDescription)"
            // The policy may have committed before a filesystem deletion failed.
            let message = error
            await reload(resetDraft: true)
            error = message
        }
    }
}
