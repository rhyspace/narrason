import Foundation
import NarrasonTerminalCore

/// Defers even URLSessionWebSocketTask.resume until the first protocol command.
@MainActor final class NativeLazyConnection: NativeSynthesisConnection {
  private let factory: @MainActor () -> any NativeSynthesisConnection
  private var connection: (any NativeSynthesisConnection)?
  init(_ factory: @escaping @MainActor () -> any NativeSynthesisConnection) {
    self.factory = factory
  }
  private func resolve() -> any NativeSynthesisConnection {
    if let connection { return connection }
    let value = factory()
    connection = value
    return value
  }
  func send(_ value: TerminalConfigurationValue) async throws { try await resolve().send(value) }
  func receive() async throws -> NativeProviderFrame { try await resolve().receive() }
  func close() { connection?.close() }
}

extension NativeNarrationEngine {
  /// Shared bounded native-model audition. Does not classify/rewrite or change billing routes.
  public func preview(_ payload: TerminalConfigurationValue) async throws -> Data {
    let model = payload["model"].string
    let config = payload["config"]
    let text = payload["text"].string
    guard
      ["qwen-audio-3.0-tts-flash", "qwen-audio-3.1-tts-flash", "qwen-audio-3.0-tts-plus"].contains(
        model),
      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf16.count <= 240,
      let person = config["personas"].array.first(where: {
        $0["id"].string == payload["readerID"].string
      }),
      let sound = person["voice", "identities"].array.first(where: {
        $0["id"].string == payload["soundID"].string
      })
    else { throw TerminalReaderError("试听参数、人物或声音无效。") }
    let field =
      model.contains("3.1")
      ? "flash31VoiceId" : model.hasSuffix("plus") ? "plusVoiceId" : "flashVoiceId"
    let token = model.hasSuffix("plus") && config["provider", "billingMode"].string != "payg"
    let key = payload["keys", token ? "tokenPlan" : "payAsYouGo"].string
    let voice = sound[field].string
    guard !key.isEmpty, !voice.isEmpty else {
      throw TerminalReaderError("请先保存对应的 API Key 并完成音色复刻。")
    }
    let socket = transport.connect(key: key, tokenPlan: token)
    defer { socket.close() }
    let id = UUID().uuidString.replacingOccurrences(of: "-", with: "")
    func command(_ action: String, _ body: TerminalConfigurationValue) -> TerminalConfigurationValue
    {
      .object([
        "header": .object([
          "action": .string(action), "task_id": .string(id), "streaming": .string("duplex"),
        ]), "payload": body,
      ])
    }
    let parameters: TerminalConfigurationValue = .object([
      "voice": .string(voice), "text_type": .string("PlainText"), "format": .string("mp3"),
      "sample_rate": .number(config["output", "fileSampleRate"].number ?? 24000),
      "volume": .number(person["voice", "volume"].number ?? 50),
      "rate": .number(person["voice", "speed"].number ?? 1),
      "pitch": .number(person["voice", "pitch"].number ?? 1),
      "instruction": .string(
        person["performance", "instructionsEnabled"].bool == true
          ? person["performance", "instructions"].string : ""), "enable_ssml": .bool(false),
    ])
    try await socket.send(
      command(
        "run-task",
        .object([
          "task_group": .string("audio"), "task": .string("tts"),
          "function": .string("SpeechSynthesizer"), "model": .string(model),
          "parameters": parameters, "input": .object([:]),
        ])))
    var audio = Data()
    var submitted = false
    while true {
      try Task.checkCancellation()
      switch try await socket.receive() {
      case .audio(let bytes):
        guard audio.count + bytes.count <= 12 * 1024 * 1024 else {
          throw TerminalReaderError("试听音频超过限制。")
        }
        audio.append(bytes)
      case .event(let event):
        try Self.checkEvent(event, taskID: id)
        switch event["header", "event"].string {
        case "task-started":
          guard !submitted else { throw NativeProviderFailure(code: "DuplicateTaskStarted") }
          submitted = true
          try await socket.send(
            command("continue-task", .object(["input": .object(["text": .string(text)])])))
          try await socket.send(command("finish-task", .object(["input": .object([:])])))
        case "task-finished":
          guard submitted, !audio.isEmpty else { throw NativeProviderFailure(code: "EmptyPreview") }
          return audio
        default: break
        }
      }
    }
  }
}
