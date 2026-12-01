import Foundation
import NarrasonLibraryCore
import NarrasonTerminalCore

/// App-owned voice workflow. Only explicit provider actions read the Keychain.
@MainActor public final class SharedVoiceService: TerminalReaderConfigurationService {
    let repository: LocalConfigurationRepository
    private var busy = false
    public init(repository: LocalConfigurationRepository,
                credentials: @escaping @MainActor () async throws -> [String:String],
                audition: @escaping @MainActor (TerminalConfigurationValue) async throws -> Data) {
        self.repository = repository; self.credentialProvider = credentials; self.audition = audition
    }
    public func configuration() async throws -> TerminalReaderConfiguration { try await repository.configuration() }
    public func availableConfiguration() async throws -> TerminalReaderConfiguration { try await configuration() }
    private func context(for config: TerminalReaderConfiguration) throws -> LibraryContext {
        let context = try LibrarySelection.current()
        guard config.libraryID == context.id else { throw TerminalReaderError("资料库已切换，此声音操作已停止。") }
        return context
    }
    private func resources(for config: TerminalReaderConfiguration) throws -> LocalVoiceResources {
        .init(context: try context(for: config))
    }
    public func save(_ draft: TerminalReaderConfiguration, baseline: TerminalReaderConfiguration) async throws -> TerminalReaderConfiguration {
        let result = try await repository.save(draft, baseline: baseline)
        guard result.cloudVoiceDeletion.pendingCount > 0, result.libraryID == LibrarySelection.selectedID else { return result }
        // Saving configuration succeeds independently of a provider/network failure.
        _ = try? await retryCloudVoiceDeletion()
        guard result.libraryID == LibrarySelection.selectedID else { return result }
        return try await configuration()
    }
    private var deleting = false
    public func retryCloudVoiceDeletion() async throws -> TerminalCloudVoiceDeletion {
        guard !deleting else { return try await configuration().cloudVoiceDeletion }
        deleting = true; defer { deleting = false }
        let current = try await configuration()
        guard current.cloudVoiceDeletion.pendingCount > 0 else { return current.cloudVoiceDeletion }
        let credentials = try await keys()
        // Provider voice management uses the pay-as-you-go customization endpoint,
        // matching the original service (including Plus voice IDs).
        guard let key = credentials["payAsYouGo"], !key.isEmpty else {
            throw TerminalReaderError("请先在本设备保存按量付费 API Key，再重试云端删除。")
        }
        let store = SharedReaderStore(context: try context(for: current))
        let deadline = Date().addingTimeInterval(60)
        var attempted = Set<String>()
        while Date() < deadline, let operation = try store.claimDeletion(excluding: attempted) {
            attempted.insert(operation.id)
            var request = URLRequest(url: URL(string: "https://dashscope.aliyuncs.com/api/v1/services/audio/tts/customization")!, timeoutInterval: min(15, deadline.timeIntervalSinceNow))
            request.httpMethod = "POST"
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["model":"voice-enrollment", "input":["action":"delete_voice", "voice_id":operation.id]])
            var succeeded = false
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse {
                    succeeded = CloudVoiceDeletionResponse.succeeded(status: http.statusCode, data: data)
                }
            } catch { /* Retain the pending entry, without recording upstream secrets. */ }
            try store.finishDeletion(id: operation.id, lease: operation.lease, succeeded: succeeded)
        }
        guard current.libraryID == LibrarySelection.selectedID else { throw TerminalReaderError("资料库已切换；原库的删除任务已保留。") }
        return try await configuration().cloudVoiceDeletion
    }
    private func sound(_ config: TerminalReaderConfiguration, _ readerID: String, _ soundID: String) throws -> (Int, Int) {
        guard let r = config.readers.firstIndex(where: { $0.id == readerID }),
              let s = config.value["personas"].array[r]["voice", "identities"].array.firstIndex(where: { $0["id"].string == soundID }) else {
            throw TerminalReaderError("人物或声音模块已不存在，请重新载入。")
        }
        return (r,s)
    }
    private func replacing(_ config: TerminalReaderConfiguration, reader: Int, sound: Int, value: TerminalConfigurationValue) -> TerminalReaderConfiguration {
        var draft = config
        var people = draft.value["personas"].array
        var sounds = people[reader]["voice", "identities"].array
        sounds[sound] = value
        people[reader]["voice", "identities"] = .array(sounds)
        people[reader]["updatedAt"] = .string(ISO8601DateFormatter().string(from: Date()))
        draft.value["personas"] = .array(people)
        return draft
    }
    public func upload(readerID: String, soundID: String, name: String, mimeType: String, data: Data) async throws -> TerminalReaderConfiguration {
        guard !busy else { throw TerminalReaderError("已有声音操作进行中，请稍后重试。") }
        busy = true; defer { busy = false }
        let types = ["audio/wav":"wav", "audio/x-wav":"wav", "audio/mpeg":"mp3", "audio/mp4":"m4a"]
        guard let suffix = types[mimeType], !data.isEmpty, data.count <= 20 * 1024 * 1024,
              !name.isEmpty, name.count <= 256 else { throw TerminalReaderError("模板须为 WAV、MP3 或 M4A，大小不超过 20 MB。") }
        let baseline = try await configuration()
        let (r,s) = try sound(baseline, readerID, soundID)
        let resource = try resources(for: baseline)
        let reference = try await Task.detached { try resource.put(data, under: "Avatars/\(readerID)/voices/\(soundID)/masters", extension: suffix) }.value
        var value = baseline.value["personas"].array[r]["voice", "identities"].array[s]
        value["masterFile"] = .string(reference); value["masterName"] = .string(name)
        value["masterMimeType"] = .string(mimeType == "audio/x-wav" ? "audio/wav" : mimeType)
        let result = try await save(replacing(baseline, reader:r, sound:s, value:value), baseline:baseline)
        return result
    }
    public func master(readerID: String, soundID: String) async throws -> Data {
        let config = try await configuration(); let (r,s) = try sound(config,readerID,soundID)
        let reference = config.value["personas"].array[r]["voice", "identities"].array[s]["masterFile"].string
        let resource = try resources(for: config)
        return try await Task.detached { try resource.read(reference) }.value
    }
    private let credentialProvider: @MainActor () async throws -> [String:String]
    private let audition: @MainActor (TerminalConfigurationValue) async throws -> Data
    private func keys() async throws -> [String:String] { try await credentialProvider() }
    public func clone(readerID: String, soundID: String, model: TerminalReaderVoiceModel, normalizeVolume: Bool) async throws -> TerminalReaderConfiguration {
        guard !busy else { throw TerminalReaderError("已有声音操作进行中，请稍后重试。") }
        busy = true; defer { busy = false }
        let baseline = try await configuration(); let (r,s) = try sound(baseline,readerID,soundID)
        var value = baseline.value["personas"].array[r]["voice", "identities"].array[s]
        let resource = try resources(for: baseline)
        let reference = value["masterFile"].string
        let audio = try await Task.detached { try resource.read(reference) }.value
        guard !audio.isEmpty, audio.count <= 20 * 1024 * 1024 else { throw TerminalReaderError("模板声音为空或超过 20 MB。") }
        let credentials = try await keys()
        let tokenPlan = model == .plus && baseline.value["provider", "billingMode"].string != "payg"
        let key = credentials[tokenPlan ? "tokenPlan" : "payAsYouGo"] ?? ""
        guard !key.isEmpty else { throw TerminalReaderError("请先在本设备保存所选模型对应的 API Key。") }
        let host = tokenPlan ? "token-plan.cn-beijing.maas.aliyuncs.com" : "dashscope.aliyuncs.com"
        var request = URLRequest(url: URL(string:"https://\(host)/api/v1/services/audio/tts/customization")!,timeoutInterval:120)
        request.httpMethod = "POST"; request.setValue("Bearer " + key,forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        let mime = value["masterMimeType"].string
        request.httpBody = try JSONSerialization.data(withJSONObject:["model":"voice-enrollment", "input":[
            "action":"create_voice", "target_model":model.rawValue,
            "prefix":"narrason" + UUID().uuidString.replacingOccurrences(of:"-",with:"").prefix(8),
            "url":"data:\(mime);base64," + audio.base64EncodedString(), "language_hints":["zh"],
            "enable_volume_normalization":String(normalizeVolume)]])
        // No fallback/retry: cloning is a billable side effect.
        let (data,response) = try await URLSession.shared.data(for:request)
        guard let http = response as? HTTPURLResponse else { throw TerminalReaderError("复刻接口未返回有效响应。") }
        guard (200..<300).contains(http.statusCode) else { throw TerminalReaderError("声音复刻失败（HTTP \(http.statusCode)），未自动重试或切换账号。") }
        let output = try JSONDecoder().decode(TerminalConfigurationValue.self,from:data)
        let voiceID = output["output", "voice_id"].string
        guard !voiceID.isEmpty else { throw TerminalReaderError("百炼未返回有效 Voice ID。") }
        // Preserve a recovery receipt before updating mutable configuration.
        let receipt: TerminalConfigurationValue = .object(["id":.string(UUID().uuidString),"readerID":.string(readerID),"soundID":.string(soundID),"model":.string(model.rawValue),"voiceID":.string(voiceID),"libraryID":.string(baseline.libraryID?.uuidString ?? ""),"configurationRevision":.string(baseline.revision ?? "")])
        let receiptData = try JSONEncoder().encode(receipt)
        let repositoryDirectory = repository.directory
        let outbox = repositoryDirectory.appendingPathComponent("Libraries/" + (baseline.libraryID?.uuidString.lowercased() ?? "unassigned") + "/VoiceReceipts")
        try FileManager.default.createDirectory(at: outbox, withIntermediateDirectories: true)
        try receiptData.write(to: outbox.appendingPathComponent(receipt["id"].string + ".json"), options: .atomic)
        var voices = value[model.voicesKey].array
        let oldID = value[model.voiceIDKey].string
        if !oldID.isEmpty, !voices.contains(where:{$0["voiceId"].string == oldID}) { voices.append(.object(["voiceId":.string(oldID)])) }
        if !voices.contains(where:{$0["voiceId"].string == voiceID}) { voices.append(.object(["voiceId":.string(voiceID),"createdAt":.string(ISO8601DateFormatter().string(from:Date()))])) }
        value[model.voicesKey] = .array(voices); value[model.voiceIDKey] = .string(voiceID)
        value["enableVolumeNormalization"] = .bool(normalizeVolume)
        let result = try await save(replacing(baseline,reader:r,sound:s,value:value),baseline:baseline)
        // A cloud outage must never hide a successfully created, locally saved voice.
        // The durable local receipt remains available if publication needs retrying.
        _ = try? await Task.detached { try resource.put(receiptData,under:"VoiceOperations/receipts",extension:"json") }.value
        return result
    }
    public func preview(readerID: String, soundID: String, model: TerminalReaderVoiceModel, text: String) async throws -> Data {
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty, text.utf16.count <= 240 else { throw TerminalReaderError("试听文案须为 1–240 字。") }
        let config = try await configuration(); _ = try sound(config,readerID,soundID)
        let credentials = try await keys()
        let payload: TerminalConfigurationValue = .object(["operation":.string("voice-preview"),"config":config.value,
            "readerID":.string(readerID),"soundID":.string(soundID),"model":.string(model.rawValue),"text":.string(text),
            "keys":.object(credentials.mapValues(TerminalConfigurationValue.string))])
        let audio = try await audition(payload)
        guard !audio.isEmpty else { throw TerminalReaderError("试听未返回音频。") }
        let resource = try resources(for: config)
        let previewAudio = audio
        _ = try? await Task.detached { try resource.put(previewAudio,under:"Avatars/\(readerID)/voices/\(soundID)/previews",extension:"mp3") }.value
        return audio
    }
    public func previewReader(_ readerID: String) async throws -> Data {
        let config = try await configuration()
        guard let person = config.readers.first(where:{$0.id == readerID}),
              let voice = person.value["voice", "identities"].array.first(where:{$0["id"] == person.value["voice", "activeIdentityId"]}) else { throw TerminalReaderError("请先选择人物当前使用的声音模块。") }
        let defaultModel = config.value["engine", "defaultModel"].string
        let model = TerminalReaderVoiceModel(rawValue: defaultModel)
            ?? (config.value["provider", "billingMode"].string == "payg" ? .flash : .plus)
        let prompt = voice["previewPrompt"].string.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await preview(readerID:readerID,soundID:voice["id"].string,model:model,
            text:prompt.isEmpty ? TerminalReaderSound.prompts.randomElement()! : prompt)
    }
}
