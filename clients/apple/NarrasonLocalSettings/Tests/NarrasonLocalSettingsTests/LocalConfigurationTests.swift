import Foundation
import Testing
import NarrasonTerminalCore
@testable import NarrasonLocalSettings

private func fixture() throws -> Data {
    // Existing native model creates all persona defaults; no production fixtures.
    let empty = TerminalEditableReader(value: .object([:]))
    var reader = empty.copyAsNewReader()
    reader.setText(.name, "测试人物")
    // Use the same constructor used by the native add-persona action.
    let value: TerminalConfigurationValue = .object([
        "config": .object([
            "personas": .array([reader.value]), "activePersonaId": .string(reader.id),
            "server": .object(["synthesisMode": .string("duplex"), "futureField": .number(42)]),
            "oralization": .object(["prompt": .string("保留服务器完整规则。")]),
            "provider": .object(["enabledModels": .array([])]),
        ]),
        "configRevision": .string("server-revision"),
    ])
    return try JSONEncoder().encode(value)
}

private func repository() throws -> (LocalConfigurationRepository, URL) {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    return (.init(directory: directory), directory)
}

@Test func nativeEditPersistsAndPreservesGlobalBaseline() async throws {
    let (store, directory) = try repository()
    defer { try? FileManager.default.removeItem(at: directory) }
    let data = try fixture()
    try await store.importBaseline(data)
    let baseline = try await store.configuration()
    var draft = baseline
    var readers = draft.readers
    readers[0].setText(.name, "修改后的名字")
    draft.readers = readers
    // A native caller cannot accidentally replace the server-owned settings.
    draft.value["server", "synthesisMode"] = .string("changed")
    let saved = try await store.save(draft, baseline: baseline)
    #expect(saved.readers[0].name == "修改后的名字")
    #expect(saved.value["server"] == baseline.value["server"])
    #expect(saved.value["oralization"] == baseline.value["oralization"])
    #expect(try Data(contentsOf: directory.appendingPathComponent("server-baseline.json")) == data)
    let reopened = LocalConfigurationRepository(directory: directory)
    #expect(try await reopened.configuration().readers == saved.readers)
    await #expect(throws: (any Error).self) { try await store.save(draft, baseline: baseline) }
    await #expect(throws: (any Error).self) { try await store.importBaseline(data) }
}

@Test func credentialFieldsAreRejectedWithoutWritingFiles() async throws {
    let (store, directory) = try repository()
    defer { try? FileManager.default.removeItem(at: directory) }
    var value = try JSONDecoder().decode(TerminalConfigurationValue.self, from: fixture())
    value["config", "api_key"] = .string("dummy-only")
    let data = try JSONEncoder().encode(value)
    await #expect(throws: (any Error).self) { try await store.importBaseline(data) }
    #expect(await !store.hasConfiguration())
    #expect(!FileManager.default.fileExists(atPath: directory.path))
}

@Test @MainActor func originalEditorUsesInjectedRepository() async throws {
    let (store, directory) = try repository()
    defer { try? FileManager.default.removeItem(at: directory) }
    try await store.importBaseline(fixture())
    let editor = TerminalReaderEditorModel(serviceURL: URL(string: "https://local-settings.invalid")!,
        cacheRoot: directory.appendingPathComponent("cache"), serviceFactory: { _ in store }, onSaved: {})
    await editor.reload()
    #expect(editor.readers.count == 1)
    editor.update { $0.setNumber(.compression, 0.8) }
    #expect(await editor.save())
    #expect(try await store.configuration().readers[0].number(.compression) == 0.8)
}

@Test func restoredDraftWithoutEnvelopeRevisionRetainsConflictProtection() async throws {
    let (store, directory) = try repository()
    defer { try? FileManager.default.removeItem(at: directory) }
    try await store.importBaseline(fixture())
    let snapshot = try await store.configuration()
    let restoredBaseline = TerminalReaderConfiguration(value: snapshot.value)
    var draft = restoredBaseline
    var readers = draft.readers
    readers[0].tags = ["本地测试"]
    draft.readers = readers
    #expect(try await store.save(draft, baseline: restoredBaseline).readers[0].tags == ["本地测试"])
    await #expect(throws: (any Error).self) { try await store.save(draft, baseline: restoredBaseline) }
}


@Test func developerSavePreservesPeopleBaselineAndRejectsStaleRevision() async throws {
    let (store, directory) = try repository()
    defer { try? FileManager.default.removeItem(at: directory) }
    let original = try fixture()
    try await store.importBaseline(original)
    let state = try JSONDecoder().decode(TerminalConfigurationValue.self, from: await store.exportConfiguration())
    var config = state["config"]
    config["server", "synthesisMode"] = .string("single-input")
    config["provider", "llmModel"] = .string("fixture-model")
    config["personas"] = .array([])
    await #expect(throws: (any Error).self) { try await store.saveGlobalConfiguration(config, baselineRevision: state["configRevision"].string) }
    config["personas"] = state["config", "personas"]
    try await store.saveGlobalConfiguration(config, baselineRevision: state["configRevision"].string)
    let updated = try JSONDecoder().decode(TerminalConfigurationValue.self, from: await store.exportConfiguration())
    #expect(updated["config", "server", "synthesisMode"].string == "single-input")
    #expect(updated["config", "provider", "llmModel"].string == "fixture-model")
    #expect(updated["config", "personas"] == state["config", "personas"])
    #expect(updated["config", "server", "futureField"].number == 42)
    #expect(try Data(contentsOf: directory.appendingPathComponent("server-baseline.json")) == original)
    await #expect(throws: (any Error).self) { try await store.saveGlobalConfiguration(config, baselineRevision: state["configRevision"].string) }
    config["apiKey"] = .string("dummy")
    await #expect(throws: (any Error).self) { try await store.saveGlobalConfiguration(config, baselineRevision: updated["configRevision"].string) }
}

