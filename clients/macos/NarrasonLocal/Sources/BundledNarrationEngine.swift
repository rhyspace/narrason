import Foundation

/// App-owned child process. No listener, service registration or external runtime.
@MainActor
final class BundledNarrationEngine {
    private var process: Process?
    func cancel() { process?.terminate(); process = nil }
    func run(payload: Data, event: @escaping @MainActor ([String: Any]) throws -> Void) async throws {
        let root = Bundle.main.resourceURL!.appendingPathComponent("LocalEngine")
        let child = Process()
        child.executableURL = root.appendingPathComponent("node")
        child.arguments = [root.appendingPathComponent("engine.mjs").path, "--run"]
        let runtime = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NarrasonLocal/EngineRuntime")
        try FileManager.default.createDirectory(at: runtime, withIntermediateDirectories: true)
        child.currentDirectoryURL = runtime
        child.environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory()]
        let input = Pipe(), output = Pipe()
        child.standardInput = input; child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        try child.run()
        process = child
        defer { if child.isRunning { child.terminate() }; process = nil }
        // Pipe writes can block for large documents, so keep them off the main actor.
        let writer = Task.detached {
            try input.fileHandleForWriting.write(contentsOf: payload + Data([10]))
            try input.fileHandleForWriting.close()
        }
        var completed = false
        for try await line in output.fileHandleForReading.bytes.lines {
            try Task.checkCancellation()
            guard let data = line.data(using: .utf8),
                  let value = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            try event(value)
            if value["type"] as? String == "completed" { completed = true }
        }
        try await writer.value
        guard completed else { throw NSError(domain: "LocalEngine", code: 1, userInfo: [NSLocalizedDescriptionKey: "本地引擎提前退出，未生成完整音频。"] ) }
    }
}
