import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif


/// Reserve enough width for the avatar controls, then give the remaining column to the ID.
private struct ReaderIdentityHeaderLayout: Layout {
    private let spacing: CGFloat = 18
    private func stacks(at width: CGFloat) -> Bool {
        #if os(iOS)
        width < 400
        #else
        false
        #endif
    }
    private func columns(_ width: CGFloat) -> (CGFloat, CGFloat) {
        let available = max(0, width - spacing)
        let left = min(max(194, available * 0.63), max(0, available - 104))
        return (left, max(0, available - left))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let width = proposal.width ?? 420
        if stacks(at: width) {
            let column = ProposedViewSize(width: width, height: nil)
            return CGSize(width: width, height: subviews[0].sizeThatFits(column).height +
                          spacing + subviews[1].sizeThatFits(column).height)
        }
        let (left, right) = columns(width)
        let height = max(120, max(subviews[0].sizeThatFits(.init(width: left, height: nil)).height,
                                  subviews[1].sizeThatFits(.init(width: right, height: nil)).height))
        return CGSize(width: width, height: height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        if stacks(at: bounds.width) {
            let column = ProposedViewSize(width: bounds.width, height: nil)
            subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: column)
            let secondRow = CGPoint(x: bounds.minX, y: bounds.minY + subviews[0].sizeThatFits(column).height + spacing)
            subviews[1].place(at: secondRow, anchor: .topLeading, proposal: column)
            return
        }
        let (left, right) = columns(bounds.width)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
                          proposal: .init(width: left, height: nil))
        subviews[1].place(at: CGPoint(x: bounds.minX + left + spacing, y: bounds.midY), anchor: .leading,
                          proposal: .init(width: right, height: nil))
    }
}

/// Shared native reader directory and editor, with file-picking supplied by each platform.
public struct TerminalReaderManagementView: View {
    @ObservedObject private var store: TerminalReaderEditorModel
    private let chooseAvatar: () -> Void
    private let chooseMaster: (String) -> Void
    private let beforeAudition: () -> Void
    private let localSettingsOnly: Bool
    private let cloudDeletionEnabled: Bool
    @State private var editing = false

