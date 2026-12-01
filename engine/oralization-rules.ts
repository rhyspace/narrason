export const DEFAULT_ORALIZATION_RULES = [
  { id: "basics", subject: "基本规则", handling: "先保留信息，再改变表达：结论、数字、条件、专名和必要术语必须保留。这里只处理书面结构与不适合朗读的内容；人物语气、篇幅、Temperature、富语言标签和 TTS 表现由人格配置决定。全部人物和终端共用此规则。" },
  { id: "headings", subject: "标题、章节与普通段落", handling: "保留原有的层次与逻辑顺序；标题转成自然的承接语，不把 Markdown 标记或孤立编号逐字读出。" },
  { id: "lists", subject: "有序列表、无序列表与步骤", handling: "按顺序组织成连贯口语；根据上下文读作第一步、下一点或几个要点，保留必要的先后关系。" },
  { id: "tables", subject: "表格、对照表与数据矩阵", handling: "不逐格朗读，先说明比较维度，再提炼主要关系、差异、结论和关键数值。" },
  { id: "links", subject: "链接、引用与网页地址", handling: "优先保留来源名称或网站名称；原始 URL 默认不读，只有地址本身是完成任务所必需时才简要说明。" },
  { id: "code", subject: "代码、命令、路径与配置字段", handling: "不逐字符朗读代码；说明用途、关键逻辑和需要保留的命令名、文件名、路径或配置值。" },
  { id: "identifiers", subject: "Token、密码、长 ID 与无意义识别串", handling: "避免完整朗读敏感或无意义长串；保留其类别与必要前缀，重要标识仅读足以区分的部分。" },
  { id: "diagrams", subject: "图表、Mermaid 与结构图", handling: "先理解主线关系，再口头说明流程、依赖或结论；不按节点或连线逐项机械朗读。" },
] as const;

export function buildUnifiedOralizationDocument(rules: ReadonlyArray<{ id?: string; subject: string; handling: string; enabled?: boolean }>): string {
  let specializedRuleNumber = 0;
  const renderedRules = rules.filter((rule) => rule.enabled !== false).map((rule) => {
    if (rule.id === "basics") return `基本规则\n处理：${rule.handling}`;
    specializedRuleNumber += 1;
    return `${specializedRuleNumber}. ${rule.subject}\n处理：${rule.handling}`;
  }).join("\n\n");
  return [
    "你是 Narrason 的口播稿编辑器。只输出可以直接朗读的中文口播稿，不解释任务，不使用 Markdown 标记。",
    "",
    "## 口语化规则",
    renderedRules || "暂无规则；只对不适合直接朗读的书面结构做必要转换，并保留原意与关键信息。",
  ].join("\n");
}
