import NarrasonEngineCore
import AppKit
import SwiftUI
import NarrasonTerminalCore
import NarrasonLocalSettings
import UniformTypeIdentifiers

struct LocalDeveloperView: View {
    @ObservedObject var model: LocalMacModel
    @State private var tab = "模型与引擎"
    @State private var draft: TerminalConfigurationValue = .object([:])
    @State private var revision = ""
    @State private var loaded = false
    @State private var baselineDraft: TerminalConfigurationValue = .object([:])
    private var allRulesDocument: String { LocalOralizationRules.prompt(draft["oralization", "rules"].array, includeDisabled: true) }
    private var dirty: Bool { draft != baselineDraft || (bulkEditing && bulkText != allRulesDocument) }
    @State private var busy = false
    @State private var notice: String?
    @State private var editingRules = false
    @State private var draggingRule: String?
    @State private var bulkEditing = false
    @State private var bulkText = ""
    private let pages = ["模型与引擎", "口语化改造", "输出与合成", "运行记录"]
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("开发者").font(.title2.bold())
                Spacer()
                if dirty { Text("未保存").font(.caption).foregroundStyle(.orange) }
                Button("重新载入") { Task { await load() } }.disabled(dirty || busy)
                Button(dirty ? "保存" : editingRules ? "完成编辑" : "编辑") {
                    if dirty { Task { await save() } }
                    else { editingRules.toggle(); bulkEditing = false; draggingRule = nil }
                }.buttonStyle(.borderedProminent)
                    .disabled(busy || (dirty && model.readers.isDirty))
                    .accessibilityIdentifier("edit-save-developer")
            }.padding(20)
            if model.readers.isDirty { Text("请先保存或放弃人物页草稿，再保存全局配置。").font(.caption).foregroundStyle(.orange) }
            if let notice { Text(notice).font(.caption).textSelection(.enabled).padding(.horizontal, 20).padding(.bottom, 10) }
            Divider()
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(pages, id: \.self) { page in
                        Button { tab = page } label: {
                            Text(page).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                                .background(tab == page ? LibraryTheme.accent.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain)
                    }
                    Spacer()
                }.padding(12).frame(width: 160)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        switch tab {
                        case "模型与引擎": engine.disabled(!editingRules || busy)
                        case "口语化改造": oralization
                        case "输出与合成": delivery.disabled(!editingRules || busy)
                        default: LocalRunLogView()
                        }
                    }.padding(24).padding(.bottom, 150).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .task {
            if !loaded { await load() }
            model.saveDeveloper = { await save(); return !dirty }
            model.discardDeveloper = { draft = baselineDraft; bulkEditing = false; editingRules = false; bulkText = ""; model.developerDirty = false }
        }
        .onChange(of: dirty) { _, value in model.developerDirty = value }
        .onChange(of: busy) { _, value in model.developerBusy = value }
    }
    private var engine: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("阿里云百炼服务").font(.headline)
            Text("华北 2（北京）· Model Studio").foregroundStyle(.secondary)
            Toggle("启用 Token Plan（目前仅支持 3.0 Plus）", isOn: Binding(get: { draft["provider", "billingMode"].string != "payg" }, set: { enabled in
                draft["provider", "billingMode"] = .string(enabled ? "auto" : "payg")
                draft["provider", "workspaceId"] = .string("")
                draft["provider", "llmEndpoint"] = .string("https://" + (enabled ? "token-plan.cn-beijing.maas.aliyuncs.com" : "dashscope.aliyuncs.com") + "/compatible-mode/v1/responses")
            }))
            HStack(alignment: .top, spacing: 16) {
                accessCard("按量付费", host: "dashscope.aliyuncs.com", profile: .payAsYouGo)
                accessCard("Token Plan", host: "token-plan.cn-beijing.maas.aliyuncs.com", profile: .tokenPlan)
            }
            Text("仅明确的套餐额度耗尽或未购买响应触发自动模式的付费回退；普通限流、密钥错误和网络错误不触发回退。密钥单独保存到本 App 钥匙串，不包含在配置导出中。")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Text("模型配置").font(.headline)
            TextField("文本 Model ID", text: text("provider", "llmModel"))
            Toggle("启用改写模型推理", isOn: flag("provider", "llmThinking"))
            Picker("全局默认模型", selection: text("engine", "defaultModel")) {
                Text("3.1 Flash").tag("qwen-audio-3.1-tts-flash")
                Text("3.0 Flash").tag("qwen-audio-3.0-tts-flash")
                Text("3.0 Plus").tag("qwen-audio-3.0-tts-plus")
                Text("自动").tag("narrason-auto")
            }
            Text("默认关闭推理以缩短等待时间。压缩率与 Temperature 在人物页设置。自动模式在启用 Token Plan 时优先 3.0 Plus，明确额度错误时回退 3.0 Flash。")
                .font(.caption).foregroundStyle(.secondary)
        }.onChange(of: draft["engine", "defaultModel"]) { _, _ in draft["provider", "enabledModels"] = .array(["qwen-audio-3.1-tts-flash", "qwen-audio-3.0-tts-flash", "qwen-audio-3.0-tts-plus"].map { .string($0) }) }
    }
    private func accessCard(_ title: String, host: String, profile: LocalCredentialStore.Profile) -> some View {
        GroupBox(title) {
            VStack(alignment: .leading, spacing: 10) {
                if profile == .payAsYouGo {
                    SecureField(model.apiKeyConfigured ? "API Key 已保存；输入以替换" : "API Key", text: $model.apiKeyInput)
                    Button("保存 API Key") { model.saveCredential(profile) }.disabled(model.apiKeyInput.isEmpty)
                } else {
                    SecureField(model.tokenPlanKeyConfigured ? "API Key 已保存；输入以替换" : "API Key", text: $model.tokenPlanKeyInput)
                    Button("保存 API Key") { model.saveCredential(profile) }.disabled(model.tokenPlanKeyInput.isEmpty)
                }
                ForEach([("文本", "https://\(host)/compatible-mode/v1/responses"), ("SpeechSynthesizer", "https://\(host)/api/v1/services/audio/tts/SpeechSynthesizer"), ("复刻", "https://\(host)/api/v1/services/audio/tts/customization"), ("WebSocket", "wss://\(host)/api-ws/v1/inference")], id: \.0) { item in
                    VStack(alignment: .leading, spacing: 3) { Text(item.0).font(.caption.bold()); Text(item.1).font(.caption).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                        .frame(maxWidth: .infinity, alignment: .leading).padding(6).background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                }
                if let message = model.credentialMessage { Text(message).font(.caption) }
            }.padding(8).frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxWidth: .infinity)
    }
    private var oralization: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("处理流程与逻辑").font(.headline)
            Text("规则可随时开关。点击顶部保存后，新请求按列表顺序使用已开启的规则。下方统一口语化文档实时预览将使用的规则。")
                .font(.caption).foregroundStyle(.secondary)
            Text("原文 → 一次集成的 LLM 改写 → Qwen Audio TTS → 连续播放")
            Text("12,000 字符以内提交全文；超长文档优先按标题、自然段组织章节。每个单元使用一次 SSE 请求，完整句持续提交到同一 Qwen WebSocket 任务，收到 PCM 后立即播放。章节之间携带上一单元的衔接结尾，不按固定 500 字拆分改写。")
                .font(.callout).foregroundStyle(.secondary)
            Divider()
            HStack {
                Text("纯口语化规则").font(.headline)
                Spacer()
                if editingRules && !bulkEditing {
                    Button("添加规则") {
                        var rules = draft["oralization", "rules"].array
                        rules.append(.object(["id": .string("rule_" + UUID().uuidString.replacingOccurrences(of: "-", with: "")), "subject": .string("新规则"), "handling": .string("请填写处理方式")]))
                        setRules(rules)
                    }
                }
            }
            VStack(spacing: 8) {
                ForEach(draft["oralization", "rules"].array.map { $0["id"].string }, id: \.self) { ruleID in
                    if let index = draft["oralization", "rules"].array.firstIndex(where: { $0["id"].string == ruleID }) {
                        ruleRow(ruleID, index: index)
                            .onDrop(of: [UTType.utf8PlainText], delegate: LocalRuleDropDelegate(targetID: ruleID, enabled: editingRules && !bulkEditing, draggingID: $draggingRule) { source, target in
                                setRules(LocalOralizationRules.reordered(draft["oralization", "rules"].array, id: source, to: target))
                            })
                    }
                }
            }
            HStack {
                Text("统一口语化文档").font(.headline)
                Spacer()
                if !bulkEditing {
                    Button("批量导入") {
                        bulkText = allRulesDocument
                        bulkEditing = true; editingRules = true; draggingRule = nil
                    }.disabled(busy).accessibilityIdentifier("bulk-import-rules")
                }
            }
            if bulkEditing {
                Text("粘贴或直接编辑整段 Markdown，点击上方保存后同步为规则列表。每条规则使用标题和处理文字；普通全文也可作为一条规则导入。")
                    .font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $bulkText).font(.system(.callout, design: .monospaced))
                    .frame(minHeight: 360).padding(8)
                    .overlay { RoundedRectangle(cornerRadius: 8).stroke(LibraryTheme.accent.opacity(0.2)) }
                    .accessibilityLabel("批量规则 Markdown")
            } else {
                Text(LocalOralizationRules.prompt(draft["oralization", "rules"].array)).id(LocalOralizationRules.prompt(draft["oralization", "rules"].array)).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            }

        }
    }
    private func ruleRow(_ id: String, index: Int) -> some View {
        let rule = draft["oralization", "rules"].array[index]
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "zh_Hans")
        formatter.numberStyle = .spellOut
        let numeral = formatter.string(from: NSNumber(value: index + 1)) ?? String(index + 1)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if editingRules && !bulkEditing {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(.secondary).padding(5).contentShape(Rectangle())
                        .help("拖动排序").accessibilityLabel("拖动规则：" + rule["subject"].string)
                        .onDrag { draggingRule = id; return NSItemProvider(object: id as NSString) }
                }
                Text("规则\(numeral)：").fontWeight(.semibold)
                if editingRules && !bulkEditing {
                    TextField("规则内容", text: ruleText(index, "subject")).textFieldStyle(.roundedBorder)
                    Button(role: .destructive) {
                        var rules = draft["oralization", "rules"].array
                        rules.removeAll { $0["id"].string == id }; setRules(rules)
                    } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless).help("删除规则").accessibilityLabel("删除规则：" + rule["subject"].string)
                } else {
                    Text(rule["subject"].string).fontWeight(.semibold)
                    Spacer(minLength: 0)
                }
                Toggle("启用", isOn: Binding(
                    get: { draft["oralization", "rules"].array.first { $0["id"].string == id }?["enabled"].bool != false },
                    set: { enabled in
                        var rules = draft["oralization", "rules"].array
                        guard let index = rules.firstIndex(where: { $0["id"].string == id }) else { return }
                        var fields = rules[index].object
                        let original = baselineDraft["oralization", "rules"].array.first { $0["id"].string == id }
                        let originalValue = original?.object["enabled"]
                        fields["enabled"] = enabled == (originalValue?.bool ?? true) ? originalValue : .bool(enabled)
                        rules[index] = .object(fields)
                        setRules(rules)
                    }
                ))
                .toggleStyle(.switch)
                .fixedSize()
                .disabled(busy)
                .accessibilityLabel("启用规则：" + rule["subject"].string)
            }
            if editingRules && !bulkEditing {
                TextField("处理方式", text: ruleText(index, "handling"), axis: .vertical)
                    .lineLimit(2...12).textFieldStyle(.roundedBorder)
            } else {
                Text(rule["handling"].string).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(LibraryTheme.accent.opacity(draggingRule == id ? 0.10 : 0.025), in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(LibraryTheme.accent.opacity(0.14), lineWidth: 1) }
    }

    private var delivery: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("实时播放协议").font(.headline)
            Text("App 内部连续 PCM · Int16 LE · 单声道；收到第一帧即可播放。")
            Picker("TTS 文本提交模式", selection: text("server", "synthesisMode")) {
                Text("双向流式 · 完整句逐句提交").tag("duplex")
                Text("单向流式 · 完整口播稿一次提交").tag("single-input")
            }
            Text("人物开启情绪控制或表情拟声标签时自动使用单向流式。单次完整口播稿上限 20,000 字符，音频仍实时返回。").font(.caption).foregroundStyle(.secondary)
            sampleRate("PCM 采样率", "realtimeSampleRate")
            Divider()
            Text("完整音频输出（兼容）").font(.headline)
            Picker("默认文件格式", selection: text("output", "format")) { ForEach(["mp3", "pcm", "wav", "opus"], id: \.self) { Text($0.uppercased()).tag($0) } }
            sampleRate("文件采样率", "fileSampleRate")
            if draft["output", "format"].string == "opus" { number("Opus 码率（kbps）", "output", "bitRateKbps") }
            Text("完整文件参数随配置保存；App 实时播放始终使用上方 PCM 设置。当前 App 没有面向外部客户端的 HTTP 入口。").font(.caption).foregroundStyle(.secondary)
            Divider()
            Text("执行限制与配置").font(.headline)
            number("最大输入字符（1,000–200,000）", "chunking", "maxInputChars")
            number("最大并发朗读（1–16）", "server", "maxConcurrent")
            number("单终端最大等待队列（0–32）", "server", "maxQueue")
            Text("保留原配置的并发与等待队列参数；当前 Mac 同时执行一条讲述。监听地址和端口保留在兼容配置中，App 不开启监听。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private func text(_ group: String, _ key: String) -> Binding<String> { Binding(get: { draft[group, key].string }, set: { draft[group, key] = .string($0) }) }
    private func flag(_ group: String, _ key: String) -> Binding<Bool> { Binding(get: { draft[group, key].bool ?? false }, set: { draft[group, key] = .bool($0) }) }
    private func number(_ title: String, _ group: String, _ key: String) -> some View {
        HStack { Text(title); Spacer(); TextField(title, text: Binding(get: { draft[group, key].number.map { String(format: "%g", $0) } ?? draft[group, key].string }, set: { draft[group, key] = Double($0).map { .number($0) } ?? .string($0) })).frame(width: 120) }
    }
    private func sampleRate(_ title: String, _ key: String) -> some View {
        Picker(title, selection: Binding(get: { Int(draft["output", key].number ?? 24000) }, set: { draft["output", key] = .number(Double($0)) })) { ForEach([8000, 16000, 22050, 24000, 44100, 48000], id: \.self) { Text("\($0) Hz").tag($0) } }
    }
    private func ruleText(_ index: Int, _ field: String) -> Binding<String> { Binding(get: { draft["oralization", "rules"].array.indices.contains(index) ? draft["oralization", "rules"].array[index][field].string : "" }, set: { value in var rules = draft["oralization", "rules"].array; guard rules.indices.contains(index) else { return }; rules[index][field] = .string(value); setRules(rules) }) }
    private func setRules(_ rules: [TerminalConfigurationValue]) {
        draft["oralization", "rules"] = .array(rules)
        draft["oralization", "prompt"] = .string(LocalOralizationRules.prompt(rules))
    }
    private func derivePrompt() {
        draft["oralization", "prompt"] = .string(LocalOralizationRules.prompt(draft["oralization", "rules"].array))
    }
    private func load() async {
        do { let data = try await model.repository.exportConfiguration(); let envelope = try JSONDecoder().decode(TerminalConfigurationValue.self, from: data); draft = envelope["config"]; revision = envelope["configRevision"].string; baselineDraft = draft; loaded = true; notice = nil }
        catch { notice = error.localizedDescription }
    }
    private func save() async {
        guard !model.readers.isDirty else { notice = "请先保存或放弃人物页草稿，再保存全局配置。"; return }
        busy = true; defer { busy = false }
        do {
            if bulkEditing && bulkText != allRulesDocument { setRules(try LocalOralizationRules.parse(bulkText, existing: draft["oralization", "rules"].array)) }
            derivePrompt()
            try NativeEngineConfiguration.validate(draft)
            try await model.repository.saveGlobalConfiguration(draft, baselineRevision: revision)
            bulkEditing = false; editingRules = false; bulkText = ""
            await load(); await model.refreshPresentationConfiguration()
            if !model.readers.isDirty { await model.readers.reload() }
            notice = "配置已保存。下一次讲述使用新设置。"
        } catch { notice = error.localizedDescription }
    }

}

private struct LocalRuleDropDelegate: DropDelegate {
    let targetID: String
    let enabled: Bool
    @Binding var draggingID: String?
    let move: (String, String) -> Void
    func validateDrop(info: DropInfo) -> Bool { enabled && draggingID != nil }
    func dropEntered(info: DropInfo) {
        guard enabled, let source = draggingID, source != targetID else { return }
        withAnimation(.easeInOut(duration: 0.15)) { move(source, targetID) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: enabled && draggingID != nil ? .move : .forbidden) }
    func performDrop(info: DropInfo) -> Bool {
        guard enabled, draggingID != nil else { return false }
        draggingID = nil
        return true
    }
}