    public init(store: TerminalReaderEditorModel, chooseAvatar: @escaping () -> Void,
                chooseMaster: @escaping (String) -> Void, beforeAudition: @escaping () -> Void,
                localSettingsOnly: Bool = false, cloudDeletionEnabled: Bool = true) {
        self.store = store; self.chooseAvatar = chooseAvatar
        self.chooseMaster = chooseMaster; self.beforeAudition = beforeAudition
        self.localSettingsOnly = localSettingsOnly
        self.cloudDeletionEnabled = cloudDeletionEnabled
    }
    @State private var search = ""
    @State private var editor = 0
    @State private var newTag = ""
    @State private var newName = ""
    @State private var idUnlocked = false
    @FocusState private var idFocused: Bool
    @State private var removeReader = false
    @State private var removeSound: String?
    @State private var removeClone: (soundID: String, model: TerminalReaderVoiceModel, voiceID: String)?
    @State private var confirmReload = false
    @State private var enlargedAvatar: TerminalEditableReader?
    @State private var isReordering = false
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.self) private var environment

    private var verticalBarEdge: Edge.Set {
        if #available(iOS 27.1, *), let edge = environment.toolbarVerticalEdge {
            return edge == .leading ? .leading : .trailing
        }
        return []
    }
    #endif

    public var body: some View {
        VStack(spacing: 0) {
            if localSettingsOnly {
                Text("人物配置保存在本机；模板资源、复刻和试听稍后接入。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                Divider()
            }
            if store.cloudVoiceDeletion.pendingCount > 0 {
                HStack(alignment: .top, spacing: 12) {
                    Text(store.cloudVoiceDeletion.message).font(.caption).foregroundStyle(.orange)
                    Spacer(minLength: 4)
                    Button("重试云端删除") { Task { await store.retryCloudVoiceDeletion() } }.disabled(store.isBusy)
                }.padding(12)
            }
            content
        }
        .toggleStyle(.switch)

        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                await store.refreshFromFiles()
            }
        }
        .onChange(of: store.reader?.id) { _, _ in newTag = ""; store.stopPreview() }
        .onChange(of: store.selection) { _, _ in newName = ""; idUnlocked = false; idFocused = false }
        .onChange(of: editing) { _, active in if !active { idUnlocked = false; idFocused = false } }
        .onChange(of: idFocused) { _, focused in if !focused { idUnlocked = false } }
        .sheet(item: $enlargedAvatar) { reader in ReaderAvatarPreview(reader: reader) }
        .alert("朗读者操作失败", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("好", role: .cancel) { store.error = nil }
        } message: { Text(store.error ?? "") }
        .confirmationDialog("删除这位朗读者？", isPresented: $removeReader) {
            Button("删除朗读者", role: .destructive) { store.deleteReader() }
        } message: { Text(localSettingsOnly || !cloudDeletionEnabled ? "只移除本地配置引用，不删除共享资料库或云端音色。至少保留一位朗读者和一组声音。" : "保存后会同步删除此人物不再被其他人物使用的百炼 3.1 Flash / 3.0 Flash / 3.0 Plus 音色，云端删除不可撤销。本地模板与原音归档保留。至少保留一位朗读者；第一位为默认朗读者。") }
        .confirmationDialog("删除这个音色？", isPresented: Binding(get: { removeClone != nil }, set: { if !$0 { removeClone = nil } })) {
            Button("删除音色", role: .destructive) {
                if let item = removeClone { store.updateSound(item.soundID) { $0.removeClone(item.voiceID, model: item.model) } }
                removeClone = nil
            }
            Button("取消", role: .cancel) { removeClone = nil }
        } message: { Text(localSettingsOnly || !cloudDeletionEnabled ? "只移除本地配置引用，不删除共享资料库或云端音色。至少保留一位朗读者和一组声音。" : "保存后删除云端音色，无法撤销。本地模板录音会保留；仍被其他人物使用的音色不会从云端删除。") }
        .confirmationDialog("删除这组声音？", isPresented: Binding(get: { removeSound != nil }, set: { if !$0 { removeSound = nil } })) {
            Button("删除声音", role: .destructive) { if let id = removeSound { store.deleteSound(id) }; removeSound = nil }
        } message: { Text(localSettingsOnly || !cloudDeletionEnabled ? "只移除本地配置引用，不删除共享资料库或云端音色。至少保留一位朗读者和一组声音。" : "保存后会同步删除这组声音不再被其他人物或声音使用的百炼 3.1 Flash / 3.0 Flash / 3.0 Plus 音色，云端删除不可撤销。本地模板与原音归档保留。删除当前声音后使用剩余的第一组；至少保留一组。") }
        .confirmationDialog("放弃未保存的修改并重新载入？", isPresented: $confirmReload) {
            Button("放弃修改并载入", role: .destructive) { Task { await store.reload() } }
        }
    }

    @ViewBuilder private var content: some View {
            #if os(macOS)
            HSplitView {
                directory().frame(minWidth: 190, idealWidth: 218, maxWidth: 280)
                inspector().frame(minWidth: 470, maxWidth: .infinity, maxHeight: .infinity)
            }
            #else
            GeometryReader { geometry in
                let split = horizontalSizeClass == .regular && geometry.size.width >= 720
                let edge = verticalBarEdge
                let inset = edge == .leading ? geometry.safeAreaInsets.leading : geometry.safeAreaInsets.trailing
                Group {
                    if edge.isEmpty {
                        HStack(spacing: 0) {
                            NavigationStack {
                                directory()
                                    .toolbar(.hidden, for: .navigationBar)
                                    .navigationDestination(isPresented: Binding(
                                        get: { editing && !split }, set: { editing = $0 }
                                    )) {
                                        inspector().navigationTitle(store.reader?.name ?? "朗读者")
                                            .navigationBarTitleDisplayMode(.inline)
                                            .toolbar(.visible, for: .navigationBar)
                                    }
                            }
                            .frame(maxWidth: split ? 290 : .infinity)
                            if split {
                                Divider()
                                inspector().frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                    } else if split {
                        HStack(spacing: 0) {
                            directory(barEdge: edge, barInset: edge == .leading ? inset : 0).frame(width: 290)
                            Divider()
                            inspector(barEdge: edge, barInset: edge == .trailing ? inset : 0)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    } else if editing {
                        inspector(barEdge: edge, barInset: inset, showsBack: true)
                    } else {
                        directory(barEdge: edge, barInset: inset)
                    }
                }
                .ignoresSafeArea(.container, edges: edge)
            }
            #endif
    }

    private func inspector(barEdge: Edge.Set = [], barInset: CGFloat = 0, showsBack: Bool = false) -> some View {
        VStack(spacing: 0) {
            if let reader = store.reader {
                header(reader, showsBack: showsBack)
                    .padding(barEdge, barInset)
                Divider()
                Picker("朗读者内容", selection: $editor) {
                    Text("信息").tag(0); Text("表达").tag(1); Text("声音").tag(2)
                }.pickerStyle(.segmented).padding(.horizontal, 20).padding(.top, 16)
                    .padding(barEdge, barInset)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if editor == 0 {
                            identity(reader, barEdge: barEdge, barInset: barInset, stacksFields: showsBack)
                        }
                        else if editor == 1 { expression(reader) }
                        else { sounds(reader) }
                    }.padding(20).padding(.bottom, 170)
                        .frame(maxWidth: .infinity, alignment: .leading).disabled(store.isBusy)
                }.scrollDismissesKeyboard(.interactively)
            } else if store.isBusy {
                ProgressView("正在载入朗读者").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { disconnected }
        }.background(readerBackground)
    }
    private var disconnected: some View {
        ContentUnavailableView {
            Label("尚未载入朗读者", systemImage: "person.crop.circle")
        } description: { Text("请选择共享资料文件夹，然后重新载入。") } actions: {
            Button("重新载入") { Task { await store.reload() } }
        }
    }
    private func directory(barEdge: Edge.Set = [], barInset: CGFloat = 0) -> some View {
        VStack(spacing: 0) {
            #if os(macOS)
            TextField("搜索朗读者或标签", text: $search).textFieldStyle(.roundedBorder).padding(12)
                .disabled(isReordering)
            #endif
            HStack(spacing: 12) {
                if isReordering {
                    Text("第一位为默认朗读者").font(.caption).foregroundStyle(.secondary)
                } else {
                    Button { store.addReader(); editing = true } label: {
                        #if os(iOS)
                        Label("新建", systemImage: "plus")
                        #else
                        Label("新建朗读者", systemImage: "plus")
                        #endif
                    }
                        #if os(iOS)
                        .buttonStyle(.bordered).controlSize(.regular)
                        #else
                        .buttonStyle(.borderless).controlSize(.small)
                        #endif
                        .disabled(store.reader == nil || store.isBusy)
                        .accessibilityLabel("新建朗读者")
                        .accessibilityIdentifier("reader-add-button")
                }
                Button {
                    if store.isDirty { confirmReload = true } else { Task { await store.reload() } }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        #if os(iOS)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                        #endif
                }
                    .buttonStyle(.borderless)
                    .help("从服务重新载入朗读者配置")
                    .accessibilityLabel("重新载入朗读者")
                    .accessibilityIdentifier("reader-reload-button")
                    .disabled(store.isBusy)
                Spacer(minLength: 4)
                Button {
                    if isReordering {
                        Task {
                            if store.isDirty { await store.save() }
                            if !store.isDirty { isReordering = false }
                        }
                    } else {
                        search = ""
                        isReordering = true
                    }
                } label: {
                    #if os(iOS)
                    Label(isReordering ? "完成" : "排序", systemImage: isReordering ? "checkmark" : "arrow.up.arrow.down")
                    #else
                    Label(isReordering ? "完成" : "调整顺序", systemImage: isReordering ? "checkmark" : "arrow.up.arrow.down")
                    #endif
                }
                #if os(iOS)
                .buttonStyle(.bordered).controlSize(.regular)
                #else
                .buttonStyle(.borderless).controlSize(.small)
                #endif
                .disabled(store.isBusy || store.readers.count < 2)
                .accessibilityLabel(isReordering ? "完成调整顺序" : "调整顺序")
                .accessibilityIdentifier("reader-order-toggle")
            }.padding(.horizontal, 12).padding(.bottom, 8)
                #if os(iOS)
                .padding(.top, 12).padding(barEdge, barInset)
                #endif
            readerList.padding(barEdge, isReordering ? barInset : 0)
            #if os(iOS)
            if store.readers.isEmpty {
                if store.isBusy { ProgressView("正在载入朗读者") } else { disconnected }
            }
            #endif
        }.background(readerBackground)
    }

    @ViewBuilder private var readerList: some View {
        #if os(macOS)
        List(selection: $store.selection) { directoryRows }.listStyle(.sidebar).disabled(store.isBusy)
        #else
        List { directoryRows }.listStyle(.plain).disabled(store.isBusy)
            .environment(\.editMode, .constant(isReordering ? .active : .inactive))
        #endif
    }
    @ViewBuilder private var directoryRows: some View {
        ForEach(Array(store.readers.enumerated()), id: \.element.id) { index, reader in
            if search.isEmpty || ([reader.name, reader.id] + reader.tags).contains(where: { $0.localizedCaseInsensitiveContains(search) }) {
                HStack(spacing: 10) {
                    avatarButton(reader, size: directoryAvatarSize)
                    #if os(iOS)
                    Button {
                        if !isReordering { store.selection = index; editing = true }
                    } label: {
                        directoryIdentity(reader).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(isReordering)
                    #else
                    directoryIdentity(reader)
                    #endif
                    if isReordering {
                        Spacer(minLength: 2)
                        #if os(macOS)
                        Image(systemName: "line.3.horizontal").foregroundStyle(.secondary).accessibilityLabel("拖动调整顺序")
                        #endif
                    }
                }.padding(.vertical, 5).contentShape(Rectangle()).tag(index)
                    .moveDisabled(!isReordering || store.isBusy)
            }
        }
        .onMove { offsets, destination in
            guard isReordering, search.isEmpty else { return }
            store.moveReaders(fromOffsets: offsets, toOffset: destination)
        }
    }
    private var directoryAvatarSize: CGFloat {
        #if os(macOS)
        36
        #else
        48
        #endif
    }
    private func directoryIdentity(_ reader: TerminalEditableReader) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(reader.name).font(.system(size: 15, weight: .medium)).lineLimit(1)
                if store.draft?.defaultReaderID == reader.id {
                    Image(systemName: "checkmark.seal.fill").font(.caption).foregroundStyle(accent)
                        .help("默认朗读者").accessibilityLabel("默认朗读者")
                }
            }
            Text(reader.tags.isEmpty ? reader.id : reader.tags.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
    private var readerBackground: Color {
        #if os(macOS)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color(uiColor: .systemBackground)
        #endif
    }
    private var editorBackground: Color {
        #if os(macOS)
        Color(nsColor: .textBackgroundColor)
        #else
        Color(uiColor: .secondarySystemBackground)
        #endif
    }
    private var accent: Color { Color(red: 103 / 255, green: 86 / 255, blue: 232 / 255) }
    private func header(_ reader: TerminalEditableReader, showsBack: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                if showsBack {
                    Button { editing = false } label: {
                        Image(systemName: "chevron.backward")
                            .frame(width: 32, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("返回朗读者列表")
                }
                avatarButton(reader, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(reader.name).font(.title2.weight(.semibold)).lineLimit(1)
                    Text(reader.id).font(.caption).foregroundStyle(.secondary).lineLimit(1).textSelection(.enabled)
                }
                Spacer(minLength: 6)
                #if os(macOS)
                Button("完整预览", systemImage: "play.circle") { audition { await store.previewReader() } }.disabled(store.isBusy || localSettingsOnly)
                #endif
                Button(store.isDirty ? "保存修改" : "已保存") { Task { await store.save() } }
                    .buttonStyle(.borderedProminent).disabled(!store.isDirty || store.isBusy)
                    .keyboardShortcut("s", modifiers: .command)
                Menu {
                    #if os(iOS)
                    Button("完整预览", systemImage: "play.circle") { audition { await store.previewReader() } }.disabled(localSettingsOnly)
                    #endif
                    Button("删除朗读者", role: .destructive) { removeReader = true }.disabled(store.readers.count <= 1)
                } label: { Image(systemName: "ellipsis") }.fixedSize().disabled(store.isBusy)
            }
            if store.previewKey == "reader:" + reader.id { ReaderAuditionPlayer(player: store.previewPlayer, title: store.previewTitle) }
            if let operation = store.operation {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(operation).font(.caption).foregroundStyle(.secondary) }
            } else if let message = store.message { Text(message).font(.caption).foregroundStyle(.secondary) }
            else if store.isDirty { Text("有未保存的修改；上传、复刻和预览会先保存当前草稿。") .font(.caption).foregroundStyle(.secondary) }
        }.padding(.horizontal, 24).padding(.vertical, 16)
    }

    private func identity(_ reader: TerminalEditableReader, barEdge: Edge.Set, barInset: CGFloat,
                          stacksFields: Bool) -> some View {
        let fields = stacksFields ? AnyLayout(VStackLayout(alignment: .leading, spacing: 20)) :
                                    AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        return GroupBox("朗读者信息") {
            VStack(alignment: .leading, spacing: 20) {
                ReaderIdentityHeaderLayout {
                    HStack(alignment: .center, spacing: 12) {
                        avatarButton(reader, size: 84)
                        VStack(spacing: 8) {
                            Button("更新头像", action: chooseAvatar)
                                .font(.body)
                                .buttonStyle(.bordered)
                                .controlSize(.regular)
                            if !reader.avatar.isEmpty {
                                Button("移除头像") { store.update { $0.setText(.avatar, "") } }
                                    .font(.body)
                                    .buttonStyle(.bordered)
                                    .controlSize(.regular)
                            }
                        }.fixedSize(horizontal: true, vertical: false)
                    }.frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("人物 ID").font(.subheadline.weight(.medium))
                            if idUnlocked {
                                TextField("API Voice", text: Binding(get: { store.reader?.id ?? "" }, set: { value in store.update { $0.id = value } }))
                                    .textFieldStyle(.roundedBorder).focused($idFocused)
                                    .onSubmit { idFocused = false; idUnlocked = false }
                                    .onAppear { idFocused = true }
                            } else {
                                Text(reader.id).frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                                    .foregroundStyle(.secondary).padding(.horizontal, 8).background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
                                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.2)))
                                    .contentShape(Rectangle()).onTapGesture(count: 2) { idUnlocked = true }
                                    .accessibilityLabel("外部 ID：\(reader.id)")
                                    .accessibilityHint("双击后编辑")
                                    .accessibilityAction { idUnlocked = true }
                            }
                        Text("双击 ID 编辑") .font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(minHeight: 120)
                fields {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("名字和别称").font(.subheadline.weight(.medium))
                        readerChips(reader.orderedNames, kind: "names", reader: reader)
                        VStack(alignment: .trailing, spacing: 6) {
                            TextField("新增名字", text: $newName).textFieldStyle(.roundedBorder).onSubmit(addName)
                            Button("添加", action: addName).disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        Text("拖动排序，第一项为显示名字。在朗读内容开头写【名字或别称】，如【\(reader.name)】；前 100 字内最先匹配的人物将直接用于整篇朗读，标记本身不朗读。") .font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("自动分类标签").font(.subheadline.weight(.medium))
                        if reader.tags.isEmpty { Text("暂未添加标签").font(.caption).foregroundStyle(.secondary) }
                        readerChips(reader.tags, kind: "tags", reader: reader)
                        VStack(alignment: .trailing, spacing: 6) {
                            TextField("新增标签", text: $newTag).textFieldStyle(.roundedBorder).onSubmit(addTag)
                            Button("添加", action: addTag).disabled(newTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        Text("拖动调整标签顺序。根据文章内容匹配标签，并自动选择人物。") .font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(12)
                .padding(barEdge, max(0, barInset - 44))
        }
    }
    @ViewBuilder private func readerField<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        #if os(macOS)
        LabeledContent(title, content: content)
        #else
        VStack(alignment: .leading, spacing: 6) { Text(title).font(.subheadline.weight(.medium)); content() }
        #endif
    }
    private func readerSwitch(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .fixedSize()
                .accessibilityLabel(title)
        }
    }
    private func expression(_ reader: TerminalEditableReader) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            GroupBox("语言风格") {
                VStack(alignment: .leading, spacing: 16) {
                    readerSwitch("启用语言风格", isOn: Binding(get: { store.reader?.languageStyleEnabled ?? true }, set: { value in store.update { $0.languageStyleEnabled = value } }))
                    if reader.languageStyleEnabled {
                        prompt("风格提示词", field: .language, maximum: 4000, height: 120)
                    } else {
                        Text("关闭后跳过 LLM 改写，原文保持不变并直接发送给 TTS。") .font(.caption).foregroundStyle(.secondary)
                    }
                    parameter("压缩率", field: .compression, range: 0.3...1.2, step: 0.05)
                    parameter("Temperature", field: .temperature, range: 0...1, step: 0.05)
                }.padding(12)
            }
            GroupBox("富语言标签") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 16) {
                        readerSwitch("情绪控制", isOn: Binding(get: { store.reader?.emotionTagsEnabled ?? false }, set: { value in store.update { $0.emotionTagsEnabled = value } }))
                            .frame(maxWidth: .infinity)
                        readerSwitch("表情拟声", isOn: Binding(get: { store.reader?.vocalizationTagsEnabled ?? false }, set: { value in store.update { $0.vocalizationTagsEnabled = value } }))
                            .frame(maxWidth: .infinity)
                    }.font(.subheadline)
                    if reader.emotionTagsEnabled || reader.vocalizationTagsEnabled {
                        Text("仅单向流式人物生效。笑声和叹息不是精确静音停顿。") .font(.caption).foregroundStyle(.secondary)
                        prompt("倾向提示词", field: .richLanguageTags, maximum: 1600, height: 80)
                    }
                }.padding(12)
            }
            GroupBox("声音表现") {
                VStack(alignment: .leading, spacing: 16) {
                    parameter("语速", field: .speed, range: 0.5...2, step: 0.05)
                    parameter("音高", field: .pitch, range: 0.5...2, step: 0.05)
                    parameter("音量", field: .volume, range: 0...100, step: 1)
                    Divider()
                    readerSwitch("Instructions", isOn: Binding(get: { store.reader?.instructionsEnabled ?? false }, set: { value in store.update { $0.instructionsEnabled = value } }))
                    if reader.instructionsEnabled {
                        prompt("TTS 表演提示词", field: .instructions, maximum: 1600, height: 90)
                        Text("开启后将作为 Qwen Audio TTS 的 instructions 传入；单次请求附加的 instructions 仍会叠加。") .font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(12)
            }
        }
    }
    private func sounds(_ reader: TerminalEditableReader) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("声音模板与复刻").font(.headline)
                Spacer()
                Button("添加声音", systemImage: "plus", action: store.addSound)
            }
            ForEach(reader.sounds) { sound in
                GroupBox {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            TextField("声音名称", text: Binding(get: { store.reader?.sounds.first { $0.id == sound.id }?.name ?? "" }, set: { value in store.updateSound(sound.id) { $0.name = value } }))
                                .textFieldStyle(.roundedBorder)
                            HStack {
                                if reader.activeSoundID == sound.id { Label("当前声音", systemImage: "checkmark.circle.fill").foregroundStyle(accent) }
                                else { Button("使用此声音") { store.update { $0.activeSoundID = sound.id } } }
                                Spacer()
                                Button { removeSound = sound.id } label: { Image(systemName: "trash") }
                                    .buttonStyle(.borderless).help("删除声音").disabled(reader.sounds.count <= 1)
                            }
                        }
                        Divider()
                        HStack(spacing: 10) {
                            Image(systemName: "waveform").foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("本地模板录音").font(.subheadline.weight(.medium))
                                Text(sound.hasMaster ? sound.masterName : "尚未上传模板").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                        HStack {
                            Button(sound.hasMaster ? "替换录音" : "上传录音") { chooseMaster(sound.id) }.disabled(localSettingsOnly)
                            Spacer()
                            Button("试听模板", systemImage: "play.fill") { audition { await store.playMaster(sound.id) } }.disabled(!sound.hasMaster || localSettingsOnly)
                        }
                        Text("支持 WAV、MP3、M4A，最大 20 MB。模板独立保留，每组声音分别复刻 3.1 Flash、3.0 Flash 与 3.0 Plus。") .font(.caption).foregroundStyle(.secondary)
                        readerSwitch("复刻时归一化模板音量", isOn: Binding(get: { sound.normalizeVolume }, set: { value in store.updateSound(sound.id) { $0.normalizeVolume = value } }))
                        Text("更改此选项后需重新复刻。") .font(.caption).foregroundStyle(.secondary)
                        Divider()
                        ForEach(TerminalReaderVoiceModel.allCases) { voiceModel in
                            let voices = sound.clones(voiceModel)
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(voiceModel.title).font(.system(.body, design: .rounded).weight(.semibold))
                                    Spacer()
                                    Text(voices.isEmpty ? "尚未生成" : voices.count == 1 ? "已生成" : "\(voices.count) 个音色 · 单选")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                if voices.count > 1 {
                                    VStack(spacing: 4) {
                                        ForEach(Array(voices.enumerated()), id: \.element.id) { index, voice in
                                            HStack(spacing: 8) {
                                                Button { store.updateSound(sound.id) { $0.selectClone(voice.id, model: voiceModel) } } label: {
                                                    HStack(spacing: 9) {
                                                        Image(systemName: sound.voiceID(voiceModel) == voice.id ? "largecircle.fill.circle" : "circle")
                                                            .foregroundStyle(sound.voiceID(voiceModel) == voice.id ? Color.purple : Color.secondary)
                                                        Text("音色 \(String(format: "%02d", index + 1))")
                                                        Text(voice.dateLabel).font(.caption).foregroundStyle(.secondary)
                                                        Spacer()
                                                    }.contentShape(Rectangle())
                                                }.buttonStyle(.plain)
                                                Button { removeClone = (sound.id, voiceModel, voice.id) } label: { Image(systemName: "trash").foregroundStyle(.secondary) }
                                                    .buttonStyle(.borderless).help("删除这个音色")
                                            }.padding(8).background(sound.voiceID(voiceModel) == voice.id ? Color.purple.opacity(0.07) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                                        }
                                    }
                                }
                                HStack {
                                    Button(voices.isEmpty ? "生成音色" : "再次生成") { Task { await store.clone(sound.id, model: voiceModel) } }
                                        .disabled(!sound.hasMaster || localSettingsOnly)
                                    Spacer()
                                    Button("试听", systemImage: "play.fill") { audition { await store.previewSound(sound.id, model: voiceModel) } }
                                        .disabled(sound.voiceID(voiceModel).isEmpty || localSettingsOnly)
                                    if voices.count == 1, let voice = voices.first {
                                        Button { removeClone = (sound.id, voiceModel, voice.id) } label: { Image(systemName: "trash").foregroundStyle(.secondary) }
                                            .help("删除这个音色")
                                    }
                                }
                            }
                        }
                        Divider()
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("试听文案").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                Text(sound.previewPrompt).textSelection(.enabled)
                            }
                            Spacer(minLength: 12)
                            Button("换一句") { store.randomizePrompt(sound.id) }
                        }
                        if store.previewKey?.contains(sound.id) == true {
                            ReaderAuditionPlayer(player: store.previewPlayer, title: store.previewTitle)
                        }
                    }.padding(12)
                }
            }
            Text("使用此声音将同步应用该模板下的复刻结果，不影响其他朗读者。") .font(.caption).foregroundStyle(.secondary)
        }
    }
    private func text(_ field: TerminalReaderTextField) -> Binding<String> {
        Binding(get: { store.reader?.text(field) ?? "" }, set: { value in store.update { $0.setText(field, value) } })
    }
    private func prompt(_ title: String, field: TerminalReaderTextField, maximum: Int, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text(title).font(.subheadline.weight(.medium)); Spacer(); Text("\(store.reader?.text(field).utf16.count ?? 0) / \(maximum)").font(.caption).foregroundStyle(.secondary) }
            TextEditor(text: text(field)).font(.body).frame(height: height).scrollContentBackground(.hidden)
                .padding(8).background(editorBackground, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.2)))
                .accessibilityLabel(title)
        }
    }
    private func parameter(_ title: String, field: TerminalReaderNumberField, range: ClosedRange<Double>, step: Double) -> some View {
        let binding = Binding(get: { store.reader?.number(field) ?? field.defaultValue }, set: { value in store.update { $0.setNumber(field, value) } })
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Text(parameterValue(binding.wrappedValue, field: field)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            parameterSlider(binding, range: range, step: step)
                .controlSize(.regular)
                .accessibilityLabel(title)
        }
    }

    @ViewBuilder private func parameterSlider(_ binding: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            // Keep native discrete adjustment without a dense row of tick marks.
            Slider<EmptyView, EmptyView>(value: binding, in: range, step: step,
                                        label: { EmptyView() }, tick: { _ in nil })
        } else {
            Slider(value: binding, in: range, step: step)
        }
    }

    private func parameterValue(_ value: Double, field: TerminalReaderNumberField) -> String {
        switch field {
        case .compression: String(format: "%.2fc", value)
        case .temperature: String(format: "%.2f", value)
        case .speed, .pitch: String(format: "%.2f×", value)
        case .volume: "\(Int(value))"
        }
    }

    private func addName() { if store.addName(newName) { newName = "" } }
    private func addTag() { if store.addTag(newTag) { newTag = "" } }
    private func readerChips(_ values: [String], kind: String, reader: TerminalEditableReader) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(values, id: \.self) { value in
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal").font(.system(size: 9)).foregroundStyle(.secondary)
                    Text(value).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    if kind == "names", value == values.first { Image(systemName: "checkmark.circle.fill").foregroundStyle(accent).accessibilityLabel("显示名字") }
                    Button {
                        store.update {
                            if kind == "names" { $0.orderedNames.removeAll { $0 == value } }
                            else { $0.tags.removeAll { $0 == value } }
                        }
                    } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)) }
                        .buttonStyle(.plain).help("移除 \(value)").disabled(kind == "names" && values.count == 1)
                }.padding(.horizontal, 10).padding(.vertical, 6).background(accent.opacity(0.1), in: Capsule())
                    .draggable("\(kind):\(reader.id):\(value)")
                    .dropDestination(for: String.self) { items, _ in
                        let prefix = "\(kind):\(reader.id):"
                        guard let token = items.first, token.hasPrefix(prefix) else { return false }
                        let source = String(token.dropFirst(prefix.count))
                        guard source != value, let from = values.firstIndex(of: source), let to = values.firstIndex(of: value) else { return false }
                        var next = values; next.remove(at: from); next.insert(source, at: to)
                        store.update { if kind == "names" { $0.orderedNames = next } else { $0.tags = next } }
                        return true
                    }
            }
        }
    }
    private func avatarButton(_ reader: TerminalEditableReader, size: CGFloat) -> some View {
        Button {
            enlargedAvatar = reader
        } label: { ReaderAvatar(reader: reader, size: size) }
        .buttonStyle(.plain).disabled(reader.avatar.isEmpty)
        .help("查看 \(reader.name) 的头像大图").accessibilityLabel("查看 \(reader.name) 的头像大图")
    }
    private func audition(_ action: @escaping @MainActor () async -> Void) {
        beforeAudition()
        Task { await action() }
    }
}

