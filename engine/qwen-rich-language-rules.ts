/** 官方规则核对日期：2026-10-05。更新时同步核对完整列表与作用范围。
 * 来源：https://help.aliyun.com/zh/model-studio/realtime-tts-user-guide
 * 支持 qwen-audio-3.1-tts-flash / qwen-audio-3.0-tts-plus / qwen-audio-3.0-tts-flash，仅单向流式。
 */
export const controlTags = [
  "sad", "amazed", "deep and loud shouting", "trembling", "angry", "excited",
  "sarcastic", "curious", "like dracula", "bored", "tired", "scornful", "shouting",
  "asmr", "panicked", "mischievously", "empathetic", "whispers", "reluctantly",
  "crying", "serious", "very slowly", "very fast",
] as const;
export const effectTags = ["gasp", "sighing", "clears throat", "giggles", "laughing", "cough", "snorts"] as const;
export type RichLanguageSettings = {
  richLanguageTags: string;
  emotionTagsEnabled?: boolean;
  vocalizationTagsEnabled?: boolean;
  richLanguageTagsEnabled?: boolean;
};

export function richLanguageCategories(language: RichLanguageSettings): { emotion: boolean; vocalization: boolean } {
  if (language.emotionTagsEnabled !== undefined || language.vocalizationTagsEnabled !== undefined) {
    return { emotion: language.emotionTagsEnabled === true, vocalization: language.vocalizationTagsEnabled === true };
  }
  // Legacy configurations used one switch for both groups and used a nonempty
  // prompt as the implicit default. Preserve that behavior until migrated.
  const enabled = language.richLanguageTagsEnabled ?? Boolean(language.richLanguageTags.trim());
  return { emotion: enabled, vocalization: enabled };
}

export function richLanguageEnabled(language: RichLanguageSettings): boolean {
  const categories = richLanguageCategories(language);
  return categories.emotion || categories.vocalization;
}
export function richLanguagePrompt(tendency: string, categories: { emotion: boolean; vocalization: boolean } = { emotion: true, vocalization: true }): string {
  return [
    "Qwen Audio 富语言标签规则（2026-10-05 官方列表）：只使用以下英文小写方括号标签，保持空格和拼写完全一致。",
    ...(categories.emotion ? [
      `情绪控制标签：${controlTags.map(tag => `[${tag}]`).join("、")}。`,
      "情绪控制标签影响后续文本，直到下一个控制标签或模型自动拆分长句；它不是只作用于紧接的一句话。按实际语义切换，不假设存在重置标签。",
    ] : []),
    ...(categories.vocalization ? [
      `表情拟声标签：${effectTags.map(tag => `[${tag}]`).join("、")}。`,
      "表情拟声标签在当前位置插入声音，不改变前后情绪风格。笑声、叹息、吸气不是静音停顿，不能用于实现精确时长的停顿。",
    ] : []),
    "只在语义确有需要时适度插入，不每句强制添加，不连续堆叠，不改变事实或把标签作为正文朗读。",
    ...(categories.emotion ? ["知识讲解可按语义选择 [serious]、[curious] 或 [empathetic]，不必强加情绪。"] : []),
    ...(categories.vocalization ? ["笑声、咳嗽等拟声只用于自然合理的语境，不要为了覆盖列表而生硬插入。"] : []),
    "禁止编造列表外的标签（包括 [pause]、[neutral]、[happy]、中文方括号标签），禁止 SSML/XML 表演标记。保留自然段落和标点，但不承诺精确段间静音时长。",
    `人物自定义倾向：${tendency.trim() || "自然、克制，按内容需要使用。"}。该倾向必须遵守上述支持列表与作用范围。`,
  ].join("\n");
}