@Test func orderedRulesPersistWithMatchingExecutionPrompt() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let repository = LocalConfigurationRepository(directory: directory)
    try await repository.importBaseline(fixture())
    let initial = try JSONDecoder().decode(TerminalConfigurationValue.self, from: await repository.exportConfiguration())
    func rule(_ id: String) -> TerminalConfigurationValue { .object(["id": .string(id), "subject": .string(id), "handling": .string("执行" + id)]) }
    let rules = [rule("basics"), rule("structure"), rule("first-person")]
    #expect(LocalOralizationRules.reordered(rules, id: "basics", to: "first-person").map { $0["id"].string } == ["structure", "first-person", "basics"])
    let reordered = LocalOralizationRules.reordered(rules, id: "first-person", to: "structure")
    #expect(reordered.map { $0["id"].string } == ["basics", "first-person", "structure"])
    #expect(LocalOralizationRules.reordered(reordered, id: "first-person", to: "first-person") == reordered)
    #expect(LocalOralizationRules.reordered(rules, id: "missing", to: "basics") == rules)
    #expect(LocalOralizationRules.reordered(rules, id: "first-person", to: "missing") == rules)
    #expect(LocalOralizationRules.reordered(reordered, id: "first-person", to: "structure") == rules)
    var config = initial["config"]
    config["oralization", "rules"] = .array(reordered)
    config["oralization", "prompt"] = .string(LocalOralizationRules.prompt(reordered))
    try await repository.saveGlobalConfiguration(config, baselineRevision: initial["configRevision"].string)
    let saved = try JSONDecoder().decode(TerminalConfigurationValue.self, from: await repository.exportConfiguration())
    #expect(saved["config", "oralization", "rules"] == .array(reordered))
    #expect(saved["config", "oralization", "prompt"].string.contains("1. first-person\n处理：执行first-person\n\n2. structure"))
}

@Test func bulkMarkdownRoundTripAndValidation() throws {
    func rule(_ id: String, _ name: String, _ body: String) -> TerminalConfigurationValue { .object(["id": .string(id), "subject": .string(name), "handling": .string(body)]) }
    let original = [rule("basics", "基本规则", "保留事实。"), rule("first-person", "人称和开场白", "用讲述者姓名自我介绍。")]
    let document = LocalOralizationRules.prompt(original)
    #expect(try LocalOralizationRules.parse(document, existing: original) == original)
    let changed = try LocalOralizationRules.parse(document.replacingOccurrences(of: "用讲述者姓名自我介绍。", with: "全文使用第一人称。"), existing: original)
    #expect(changed[1]["id"].string == "first-person")
    #expect(changed[1]["handling"].string == "全文使用第一人称。")
    let markdown = "## 人称和开场白\n全文第一人称。\n\n## 基本规则\n处理：保留数字。"
    let reordered = try LocalOralizationRules.parse(markdown, existing: original)
    #expect(reordered.map { $0["id"].string } == ["first-person", "basics"])
    #expect(reordered[1]["handling"].string == "保留数字。")
    let plain = "直接处理整段规则。\n不要丢失这句话。"
    #expect(try LocalOralizationRules.parse(plain, existing: [])[0]["handling"].string == plain)
    let bodyWithList = "## 规则一：列表处理\n处理：保留以下内容：\n1. 先保留数字\n2. 再转换格式\n```\n# 代码示例\n```"
    let list = try LocalOralizationRules.parse(bodyWithList, existing: [])
    #expect(list.count == 1)
    #expect(list[0]["handling"].string.contains("2. 再转换格式\n```\n# 代码示例"))
    #expect(throws: (any Error).self) { try LocalOralizationRules.parse("   ", existing: original) }
    #expect(throws: (any Error).self) { try LocalOralizationRules.parse("## 空规则", existing: original) }
    #expect(throws: (any Error).self) { try LocalOralizationRules.parse("基本规则\n处理：", existing: original) }
}

@Test func disabledRulesStayEditableAndAreOmittedFromExecution() throws {
    let basic: TerminalConfigurationValue = .object(["id": .string("basics"), "subject": .string("基本规则"), "handling": .string("保留事实。")])
    let optional: TerminalConfigurationValue = .object(["id": .string("structure"), "subject": .string("结构"), "handling": .string("调整结构。"), "enabled": .bool(false)])
    let rules = [basic, optional]
    let prompt = LocalOralizationRules.prompt(rules)
    #expect(prompt.contains("保留事实。"))
    #expect(!prompt.contains("调整结构。"))
    #expect(LocalOralizationRules.prompt([optional]).contains("暂无规则"))
    let bulk = LocalOralizationRules.prompt(rules, includeDisabled: true)
    #expect(try LocalOralizationRules.parse(bulk, existing: rules) == rules)
    let imported = try LocalOralizationRules.parse("## 基本规则\n保留事实。\n\n## 新规则\n试用新规则。\n\n## 结构\n保留标题。", existing: rules)
    #expect(imported.last?["id"].string == "structure")
    #expect(imported.last?["enabled"].bool == false)
    #expect(imported.last?["handling"].string == "保留标题。")
}