private struct ReaderAvatarPreview: View {
    let reader: TerminalEditableReader
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text(reader.name).font(.title2.weight(.semibold)).lineLimit(1)
                Spacer()
                Button("关闭", systemImage: "xmark") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if let data = TerminalAvatar(persona: reader.terminalPersona, fallbackName: reader.name).imageData {
                #if os(macOS)
                if let image = NSImage(data: data) {
                    Image(nsImage: image).resizable().scaledToFit().frame(width: 480, height: 480)
                }
                #else
                if let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                #endif
            } else {
                ContentUnavailableView("无法读取头像", systemImage: "photo")
            }
        }.padding(24)
        #if os(macOS)
        .frame(width: 528)
        #endif
    }
}

private struct ReaderAvatar: View {
    let reader: TerminalEditableReader
    let size: CGFloat
    var body: some View {
        TerminalPersonaAvatar(persona: reader.terminalPersona, fallbackName: reader.name, size: size, playing: nil)
    }
}
private struct ReaderAuditionPlayer: View {
    @ObservedObject var player: TerminalReaderPreviewPlayer
    let title: String
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(title).font(.caption).lineLimit(1)
                Spacer()
                Text(time(player.currentTime) + " / " + time(player.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Button { player.togglePlayback() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill") }.help("播放或暂停试听")
                Button { player.stop() } label: { Image(systemName: "stop.fill") }.help("停止试听")
            }
            Slider(value: Binding(get: { player.currentTime }, set: { player.seek(to: $0) }), in: 0...max(1, player.duration)).disabled(!player.isLoaded).accessibilityLabel("试听进度")
        }.padding(12).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }
    private func time(_ seconds: Double) -> String { String(format: "%d:%02d", Int(max(0, seconds)) / 60, Int(max(0, seconds)) % 60) }
}
