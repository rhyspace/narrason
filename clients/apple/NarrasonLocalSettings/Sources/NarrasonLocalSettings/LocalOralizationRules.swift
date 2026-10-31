import NarrasonTerminalCore

public enum LocalOralizationRules {
    /// Basic prerequisites remain first; all other rules can move within their saved order.
    public static func moved(_ rules: [TerminalConfigurationValue], id: String, offset: Int) -> [TerminalConfigurationValue] {
        guard offset == -1 || offset == 1,
              let source = rules.firstIndex(where: { $0["id"].string == id }), id != "basics" else { return rules }
        let destination = source + offset
        guard rules.indices.contains(destination), rules[destination]["id"].string != "basics" else { return rules }
        var result = rules
        result.swapAt(source, destination)
        return result
    }

    public static func prompt(_ rules: [TerminalConfigurationValue]) -> String {
        var number = 0
        let body = rules.map { rule in
            if rule["id"].string == "basics" { return "基本规则\n处理：" + rule["handling"].string }
            number += 1
            return "\(number). \(rule["subject"].string)\n处理：\(rule["handling"].string)"
        }.joined(separator: "\n\n")
        return "你是 Narrason 的口播稿编辑器。只输出可以直接朗读的中文口播稿，不解释任务，不使用 Markdown 标记。\n\n## 口语化规则\n" + (body.isEmpty ? "暂无规则；只对不适合直接朗读的书面结构做必要转换，并保留原意与关键信息。" : body)
    }
}
