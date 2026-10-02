import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Shared native reader directory and editor, with file-picking supplied by each platform.
public struct TerminalReaderManagementView: View {
    @ObservedObject private var store: TerminalReaderEditorModel
    private let chooseAvatar: () -> Void
    private let chooseMaster: (String) -> Void
    private let beforeAudition: () -> Void
    @State private var editing = false

    public init(store: TerminalReaderEditorModel, chooseAvatar: @escaping () -> Void,
                chooseMaster: @escaping (String) -> Void, beforeAudition: @escaping () -> Void) {
        self.store = store; self.chooseAvatar = chooseAvatar
        self.chooseMaster = chooseMaster; self.beforeAudition = beforeAudition
    }
    @State private var search = ""
    @State private var editor = 0
    @State private var newTag = ""
    @State private var removeReader = false
    @State private var removeSound: String?
    @State private var confirmReload = false
    @State private var enlargedAvatar: TerminalEditableReader?
    @State private var isReordering = false

    public var body: some View {
        VStack(spacing: 0) {
            if store.cloudVoiceDeletion.pendingCount > 0 {
                HStack(alignment: .top, spacing: 12) {
                    Text(store.cloudVoiceDeletion.message).font(.caption).foregroundStyle(.orange)
                    Spacer(minLength: 4)
                    Button("重试云端删除") { Task { await store.retryCloudVoiceDeletion() } }.disabled(store.isBusy)
                }.padding(12)
            }
            content
        }

        .onChange(of: store.reader?.id) { _, _ in newTag = ""; store.stopPreview() }
        .sheet(item: $enlargedAvatar) { reader in ReaderAvatarPreview(reader: reader) }
        .alert("朗读者操作失败", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("好", role: .cancel) { store.error = nil }
        } message: { Text(store.error ?? "") }
        .confirmationDialog("删除这位朗读者？", isPresented: $removeReader) {
            Button("删除朗读者", role: .destructive) { store.deleteReader() }
        } message: { Text("保存后会同步删除此人物不再被其他人物使用的百炼 Flash / Plus 音色，云端删除不可撤销。本地模板与原音归档保留。至少保留一位朗读者；第一位为默认朗读者。") }
        .confirmationDialog("删除这组声音？", isPresented: Binding(get: { removeSound != nil }, set: { if !$0 { removeSound = nil } })) {
            Button("删除声音", role: .destructive) { if let id = removeSound { store.deleteSound(id) }; removeSound = nil }
        } message: { Text("保存后会同步删除这组声音不再被其他人物或声音使用的百炼 Flash / Plus 音色，云端删除不可撤销。本地模板与原音归档保留。删除当前声音后使用剩余的第一组；至少保留一组。") }
        .confirmationDialog("放弃未保存的修改并重新载入？", isPresented: $confirmReload) {
            Button("放弃修改并载入", role: .destructive) { Task { await store.reload() } }
        }
    }

    @ViewBuilder private var content: some View {
            #if os(macOS)
            HSplitView {
                directory.frame(minWidth: 190, idealWidth: 218, maxWidth: 280)
                inspector.frame(minWidth: 470, maxWidth: .infinity, maxHeight: .infinity)
            }
            #else
            NavigationStack {
                directory
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(isPresented: $editing) {
                        inspector.navigationTitle(store.reader?.name ?? "朗读者")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar(.visible, for: .navigationBar)
                    }
            }
            #endif
    }

