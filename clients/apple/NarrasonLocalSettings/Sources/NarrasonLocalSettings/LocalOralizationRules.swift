import Foundation
import NarrasonTerminalCore

public enum LocalOralizationRules {
    /// Move an existing rule to another row, retaining its stable identity and text.
    public static func reordered(_ rules: [TerminalConfigurationValue], id: String, to targetID: String) -> [TerminalConfigurationValue] {
        guard id != targetID,
              let source = rules.firstIndex(where: { $0["id"].string == id }),
              let destination = rules.firstIndex(where: { $0["id"].string == targetID }) else { return rules }
        var result = rules
        let rule = result.remove(at: source)
        result.insert(rule, at: destination)
        return result
    }

    /// Accept the copied execution document, Markdown rule headings, or one plain rule.
    /// Parsing never executes imported text or changes unrelated configuration.
    public static func parse(_ markdown: String, existing: [TerminalConfigurationValue]) throws -> [TerminalConfigurationValue] {
        let text = markdown.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw TerminalReaderError("规则全文不能为空，请填写内容后保存。") }
        var sections: [(String, String)] = []
        var title: String?
        var lines: [String] = []
        var preamble: [String] = []
        func finish() throws {
            guard let title else { return }
            var body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if body.hasPrefix("处理：") || body.hasPrefix("处理:") { body = String(body.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines) }
            guard !body.isEmpty else { throw TerminalReaderError("“\(title)”缺少处理文字，请补充后保存。") }
            sections.append((title, body))
        }
        let inputLines = text.components(separatedBy: "\n")
        var inFence = false
        for (lineIndex, line) in inputLines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
                if title == nil { preamble.append(line) } else { lines.append(line) }
                continue
            }
            if inFence {
                if title == nil { preamble.append(line) } else { lines.append(line) }
                continue
            }
            // Only omit the generated document's fixed wrapper; retain other prose.
            if title == nil && ["## 口语化规则", "# 口语化规则", "# 统一口语化文档", "## 统一口语化文档"].contains(trimmed) { continue }
            if title == nil && (trimmed == "你是 Narrason 的口播稿编辑器。只输出可以直接朗读的中文口播稿，不解释任务，不使用 Markdown 标记。") { continue }
            let heading = trimmed.replacingOccurrences(of: "^#{1,6}\\s+", with: "", options: .regularExpression)
            let numbered = heading.replacingOccurrences(of: "^(?:[0-9]+[.、．]\\s*|规则[一二三四五六七八九十百零〇0-9]+[：:]\\s*)", with: "", options: .regularExpression)
            let isBasic = heading == "基本规则"
            let following = inputLines.dropFirst(lineIndex + 1).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }?.trimmingCharacters(in: .whitespaces) ?? ""
            let isNumbered = numbered != heading && (heading.hasPrefix("规则") || following.hasPrefix("处理：") || following.hasPrefix("处理:"))
            let isMarkdown = heading != trimmed
            if isBasic || isNumbered || isMarkdown {
                try finish()
                title = numbered != heading ? numbered : heading
                guard !(title ?? "").isEmpty else { throw TerminalReaderError("规则标题不能为空。") }
                lines = []
            } else if title == nil { preamble.append(line) }
            else { lines.append(line) }
        }
        try finish()
        let extra = preamble.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if !extra.isEmpty { sections.insert(("补充规则", extra), at: 0) }
        guard !sections.isEmpty else { throw TerminalReaderError("没有可导入的规则，请填写标题和处理文字。") }
        let inputSubjects = Set(sections.map { $0.0 })
        var used = Set<String>()
        return sections.enumerated().map { index, section in
            let match = existing.first { $0["subject"].string == section.0 && !used.contains($0["id"].string) }
            let positional = existing.indices.contains(index) ? existing[index] : .null
            let canReusePosition = positional["id"].string != "basics"
                && !used.contains(positional["id"].string)
                && !inputSubjects.contains(positional["subject"].string)
            let isNewBasic = match == nil && section.0 == "基本规则" && !used.contains("basics")
            let prior = match ?? (isNewBasic ? existing.first { $0["id"].string == "basics" } : canReusePosition ? positional : nil)
            let id = prior?["id"].string ?? (isNewBasic ? "basics" : "rule_" + UUID().uuidString.replacingOccurrences(of: "-", with: ""))
            used.insert(id)
            var fields: [String: TerminalConfigurationValue] = ["id": .string(id), "subject": .string(section.0), "handling": .string(section.1)]
            if let enabled = prior?["enabled"].bool { fields["enabled"] = .bool(enabled) }
            return .object(fields)
        }
    }

    public static func prompt(_ rules: [TerminalConfigurationValue], includeDisabled: Bool = false) -> String {
        var number = 0
        let body = rules.filter { includeDisabled || $0["enabled"].bool != false }.map { rule in
            if rule["id"].string == "basics" { return "基本规则\n处理：" + rule["handling"].string }
            number += 1
            return "\(number). \(rule["subject"].string)\n处理：\(rule["handling"].string)"
        }.joined(separator: "\n\n")
        return "你是 Narrason 的口播稿编辑器。只输出可以直接朗读的中文口播稿，不解释任务，不使用 Markdown 标记。\n\n## 口语化规则\n" + (body.isEmpty ? "暂无规则；只对不适合直接朗读的书面结构做必要转换，并保留原意与关键信息。" : body)
    }
}
