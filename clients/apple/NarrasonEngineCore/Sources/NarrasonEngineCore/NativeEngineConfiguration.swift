import Foundation
import NarrasonLocalSettings
import NarrasonTerminalCore

/// Shared execution/editor validation. No subprocess, provider call or credential lookup.
public enum NativeEngineConfiguration {
  public static func validate(_ config: TerminalConfigurationValue) throws {
    try LocalConfigurationRepository.rejectCredentials(config)
    try TerminalReaderConfiguration(value: config).validate()
    let models = [
      "qwen-audio-3.0-tts-flash", "qwen-audio-3.1-tts-flash", "qwen-audio-3.0-tts-plus",
    ]
    guard config["version"].number == 3,
      (["narrason-auto"] + models).contains(config["engine", "defaultModel"].string),
      ["auto", "payg", "token-plan"].contains(config["provider", "billingMode"].string),
      !config["provider", "llmModel"].string.isEmpty,
      config["provider", "llmModel"].string.utf16.count <= 128,
      [8000.0, 16000, 22050, 24000, 44100, 48000].contains(
        config["output", "realtimeSampleRate"].number ?? 24000),
      ["duplex", "single-input"].contains(config["server", "synthesisMode"].string)
    else { throw TerminalReaderError("配置包含无效的模型、计费通道或合成参数。") }
    if config["provider", "enabledModels"] != .null {
      let enabled = config["provider", "enabledModels"].array.map(\.string)
      let selected = config["engine", "defaultModel"].string
      guard !enabled.isEmpty, enabled.allSatisfy(models.contains),
        selected == "narrason-auto" || enabled.contains(selected)
      else { throw TerminalReaderError("默认模型未启用或启用列表无效。") }
    }
    for (section, field, range) in [
      ("server", "port", 1.0...65535), ("server", "maxQueue", 0...32),
      ("server", "maxConcurrent", 1...16), ("output", "bitRateKbps", 6...510),
      ("chunking", "targetChars", 120...2000), ("chunking", "maxInputChars", 1000...200000),
      ("chunking", "pauseMs", 0...2000),
    ] {
      if config[section, field] != .null {
        guard let number = config[section, field].number, number.isFinite, range.contains(number),
          number.rounded() == number
        else { throw TerminalReaderError("配置参数超出范围：" + section + "." + field) }
      }
    }
    if config["output", "format"] != .null,
      !["pcm", "mp3", "wav", "opus"].contains(config["output", "format"].string)
    {
      throw TerminalReaderError("音频格式无效。")
    }
    let rules = config["oralization", "rules"].array
    var ids = Set<String>()
    guard rules.count <= 24, config["oralization", "prompt"].string.utf16.count <= 8000 else {
      throw TerminalReaderError("规则或提示词过长。")
    }
    for rule in rules {
      guard
        rule["id"].string.range(of: "^[A-Za-z][A-Za-z0-9_-]{0,63}$", options: .regularExpression)
          != nil,
        ids.insert(rule["id"].string).inserted,
        !rule["subject"].string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
        rule["subject"].string.utf16.count <= 120,
        !rule["handling"].string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
        rule["handling"].string.utf16.count <= 800
      else { throw TerminalReaderError("规则须有唯一 ID、内容和处理方式，且不超过长度限制。") }
    }
  }
}
