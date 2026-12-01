import Foundation
import NarrasonTerminalCore

/// Pure text preparation off the UI actor. Provider limits use Unicode scalars;
/// input/output metadata retains the legacy UTF-16 counting contract.
enum NativeDocument {
  static func sections(_ input: String, limit: Int = 12000) -> [String] {
    guard input.utf16.count > limit else { return [normalize(input)] }
    let heading = input.range(of: #"(?m)^\s*#{1,3}\s+"#, options: .regularExpression) != nil
    let html = input.range(of: #"(?i)<h[1-3]\b"#, options: .regularExpression) != nil
    let pattern = heading ? #"\n(?=\s*#{1,3}\s+)"# : html ? #"(?i)(?=<h[1-3]\b)"# : #"\n{2,}"#
    let separator = "\u{001e}"
    let blocks = input.replacingOccurrences(
      of: pattern, with: separator, options: .regularExpression
    ).components(separatedBy: separator).map(normalize).filter { !$0.isEmpty }
    var result: [String] = []
    var current = ""
    var count = 0
    func push() {
      if !current.isEmpty { result.append(current) }
      current = ""
      count = 0
    }
    for block in blocks {
      var pieces: [String] = []
      var piece = ""
      var size = 0
      // Split oversized structural blocks at sentence boundaries, then at a scalar boundary.
      let sentences = block.replacingOccurrences(
        of: #"([。！？!?；;\n])"#, with: "$1\u{001e}", options: .regularExpression
      ).components(separatedBy: separator)
      for sentence in sentences where !sentence.isEmpty {
        if size + sentence.utf16.count > limit, !piece.isEmpty {
          pieces.append(piece)
          piece = ""
          size = 0
        }
        for scalar in sentence.unicodeScalars {
          let width = scalar.value > 0xffff ? 2 : 1
          if size + width > limit {
            pieces.append(piece)
            piece = ""
            size = 0
          }
          piece.unicodeScalars.append(scalar)
          size += width
        }
      }
      if !piece.isEmpty { pieces.append(piece) }
      for part in pieces {
        if count + part.utf16.count + (current.isEmpty ? 0 : 2) > limit { push() }
        current += (current.isEmpty ? "" : "\n\n") + part
        count = current.utf16.count
      }
    }
    push()
    return result
  }
  static func normalize(_ input: String) -> String {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if let first = trimmed.first, first == "{" || first == "[",
      let data = trimmed.data(using: .utf8),
      let value = try? JSONDecoder().decode(TerminalConfigurationValue.self, from: data)
    {
      func flatten(_ value: TerminalConfigurationValue, _ prefix: String = "") -> [String] {
        switch value {
        case .object(let fields):
          return fields.keys.sorted().flatMap {
            flatten(fields[$0]!, prefix.isEmpty ? $0 : prefix + " · " + $0)
          }
        case .array(let values):
          return values.enumerated().flatMap {
            flatten($0.element, (prefix.isEmpty ? "" : prefix + " ") + String($0.offset + 1))
          }
        case .string(let text): return [(prefix.isEmpty ? "" : prefix + "：") + text]
        case .number(let n):
          return [prefix + "：" + (n == n.rounded() ? String(format: "%.0f", n) : String(n))]
        case .bool(let b): return [prefix + "：" + String(b)]
        case .null: return []
        }
      }
      return flatten(value).joined(separator: "\n")
    }
    var text = trimmed
    if text.range(
      of: #"(?i)<(?:html|body|article|section|div|p|h[1-6]|ul|ol|table)\b"#,
      options: .regularExpression) != nil
    {
      for (pattern, replacement) in [
        (#"(?is)<(script|style)\b[^>]*>.*?</\1>"#, ""),
        (#"(?i)<(?:br\s*/?|/p|/div|/h[1-6]|/li|/tr|/section)>"#, "\n\n"), (#"(?i)</t[dh]>"#, " | "),
        (#"<[^>]*>"#, ""),
      ] {
        text = text.replacingOccurrences(
          of: pattern, with: replacement, options: .regularExpression)
      }
      for (entity, decoded) in [
        ("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"),
        ("&amp;", "&"),
      ] { text = text.replacingOccurrences(of: entity, with: decoded) }
    } else {
      // Preserve code/table text for user-authored rewrite rules, remove only presentation markers.
      for (pattern, replacement) in [
        (#"(?m)^\s{0,3}#{1,6}\s+"#, ""), (#"!?(\[([^\]]*)\])\([^)]*\)"#, "$2"),
        (#"(?m)^\s*>\s?"#, ""), (#"(?m)^```[^\n]*\n?"#, ""), (#"\*\*([^*]+)\*\*"#, "$1"),
      ] {
        text = text.replacingOccurrences(
          of: pattern, with: replacement, options: .regularExpression)
      }
    }
    let numeric = try! NSRegularExpression(pattern: "&#(x[0-9A-Fa-f]+|[0-9]+);")
    for match in numeric.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed()
    {
      guard let digits = Range(match.range(at: 1), in: text),
        let whole = Range(match.range, in: text)
      else { continue }
      let raw = String(text[digits])
      let hex = raw.hasPrefix("x")
      if let number = UInt32(hex ? String(raw.dropFirst()) : raw, radix: hex ? 16 : 10),
        let scalar = UnicodeScalar(number)
      {
        text.replaceSubrange(whole, with: String(scalar))
      }
    }
    return text.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
