import CryptoKit
import Foundation
import NarrasonLocalSettings
import NarrasonTerminalCore

public enum NativeNarrationLog {
  public static func record(
    id: UUID, started: Date, source: String, request: TerminalSpeechRequest,
    configuration: TerminalReaderConfiguration, result: NativeNarrationResult? = nil,
    failure: Error? = nil
  ) -> TerminalConfigurationValue {
    let config = configuration.value
    let rules = config["oralization", "rules"].array
    let prompt =
      rules.isEmpty ? config["oralization", "prompt"].string : LocalOralizationRules.prompt(rules)
    let activeRules = rules.filter { $0["enabled"].bool != false }
    let cancelled = failure is CancellationError
    var value: TerminalConfigurationValue = .object([
      "id": .string(id.uuidString),
      "status": .string(failure == nil ? "succeeded" : cancelled ? "cancelled" : "failed"),
      "source": .string(source),
      "requestedAt": .string(ISO8601DateFormatter().string(from: started)),
      "completedAt": .string(ISO8601DateFormatter().string(from: Date())),
      "request": .object([
        "inputChars": .number(Double(request.input.utf16.count)),
        "personaId": .string(result?.personaID ?? request.voice),
      ]),
      "service": .object([
        "languageModel": config["provider", "llmModel"],
        "thinkingEnabled": config["provider", "llmThinking"],
        "localConfiguration": .object([
          "revision": .string(configuration.revision ?? ""),
          "rulesCount": .number(Double(activeRules.count)), "ruleIDs": .array(activeRules.map { $0["id"] }),
          "promptSha256": .string(
            SHA256.hash(data: Data(prompt.utf8)).map { String(format: "%02x", $0) }.joined()),
        ]),
      ]),
      "totalMs": .number(Date().timeIntervalSince(started) * 1000),
    ])
    if let id = configuration.libraryID {
      value["libraryID"] = .string(id.uuidString)
      value["service", "localConfiguration", "baseRevision"] = configuration.baseRevision.map(TerminalConfigurationValue.string) ?? .null
      value["service", "localConfiguration", "readerRevision"] = configuration.readerRevision.map(TerminalConfigurationValue.string) ?? .null
    }
    if let result {
      var details = result.diagnostics
      details["providerModel"] = .string(result.providerModel)
      details["textStats"] = .object([
        "inputChars": .number(Double(result.statistics.inputChars)),
        "oralizedChars": .number(Double(result.statistics.oralizedChars)),
        "targetRatio": .number(result.compression),
      ])
      let duration = (details["audioBytes"].number ?? 0) / Double(result.sampleRate * 2) * 1000
      details["metrics", "audioDurationMs"] = .number(duration)
      details["metrics", "actualCompressionRatio"] = .number(
        Double(result.statistics.oralizedChars) / Double(max(1, result.statistics.inputChars)))
      if duration > 0 {
        details["metrics", "rtf"] = .number((details["timings", "ttsMs"].number ?? 0) / duration)
      }
      value["result"] = details
      let persona = config["personas"].array.first { $0["id"].string == result.personaID }
      value["request", "personaName"] = persona?["name"] ?? .string(result.personaID)
      value["request", "speed"] = .number(result.speed)
      value["request", "oralizationRatio"] = .number(result.compression)
    }
    if let failure {
      value["error"] = .object([
        "code": .string(
          (failure as? NativeProviderFailure)?.code ?? (cancelled ? "cancelled" : "local_error"))
      ])
    }
    return value
  }
}

/// Mac's existing diagnostic reader can consume this archive unchanged.
public actor NativeNarrationLogArchive {
  public static let shared = NativeNarrationLogArchive()
  private let file: URL
  public init(file: URL? = nil) {
    self.file =
      file
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("NarrasonLocal/EngineRuntime/request-log.json")
  }
  public func append(_ record: TerminalConfigurationValue) throws {
    try LocalConfigurationRepository.rejectCredentials(record)
    var records =
      (try? Data(contentsOf: file)).flatMap {
        try? JSONDecoder().decode(TerminalConfigurationValue.self, from: $0)
      }?.array ?? []
    records.removeAll { $0["id"] == record["id"] }
    records.insert(record, at: 0)
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(TerminalConfigurationValue.array(records)).write(
      to: file, options: .atomic)
  }
}
