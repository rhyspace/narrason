#if targetEnvironment(simulator)
import Foundation
import NarrasonLibraryCore
import NarrasonLocalSettings
import NarrasonTerminalCore

/// Explicit launch-only, provider-free acceptance in the Simulator sandbox.
/// This path is absent from device builds and never touches a user's cloud root.
@MainActor enum LibrarySimulatorAcceptance {
    static func runIfRequested() {
        guard CommandLine.arguments.contains("--library-acceptance") else { return }
        let reports = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let output = reports.appendingPathComponent("LibraryAcceptance.json")
        do {
            let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Narrason/SimulatorAcceptance/" + UUID().uuidString)
            func library(_ name: String) throws -> LibraryContext {
                let folder = root.appendingPathComponent(name)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                return try LibraryAdoption.adopt(root: folder, inventory: LibraryInventory.scan(root: folder), reportDirectory: root.appendingPathComponent("Reports"))
            }
            let a = try library("验收库-A"), b = try library("验收库-B")
            var reader = TerminalEditableReader(value: .object([:])).copyAsNewReader()
            reader.value["language", "targetRatio"] = .number(0.6)
            let fixture: TerminalConfigurationValue = .object(["configRevision": .string(UUID().uuidString), "config": .object([
                "version": .number(3), "activePersonaId": .string(reader.id), "personas": .array([reader.value]),
                "engine": .object(["defaultModel": .string("narrason-auto")]), "server": .object(["synthesisMode": .string("duplex")]),
                "output": .object(["realtimeSampleRate": .number(24000)]), "provider": .object(["llmModel": .string("simulator-fixture"), "billingMode": .string("auto")])])])
            let data = try JSONEncoder().encode(fixture)
            _ = try SharedConfigurationStore(context: a).publish(data); _ = try SharedConfigurationStore(context: b).publish(data)
            try LibrarySelection.select(a)
            let first = TerminalHistoryStore(context: a), second = TerminalHistoryStore(context: b)
            let configuration = try SharedConfigurationStore(context: a).readConfiguration()
            guard configuration.terminalConfiguration != nil else { throw LibraryError("模拟器配置无法显示人物") }
            let recording = TerminalHistoryRecording(store: first)
            recording.sampleRate = 24000; recording.title = "资料库隔离验收（模拟器）"; recording.script = "本录音为静音验收样本，未调用模型。"
            recording.append(Data(repeating: 0, count: 24000 * 2 * 30))
            if let error = recording.finish(request: .init(input: "模拟器验收原文", voice: reader.id, oralizationRatio: nil, speed: nil, terminalId: NarrasonTerminalContract.iOSTerminalID), statistics: nil) { throw LibraryError(error) }
            let entry = try require(first.entries().first, "A 录音未发布")
            _ = try first.saveForLater("仅属于 A 的稍后听")
            let reference = try LocalVoiceResources(context: a).put(Data([1,2,3]), under: "Avatars/test/voices/sample", extension: "wav")
            try LibrarySelection.select(b)
            guard try LibrarySelection.current().id == b.id, try second.entries().isEmpty, second.cachedEntries().isEmpty,
                  try second.listenLaterEntries().isEmpty else { throw LibraryError("B 接收了 A 的资料") }
            var rejected = 0
            do { _ = try second.wavData(for: entry) } catch { rejected += 1 }
            do { try second.setFavorite(entry, to: true) } catch { rejected += 1 }
            do { _ = try LocalVoiceResources(context: b).read(reference) } catch { rejected += 1 }
            do { _ = try SharedReaderStore(context: b).save(configuration, baseline: configuration, base: SharedConfigurationStore(context: b).readConfiguration()) } catch { rejected += 1 }
            guard rejected == 4 else { throw LibraryError("跨库操作没有被完整阻止") }
            let log: TerminalConfigurationValue = .object(["id": .string(UUID().uuidString), "libraryID": .string(a.id.uuidString), "status": .string("succeeded")])
            try LibraryRunLogs(context: a, deviceID: UUID()).append(log)
            guard try LibraryRunLogs(context: b, deviceID: UUID()).records().isEmpty else { throw LibraryError("日志进入了 B") }
            try LibrarySelection.select(a)
            guard try LibrarySelection.current().id == a.id, try first.wavData(for: entry).count > 44 else { throw LibraryError("切回 A 后无法回放") }
            try JSONSerialization.data(withJSONObject: ["passed": true, "libraryA": a.id.uuidString, "libraryB": b.id.uuidString, "rejectedForeignOperations": rejected, "recordingsInA": 1, "recordingsInB": 0, "providerCalls": 0], options: [.prettyPrinted, .sortedKeys]).write(to: output, options: .atomic)
        } catch {
            try? JSONSerialization.data(withJSONObject: ["passed": false, "error": error.localizedDescription], options: [.prettyPrinted]).write(to: output, options: .atomic)
        }
    }
    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw LibraryError(message) }; return value
    }
}
#endif
