import Foundation
import NarrasonTerminalCore

@main struct NativeReaderTask {
    static func main() async throws {
        let args = CommandLine.arguments
        guard args.count >= 3 else { throw TerminalReaderError("action and output path required") }
        let service = TerminalReaderService(serviceURL: URL(string:"http://127.0.0.1:17831")!)
        let action = args[1], output = URL(fileURLWithPath: args[2])
        let id = "xiaolinshuo"
        let baseline = try await service.configuration()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        func saveConfig(_ config: TerminalReaderConfiguration) throws { try encoder.encode(config.value).write(to: output) }
        switch action {
        case "create":
            guard baseline.readers.allSatisfy({ $0.id != id && $0.name != "小Lin说" }) else { throw TerminalReaderError("Reader already exists; refusing duplicate") }
            var new = baseline.readers[0].copyAsNewReader()
            new.id = id
            new.setText(.name,"小Lin说")
            new.tags = ["财经", "经济", "金融", "商业"]
            new.setText(.language,"表达自然，保持知识型讲述者的清晰感；遇到复杂概念时优先解释再展开。")
            new.setText(.richLanguageTags,"")
            new.setText(.instructions,"")
            new.setNumber(.compression,0.7); new.setNumber(.temperature,0.3)
            new.setNumber(.speed,1); new.setNumber(.pitch,1); new.setNumber(.volume,50)
            var sound = new.sounds[0]; sound.name = "本人公开节目 · 22 秒模板"
            sound.previewPrompt = TerminalReaderSound.prompts.randomElement()!
            new.sounds = [sound]; new.activeSoundID = sound.id
            var draft = baseline; draft.readers.append(new)
            let config = try await service.save(draft, baseline:baseline)
            try saveConfig(config)
            print("Created \(id), sound \(sound.id), default preserved: \(config.defaultReaderID)")
        case "upload":
            guard let reader = baseline.readers.first(where:{$0.id == id}), args.count == 4 else { throw TerminalReaderError("Reader or audio path missing") }
            let file = URL(fileURLWithPath:args[3])
            let config = try await service.upload(readerID:id,soundID:reader.activeSoundID,name:file.lastPathComponent,mimeType:"audio/wav",data:Data(contentsOf:file))
            try saveConfig(config); print("Master uploaded using native shared service")
        case "clone":
            guard let reader = baseline.readers.first(where:{$0.id == id}), args.count == 4, let model = TerminalReaderVoiceModel(rawValue:args[3]) else { throw TerminalReaderError("Reader or model missing") }
            let config = try await service.clone(readerID:id,soundID:reader.activeSoundID,model:model,normalizeVolume:true)
            try saveConfig(config)
            let saved = config.readers.first(where:{$0.id == id})!
            print("\(model.title): \(saved.sounds.first(where:{$0.id == saved.activeSoundID})!.voiceID(model))")
        case "plus-payg":
            let originalProvider = baseline.value["provider"]
            var routed = baseline.value; routed["provider", "billingMode"] = .string("payg")
            func put(_ value: TerminalConfigurationValue, revision: String?) async throws -> TerminalReaderConfiguration {
                let transport = TerminalConfigurationTransport(serviceURL:URL(string:"http://127.0.0.1:17831")!)
                var headers = ["content-type":"application/json", "x-narrason-cloud-voice-deletion":"1"]
                if let revision { headers["if-match"] = revision }
                let request = try transport.request(path:"/api/config",method:"PUT",body:encoder.encode(value),headers:headers)
                let (data,response) = try await URLSession.shared.data(for:request)
                guard let http=response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw TerminalReaderError("Route save failed: " + String(decoding:data,as:UTF8.self)) }
                return try TerminalReaderConfiguration(responseData:data)
            }
            let activeRoute = try await put(routed,revision:baseline.revision)
            func restore() async throws {
                let latest = try await service.configuration()
                guard latest.value["provider"] == activeRoute.value["provider"] else { throw TerminalReaderError("Provider changed concurrently; refusing to overwrite it") }
                var value=latest.value;value["provider"]=originalProvider
                let restored=try await put(value,revision:latest.revision)
                try encoder.encode(restored.value).write(to:output.deletingLastPathComponent().appendingPathComponent("config-route-restored.json"))
                print("Original provider route restored")
            }
            do {
                let reader = activeRoute.readers.first(where:{$0.id==id})!
                let cloned = try await service.clone(readerID:id,soundID:reader.activeSoundID,model:.plus,normalizeVolume:true)
                try saveConfig(cloned)
                print("Plus: \(cloned.readers.first(where:{$0.id==id})!.sounds[0].voiceID(.plus))")
                let sound=cloned.readers.first(where:{$0.id==id})!.sounds[0]
                let preview=try await service.preview(readerID:id,soundID:sound.id,model:.plus,text:sound.previewPrompt)
                try preview.write(to:output.deletingLastPathComponent().appendingPathComponent("plus-preview.audio"))
                try await restore()
            } catch {
                let cause=error
                try await restore()
                throw cause
            }
        case "pipeline":
            try await service.previewReader(id).write(to:output)
            print("Native reader complete-pipeline preview saved")
        case "preview":
            guard let reader = baseline.readers.first(where:{$0.id == id}), args.count == 4, let model = TerminalReaderVoiceModel(rawValue:args[3]) else { throw TerminalReaderError("Reader or model missing") }
            let sound = reader.sounds.first(where:{$0.id == reader.activeSoundID})!
            try await service.preview(readerID:id,soundID:sound.id,model:model,text:sound.previewPrompt).write(to:output)
            print("Preview saved: \(sound.previewPrompt)")
        case "master":
            guard let reader = baseline.readers.first(where:{$0.id == id}) else { throw TerminalReaderError("Reader missing") }
            try await service.master(readerID:id,soundID:reader.activeSoundID).write(to:output)
            print("Retrieved saved master")
        case "avatar":
            guard let index = baseline.readers.firstIndex(where:{$0.id == id}), args.count == 4 else { throw TerminalReaderError("Reader or avatar missing") }
            let bytes=try Data(contentsOf:URL(fileURLWithPath:args[3]));let avatar="data:image/jpeg;base64,"+bytes.base64EncodedString()
            guard avatar.count <= 100000 else { throw TerminalReaderError("Avatar too large") }
            var reader=baseline.readers[index];reader.setText(.avatar,avatar);reader.touch()
            var draft=baseline;draft.readers[index]=reader
            try saveConfig(try await service.save(draft,baseline:baseline));print("Avatar saved using native shared service")
        case "inspect":try saveConfig(baseline);print("Read native configuration")
        default:throw TerminalReaderError("Unknown action")
        }
    }
}
