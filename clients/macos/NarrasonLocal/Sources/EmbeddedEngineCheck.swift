import Foundation
import Security

@MainActor
enum EmbeddedEngineCheck {
    static func run() async {
        let engine = BundledNarrationEngine()
        let live = CommandLine.arguments.contains("--embedded-engine-live-test")
        let timeout = Task { try? await Task.sleep(for: .seconds(live ? 90 : 12)); guard !Task.isCancelled else { return }; engine.cancel(); print("Engine check timed out"); exit(1) }
        defer { timeout.cancel() }
        do {
            var payload: Data
            if live {
                let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                let data = try Data(contentsOf: root.appendingPathComponent("NarrasonLocal/Settings/configuration.json"))
                let envelope = try JSONSerialization.jsonObject(with: data) as! [String: Any]
                let interactive = CommandLine.arguments.contains("--authorize-credentials")
                SecKeychainSetUserInteractionAllowed(interactive)
                let store = LocalCredentialStore()
                let keys = ["payAsYouGo": try store.read(.payAsYouGo, interactive: interactive) ?? "", "tokenPlan": try store.read(.tokenPlan, interactive: interactive) ?? ""]
                payload = try JSONSerialization.data(withJSONObject: ["config": envelope["config"]!, "keys": keys, "text": "这是一条本地独立讲述验证。人物选择、口语化处理和语音生成都在当前应用中执行。"])
            } else { payload = Data("{\"config\":{},\"keys\":{},\"text\":\"fixture\"}".utf8) }
            var frames = 0
            try await engine.run(payload: payload) { event in
                switch event["type"] as? String {
                case "audio": frames += 1
                case "progress": print("Local pipeline progress")
                case "identity": print("Persona resolved")
                case "script": print("Oralization received")
                case "completed": print("Generation completed; PCM frames: \(frames)")
                case "error":
                    if live { throw NSError(domain: "EngineCheck", code: 1, userInfo: [NSLocalizedDescriptionKey: "Provider operation failed; values not logged"]) }
                    print("Packaged sandboxed engine stdin/stdout: OK"); exit(0)
                default: break
                }
            }
            if live { exit(frames > 0 ? 0 : 1) }
            exit(1)
        } catch {
            if !live { print("Packaged engine validation finished (check error event separately)") }
            else { print("Live engine check failed (\((error as NSError).domain):\((error as NSError).code)); no credential values logged") }
            exit(1)
        }
    }
}