    private var inspector: some View {
        VStack(spacing: 0) {
            if let reader = store.reader {
                header(reader)
                Divider()
                Picker("朗读者内容", selection: $editor) {
                    Text("信息").tag(0); Text("表达").tag(1); Text("声音").tag(2)
                }.pickerStyle(.segmented).padding(.horizontal, 20).padding(.top, 16)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if editor == 0 { identity(reader) }
                        else if editor == 1 { expression(reader) }
                        else { sounds(reader) }
                    }.padding(20).padding(.bottom, 170)
                        .frame(maxWidth: .infinity, alignment: .leading).disabled(store.isBusy)
                }.scrollDismissesKeyboard(.interactively)
            } else if store.isBusy {
                ProgressView("正在载入朗读者").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { disconnected }
        }
    }
    private var disconnected: some View {
        ContentUnavailableView {
            Label("连接朗读者服务", systemImage: "person.crop.circle")
        } description: { Text("确认设置项中的服务地址，然后重新载入。") } actions: {
            Button("重新载入") { Task { await store.reload() } }
        }
    }
    private var directory: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            TextField("搜索朗读者或标签", text: $search).textFieldStyle(.roundedBorder).padding(12)
                .disabled(isReordering)
            #endif
            HStack {
                Text("第一位为默认朗读者").font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button {
                    isReordering.toggle()
                    if isReordering { search = "" }
                } label: {
                    Label(isReordering ? "完成" : "调整顺序", systemImage: isReordering ? "checkmark" : "arrow.up.arrow.down")
                }
                .controlSize(.small).disabled(store.isBusy || store.readers.count < 2)
                .accessibilityIdentifier("reader-order-toggle")
            }.padding(.horizontal, 12).padding(.bottom, 8)
                #if os(iOS)
                .padding(.top, 12)
                #endif
            readerList
            if isReordering {
                Text("拖动人物行调整顺序；第一位为默认朗读者")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            Divider()
            HStack {
                Button { store.addReader(); editing = true } label: { Label("添加朗读者", systemImage: "plus") }.buttonStyle(.borderless)
                    .disabled(store.reader == nil || store.isBusy)
                Spacer()
                Button {
                    if store.isDirty { confirmReload = true } else { Task { await store.reload() } }
                } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless).help("重新载入朗读者").disabled(store.isBusy)
                #if os(iOS)
                Button(store.isDirty ? "保存修改" : "已保存") { Task { await store.save() } }
                    .disabled(!store.isDirty || store.isBusy)
                #endif
            }.padding(12)
            #if os(iOS)
            if store.readers.isEmpty {
                if store.isBusy { ProgressView("正在载入朗读者") } else { disconnected }
            }
            #endif
        }.background(readerBackground)
        #if os(iOS)
        .safeAreaPadding(.bottom, 170)
        #endif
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
    private func header(_ reader: TerminalEditableReader) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                avatarButton(reader, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(reader.name).font(.title2.weight(.semibold)).lineLimit(1)
                    Text(reader.id).font(.caption).foregroundStyle(.secondary).lineLimit(1).textSelection(.enabled)
                }
                Spacer(minLength: 6)
                #if os(macOS)
                Button("完整预览", systemImage: "play.circle") { audition { await store.previewReader() } }.disabled(store.isBusy)
                #endif
                Button(store.isDirty ? "保存修改" : "已保存") { Task { await store.save() } }
                    .buttonStyle(.borderedProminent).disabled(!store.isDirty || store.isBusy)
                    .keyboardShortcut("s", modifiers: .command)
                Menu {
                    #if os(iOS)
                    Button("完整预览", systemImage: "play.circle") { audition { await store.previewReader() } }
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

    private func identity(_ reader: TerminalEditableReader) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            GroupBox("朗读者信息") {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        avatarButton(reader, size: 64)
                        Button("更换头像", action: chooseAvatar)
                        if !reader.avatar.isEmpty { Button("移除头像") { store.update { $0.setText(.avatar, "") } } }
                    }
                    readerField("名称") { TextField("朗读者名称", text: text(.name)).textFieldStyle(.roundedBorder) }
                    readerField("外部 ID") {
                        TextField("API voice", text: Binding(get: { store.reader?.id ?? "" }, set: { value in store.update { $0.id = value } }))
                            .textFieldStyle(.roundedBorder)
                    }
                    Text("外部 ID 是 API 的 voice 值。修改后，原 ID 将失效。") .font(.caption).foregroundStyle(.secondary)
                    Text("列表第一位为默认朗读者；自动分类未匹配任何标签时使用。点击人物列表的“调整顺序”，拖动人物行排列，保存后生效。") .font(.caption).foregroundStyle(.secondary)
                }.padding(12)
            }
            GroupBox("自动分类标签") {
                VStack(alignment: .leading, spacing: 12) {
                    if reader.tags.isEmpty { Text("暂未添加标签").foregroundStyle(.secondary) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), alignment: .leading)], alignment: .leading, spacing: 8) {
                        ForEach(reader.tags, id: \.self) { tag in
                            HStack(spacing: 6) {
                                Text(tag).lineLimit(1)
                                Button { store.update { $0.tags.removeAll { $0 == tag } } } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)) }
                                    .buttonStyle(.plain).help("移除标签 \(tag)")
                            }.padding(.horizontal, 10).padding(.vertical, 6).background(accent.opacity(0.1), in: Capsule())
                        }
                    }
                    HStack {
                        TextField("新增标签", text: $newTag).textFieldStyle(.roundedBorder).onSubmit(addTag)
                        Button("添加", action: addTag).disabled(newTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Text("标签在所有朗读者之间保持唯一，服务根据全文自动选择人物。") .font(.caption).foregroundStyle(.secondary)
                }.padding(12)
            }
        }
    }
    @ViewBuilder private func readerField<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        #if os(macOS)
        LabeledContent(title, content: content)
        #else
        VStack(alignment: .leading, spacing: 6) { Text(title).font(.subheadline.weight(.medium)); content() }
        #endif
    }
    private func expression(_ reader: TerminalEditableReader) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            GroupBox("语言风格") {
                VStack(alignment: .leading, spacing: 16) {
                    prompt("口语化提示词", field: .language, maximum: 4000, height: 120)
                    parameter("压缩率", field: .compression, range: 0.3...1.2, step: 0.05)
                    parameter("Temperature", field: .temperature, range: 0...1, step: 0.05)
                    prompt("情绪与语气标签倾向", field: .richLanguageTags, maximum: 1600, height: 80)
                }.padding(12)
            }
            GroupBox("声音表现") {
                VStack(alignment: .leading, spacing: 16) {
                    prompt("TTS 表演提示词", field: .instructions, maximum: 1600, height: 90)
                    Text("留空时不附加表演提示词。") .font(.caption).foregroundStyle(.secondary)
                    parameter("语速", field: .speed, range: 0.5...2, step: 0.05)
                    parameter("音高", field: .pitch, range: 0.5...2, step: 0.05)
                    parameter("音量", field: .volume, range: 0...100, step: 1)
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
                            Button(sound.hasMaster ? "替换录音" : "上传录音") { chooseMaster(sound.id) }
                            Spacer()
                            Button("试听模板", systemImage: "play.fill") { audition { await store.playMaster(sound.id) } }.disabled(!sound.hasMaster)
                        }
                        Text("支持 WAV、MP3、M4A，最大 20 MB。模板独立保留，每组声音分别复刻 Flash 与 Plus。") .font(.caption).foregroundStyle(.secondary)
                        Toggle("复刻时归一化模板音量", isOn: Binding(get: { sound.normalizeVolume }, set: { value in store.updateSound(sound.id) { $0.normalizeVolume = value } }))
                        Text("更改此选项后需重新复刻。") .font(.caption).foregroundStyle(.secondary)
                        Divider()
                        ForEach(TerminalReaderVoiceModel.allCases) { voiceModel in
                            let enabled = store.draft?.enabledModels.contains(voiceModel) == true
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(voiceModel.title).font(.system(.body, design: .rounded).weight(.semibold))
                                    Spacer()
                                    Text(!enabled ? "引擎未启用" : sound.voiceID(voiceModel).isEmpty ? "尚未复刻" : "已复刻")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                HStack {
                                    Button(sound.voiceID(voiceModel).isEmpty ? "复刻声音" : "重新复刻") { Task { await store.clone(sound.id, model: voiceModel) } }
                                        .disabled(!sound.hasMaster || !enabled)
                                    Spacer()
                                    Button("试听", systemImage: "play.fill") { audition { await store.previewSound(sound.id, model: voiceModel) } }
                                        .disabled(sound.voiceID(voiceModel).isEmpty || !enabled)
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
                TextField(title, value: binding, format: .number.precision(.fractionLength(field == .volume ? 0 : 2)))
                    .textFieldStyle(.roundedBorder).frame(width: 76).multilineTextAlignment(.trailing)
            }
            Slider(value: binding, in: range, step: step).accessibilityLabel(title)
        }
    }

    private func addTag() { if store.addTag(newTag) { newTag = "" } }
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
