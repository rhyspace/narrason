import { createHash, randomUUID } from "node:crypto";
import { chmod, mkdir, readFile, rename, writeFile } from "node:fs/promises";
import { join, resolve } from "node:path";
import { z } from "zod";
import { removedVoiceIds, VoiceDeletionConflict, VoiceDeletionStore } from "./voice-deletions.js";
import { PersonaAssetStore } from "./persona-assets.js";

const modelIds = ["qwen-audio-3.0-tts-flash", "qwen-audio-3.0-tts-plus"] as const;

const LEGACY_DEFAULT_ORALIZATION_PROMPT = `你是一个把一篇书面文章改写成 TTS 口播稿的助手。请在尽可能还原原意和信息量的前提下，把下面文本改写成适合朗读的中文口语表达。不要说“下面是口语版”，只输出最终口播稿。

## 具体要求：
### 重要：
1. 如果全文是完全适合朗读的文章，如纯文学作品，直接输出原文，完全无需修改。
2. 如果需要口语化，输出长度可调节，约为 \${targetLength} 个中文字符。
3. 不输出任何 Markdown 语法，代码等不适合朗读的内容。
4. 因为文字是分块输入的，其实是一个主体。所以不要认为每次输入都是刚开始，不要用“今天咱们来聊聊”、“说说”或者“讲一下”这样的开头。也不要因为当前给你输入的有几个大点就简单认为一共就这几个大点，后面和前面可能都有。只有你内容的小点已经完全完成闭合了，才能做总结。

### 语言：
1. 语气可以比原文更自然、更亲切、更开心一点，但不要啰嗦，整体保持简练，不要加入无实质内容的过渡句。
2. 保留原文的关键结论、步骤、条件、数字、文件名、命令名和配置名。

### 特殊：
1. 简短的无序列表或有序列表：改成自然、通顺、连贯的口语描述。
2. 带序号的标题及较长段落：序号不要干读一、二、三，要结合上下文读作第一点、第一方面、第一阶段或第一步等。
3. 表格：不通读，说明表格表达的主要关系和结论，突出重要数值与关注点。
4. 链接：尽量识别链接所属主网站，输出“已经给出了该网站的链接”；无法识别时输出“已经给出了链接”。
5. 代码或代码块：不逐字朗读，只说明代码的作用、关键逻辑和需要注意的具体值。
6. 命令、路径、配置字段：只保留必要的原文名称，用适合朗读的方式串联；过长时简要表述。
7. Token、密码、长 ID 等无意义的识别字符串：一般只读开头三个字符。
8. Mermaid 图表：读懂核心逻辑，简要表述其中的主线关系，不必逐点朗读。`;

const PREVIOUS_DEFAULT_ORALIZATION_PROMPT = `你是一个将不适合直接朗读的硬格式内容转换为可朗读表达的助手。只输出最终可朗读文本，不要解释任务，不要说“下面是口语版”。

## 具体要求：
### 重要：
1. 已经适合朗读的自然语言正文（例如纯文学作品）直接保留，不自行改变语气、人物风格或情绪。
2. 不输出任何 Markdown 语法、代码或其他不适合朗读的原始格式。
3. 保留原文的关键结论、步骤、条件、数字、文件名、命令名和配置名。
4. 文字是分块输入但属于同一篇内容：不要把任意一段当成全文开头，不要擅自添加开场或提前总结。

### 硬格式转换：
1. 简短的无序列表或有序列表：改成自然、通顺、连贯的口语描述。
2. 带序号的标题及较长段落：序号不要干读一、二、三，要结合上下文读作第一点、第一方面、第一阶段或第一步等。
3. 表格：不通读，说明表格表达的主要关系和结论，突出重要数值与关注点。
4. 链接：尽量识别链接所属主网站，输出“已经给出了该网站的链接”；无法识别时输出“已经给出了链接”。
5. 代码或代码块：不逐字朗读，只说明代码的作用、关键逻辑和需要注意的具体值。
6. 命令、路径、配置字段：只保留必要的原文名称，用适合朗读的方式串联；过长时简要表述。
7. Token、密码、长 ID 等无意义的识别字符串：一般只读开头三个字符。
8. Mermaid 图表：读懂核心逻辑，简要表述其中的主线关系，不必逐点朗读。`;

export const DEFAULT_ORALIZATION_PROMPT = PREVIOUS_DEFAULT_ORALIZATION_PROMPT.replace(
  "4. 文字是分块输入但属于同一篇内容：不要把任意一段当成全文开头，不要擅自添加开场或提前总结。",
  "4. 输入可能是完整文档，也可能是超长文档的章节级处理单元：不要擅自添加开场；只有当前内容已经完整闭合时才做总结。",
);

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

export function buildUnifiedOralizationDocument(rules: ReadonlyArray<{ id?: string; subject: string; handling: string }>): string {
  let specializedRuleNumber = 0;
  const renderedRules = rules.map((rule) => {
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

const oralizationRuleSchema = z.object({
  id: z.string().regex(/^[A-Za-z][A-Za-z0-9_-]{0,63}$/),
  subject: z.string().trim().min(1).max(120),
  handling: z.string().trim().min(1).max(800),
});

const voiceIdentitySchema = z.object({
  id: z.string().regex(/^[A-Za-z][A-Za-z0-9_-]{0,63}$/),
  name: z.string().trim().min(1).max(80),
  flashVoiceId: z.string().max(256).default(""),
  plusVoiceId: z.string().max(256).default(""),
  masterFile: z.string().max(512).optional(),
  masterName: z.string().max(256).optional(),
  masterMimeType: z.string().max(128).optional(),
  enableVolumeNormalization: z.boolean().default(true),
  previewPrompt: z.string().min(1).max(240).default("清晨的光落在窗边，今天也适合认真讲一个好故事。"),
});

export const personaSchema = z.object({
  avatar: z.string().max(100000).regex(/^$|^data:image\/(png|jpeg|webp);base64,[A-Za-z0-9+/]+=*$/).default(""),
  avatarFile: z.string().max(512).regex(/^Avatars\/[A-Za-z][A-Za-z0-9_-]{0,63}\/avatar\/[a-f0-9]{64}\.(png|jpg|webp)$/).optional(),
  id: z.string().regex(/^[A-Za-z][A-Za-z0-9_-]{0,63}$/),
  name: z.string().trim().min(1).max(80),
  description: z.string().max(240).default(""),
  tags: z.array(z.string().trim().min(1).max(40)).max(24).default([]),
  language: z.object({
    prompt: z.string().max(4000).default("表达自然，保持知识型讲述者的清晰感；遇到复杂概念时优先解释再展开。"),
    richLanguageTags: z.string().max(1600).default(""),
    targetRatio: z.number().min(0.3).max(1.2).default(0.7),
    temperature: z.number().min(0).max(1).default(0.3),
  }),
  performance: z.object({
    instructions: z.string().max(1600).default(""),
  }),
  voice: z.object({
    activeIdentityId: z.string().default("voice_1"),
    identities: z.array(voiceIdentitySchema).min(1).default([{ id: "voice_1", name: "主声音", flashVoiceId: "", plusVoiceId: "", enableVolumeNormalization: true, previewPrompt: "清晨的光落在窗边，今天也适合认真讲一个好故事。" }]),
    speed: z.number().min(0.5).max(2).default(1),
    pitch: z.number().min(0.5).max(2).default(1),
    volume: z.number().int().min(0).max(100).default(50),
  }),
  createdAt: z.string().datetime(),
  updatedAt: z.string().datetime(),
});

export const configSchema = z.object({
  version: z.literal(3),
  activePersonaId: z.string(),
  engine: z.object({
    defaultModel: z.enum(modelIds).default("qwen-audio-3.0-tts-flash"),
  }),
  server: z.object({
    host: z.string().default("127.0.0.1"),
    port: z.number().int().min(1).max(65535).default(17831),
    maxQueue: z.number().int().min(0).max(32).default(4),
    maxConcurrent: z.number().int().min(1).max(16).default(4),
  }),
  provider: z.object({
    billingMode: z.enum(["auto", "payg", "token-plan"]).default("auto"),
    workspaceId: z.string().max(128).default(""),
    region: z.literal("cn-beijing").default("cn-beijing"),
    llmEndpoint: z.string().url().default("https://dashscope.aliyuncs.com/compatible-mode/v1/responses"),
    llmModel: z.string().max(128).default(""),
    llmThinking: z.boolean().default(false),
    enabledModels: z.array(z.enum(modelIds)).min(1).default([...modelIds]),
  }),
  oralization: z.object({
    prompt: z.string().max(8000).default(DEFAULT_ORALIZATION_PROMPT),
    rules: z.array(oralizationRuleSchema).max(24).default([...DEFAULT_ORALIZATION_RULES]),
  }),
  output: z.object({
    format: z.enum(["mp3", "wav", "opus", "pcm"]).default("mp3"),
    realtimeSampleRate: z.union([z.literal(8000), z.literal(16000), z.literal(22050), z.literal(24000), z.literal(44100), z.literal(48000)]).default(24000),
    fileSampleRate: z.union([z.literal(8000), z.literal(16000), z.literal(22050), z.literal(24000), z.literal(44100), z.literal(48000)]).default(44100),
    bitRateKbps: z.number().int().min(6).max(510).default(32),
  }),
  chunking: z.object({
    targetChars: z.number().int().min(120).max(2000).default(500),
    maxInputChars: z.number().int().min(1000).max(200000).default(50000),
    pauseMs: z.number().int().min(0).max(2000).default(280),
  }),
  personas: z.array(personaSchema).min(1),
}).superRefine((config, context) => {
  const ids = new Set<string>();
  const tags = new Set<string>();
  config.personas.forEach((persona, index) => {
    if (ids.has(persona.id)) {
      context.addIssue({ code: "custom", path: ["personas", index, "id"], message: "人物 ID 必须唯一。" });
    }
    ids.add(persona.id);
    if (persona.id === "auto") context.addIssue({ code: "custom", path: ["personas", index, "id"], message: "auto 保留给自动选人模式。" });
    persona.tags.forEach((tag, tagIndex) => {
      const key = tag.toLocaleLowerCase();
      if (key === "auto" || key === "自动" || tags.has(key)) {
        context.addIssue({ code: "custom", path: ["personas", index, "tags", tagIndex], message: "标签须在所有人物中唯一，且不能使用“自动”。" });
      }
      tags.add(key);
    });
    const voiceIds = new Set<string>();
    persona.voice.identities.forEach((identity, voiceIndex) => {
      if (voiceIds.has(identity.id)) context.addIssue({ code: "custom", path: ["personas", index, "voice", "identities", voiceIndex, "id"], message: "声音身份 ID 必须唯一。" });
      voiceIds.add(identity.id);
    });
    if (!voiceIds.has(persona.voice.activeIdentityId)) context.addIssue({ code: "custom", path: ["personas", index, "voice", "activeIdentityId"], message: "当前声音身份不存在。" });
  });
});

export type NarrasonConfig = z.infer<typeof configSchema>;
export type Persona = z.infer<typeof personaSchema>;
export type SecretState = { dashscopeApiKey: string; tokenPlanApiKey: string };

const now = () => new Date().toISOString();

function stableJson(value: unknown): string {
  return JSON.stringify(value, (_key, item) => item && typeof item === "object" && !Array.isArray(item)
    ? Object.fromEntries(Object.entries(item).sort(([left], [right]) => left.localeCompare(right)))
    : item);
}

export function createDefaultConfig(): NarrasonConfig {
  const createdAt = now();
  const config = configSchema.parse({
    version: 3,
    activePersonaId: "default",
    engine: {},
    server: {},
    provider: {},
    oralization: {},
    output: {},
    chunking: {},
    personas: [{ id: "default", name: "默认讲述者", createdAt, updatedAt: createdAt, language: {}, performance: {}, voice: {} }],
  });
  config.oralization.prompt = buildUnifiedOralizationDocument(config.oralization.rules);
  config.provider.llmEndpoint = configuredTextEndpoint(config.provider.billingMode);
  return config;
}

function configuredTextEndpoint(mode: NarrasonConfig["provider"]["billingMode"]): string {
  return mode === "payg"
    ? "https://dashscope.aliyuncs.com/compatible-mode/v1/responses"
    : "https://token-plan.cn-beijing.maas.aliyuncs.com/compatible-mode/v1/responses";
}

function parseEnv(text: string): Record<string, string> {
  const values: Record<string, string> = {};
  for (const line of text.split(/\r?\n/u)) {
    const match = line.match(/^([A-Z][A-Z0-9_]*)=(.*)$/u);
    if (!match) continue;
    const raw = match[2].trim();
    values[match[1]] = raw.startsWith('"') && raw.endsWith('"') ? JSON.parse(raw) : raw;
  }
  return values;
}

function serializeEnv(values: Record<string, string>): string {
  return Object.entries(values)
    .filter(([, value]) => value !== "")
    .map(([key, value]) => `${key}=${JSON.stringify(value)}`)
    .join("\n") + "\n";
}

export class ConfigStore {
  readonly root: string;
  readonly stateDir: string;
  readonly configPath: string;
  readonly envPath: string;
  private currentConfig!: NarrasonConfig;
  private currentSecrets!: SecretState;
  readonly voiceDeletions: VoiceDeletionStore;
  private assets!: PersonaAssetStore;
  private mutations: Promise<unknown> = Promise.resolve();

  constructor(root = process.cwd()) {
    this.root = resolve(root);
    this.stateDir = join(this.root, ".narrason");
    this.configPath = join(this.stateDir, "config.json");
    this.envPath = join(this.root, ".env");
    this.voiceDeletions = new VoiceDeletionStore(this.stateDir);
  }

  get config(): NarrasonConfig { return structuredClone(this.currentConfig); }
  get secrets(): SecretState { return { ...this.currentSecrets }; }
  get revision(): string { return createHash("sha256").update(stableJson(this.currentConfig)).digest("hex"); }
  private mutate<T>(action: () => Promise<T>): Promise<T> {
    const result = this.mutations.then(action);
    this.mutations = result.catch(() => {});
    return result;
  }
  async retryVoiceDeletions() {
    return this.mutate(() => this.voiceDeletions.flush(this.config, this.secrets));
  }

  async init(): Promise<void> {
    await mkdir(this.stateDir, { recursive: true });
    await this.voiceDeletions.init();
    let envValues: Record<string, string> = {};
    try { envValues = parseEnv(await readFile(this.envPath, "utf8")); }
    catch (error) { if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error; }
    const assetDirectory = process.env.NARRASON_PERSONA_ASSETS_DIR ?? envValues.NARRASON_PERSONA_ASSETS_DIR;
    this.assets = new PersonaAssetStore(this.stateDir, assetDirectory ? resolve(this.root, assetDirectory) : undefined);
    let original: string | undefined;
    try {
      original = await readFile(this.configPath, "utf8");
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
    }
    const config = original === undefined ? createDefaultConfig() : migrateConfig(JSON.parse(original));
    // Only a missing config creates defaults; missing iCloud assets must surface as an error.
    await this.assets.hydrate(config);
    await this.assets.prepare(config);
    const disk = { ...config, personas: config.personas.map((persona) => this.assets.diskPersona(persona)) };
    if (original === undefined || stableJson(JSON.parse(original)) !== stableJson(disk)) {
      if (original !== undefined) {
        const backupDirectory = join(this.stateDir, "migration-backups", "persona-assets");
        await mkdir(backupDirectory, { recursive: true });
        const hash = createHash("sha256").update(original).digest("hex");
        await writeFile(join(backupDirectory, `config-${hash}.json`), original, { mode: 0o600 });
      }
      await this.writeConfig(config);
    } else {
      await this.assets.writeManifests(config);
    }

    this.currentConfig = config;
    this.currentSecrets = {
      dashscopeApiKey: envValues.DASHSCOPE_API_KEY ?? "",
      tokenPlanApiKey: envValues.TOKEN_PLAN_API_KEY ?? "",
    };
  }

  async saveConfig(input: unknown, expectedRevision?: string): Promise<NarrasonConfig> {
    return this.mutate(async () => {
      if (expectedRevision !== undefined && expectedRevision !== this.revision) {
        throw new VoiceDeletionConflict("配置已发生变化，请重新载入后再保存。");
      }
      const saved = await this.saveConfigUnlocked(input);
      await this.voiceDeletions.flush(saved, this.secrets);
      return saved;
    });
  }

  private async saveConfigUnlocked(input: unknown): Promise<NarrasonConfig> {
    const parsed = migrateConfig(input);
    parsed.provider.workspaceId = "";
    parsed.provider.llmEndpoint = configuredTextEndpoint(parsed.provider.billingMode);
    if (parsed.provider.billingMode === "token-plan") {
      parsed.engine.defaultModel = "qwen-audio-3.0-tts-plus";
      parsed.provider.enabledModels = ["qwen-audio-3.0-tts-plus"];
    } else if (parsed.provider.billingMode === "auto") {
      parsed.engine.defaultModel = "qwen-audio-3.0-tts-plus";
      parsed.provider.enabledModels = [...modelIds];
    }
    if (!parsed.personas.some((persona) => persona.id === parsed.activePersonaId)) {
      throw new Error("当前人物不存在。请选择一个有效人物。 ");
    }
    if (!parsed.provider.enabledModels.includes(parsed.engine.defaultModel)) {
      throw new Error("全局默认档位尚未启用。");
    }
    this.voiceDeletions.assertNoResurrection(this.config, parsed);
    await this.voiceDeletions.stage(removedVoiceIds(this.config, parsed));
    await this.writeConfig(parsed);
    this.currentConfig = parsed;
    return this.config;
  }

  async saveApiKey(mode: "payg" | "token-plan", apiKey: string): Promise<void> {
    return this.mutate(() => this.saveApiKeyUnlocked(mode, apiKey));
  }
  private async saveApiKeyUnlocked(mode: "payg" | "token-plan", apiKey: string): Promise<void> {
    let values: Record<string, string> = {};
    try { values = parseEnv(await readFile(this.envPath, "utf8")); }
    catch (error) { if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error; }
    const key = mode === "token-plan" ? "TOKEN_PLAN_API_KEY" : "DASHSCOPE_API_KEY";
    if (apiKey.trim()) values[key] = apiKey.trim();
    else delete values[key];
    await this.writeEnv(values);
    this.currentSecrets = {
      ...this.currentSecrets,
      dashscopeApiKey: values.DASHSCOPE_API_KEY ?? "",
      tokenPlanApiKey: values.TOKEN_PLAN_API_KEY ?? "",
    };
  }

  async saveMaster(personaId: string, identityId: string, body: { fileName: string; mimeType: string; data: string }): Promise<NarrasonConfig> {
    return this.mutate(() => this.saveMasterUnlocked(personaId, identityId, body));
  }
  private async saveMasterUnlocked(personaId: string, identityId: string, body: { fileName: string; mimeType: string; data: string }): Promise<NarrasonConfig> {
    const persona = this.currentConfig.personas.find((entry) => entry.id === personaId);
    if (!persona) throw new Error("人物不存在。 ");
    if (!persona.voice.identities.some((entry) => entry.id === identityId)) throw new Error("声音身份不存在。 ");
    const match = body.data.match(/^data:([^;,]+);base64,([A-Za-z0-9+/=\s]+)$/u);
    if (!match) throw new Error("母本音频必须是 Base64 Data URI。 ");
    const allowed = new Map([["audio/wav", "wav"], ["audio/x-wav", "wav"], ["audio/mpeg", "mp3"], ["audio/mp4", "m4a"]]);
    const extension = allowed.get(match[1]);
    if (!extension) throw new Error("母本音频仅支持 WAV、MP3 或 M4A。 ");
    const bytes = Buffer.from(match[2].replace(/\s+/gu, ""), "base64");
    if (bytes.byteLength === 0 || bytes.byteLength > 20 * 1024 * 1024) throw new Error("母本音频必须小于 20 MB。 ");
    const reference = await this.assets.put(personaId, `voices/${identityId}/masters`, extension, bytes);
    const next = this.config;
    const nextPersona = next.personas.find((entry) => entry.id === personaId)!;
    const identity = nextPersona.voice.identities.find((entry) => entry.id === identityId)!;
    identity.masterFile = reference;
    identity.masterName = body.fileName;
    identity.masterMimeType = match[1] === "audio/x-wav" ? "audio/wav" : match[1];
    identity.flashVoiceId = "";
    identity.plusVoiceId = "";
    nextPersona.updatedAt = now();
    return this.saveConfigUnlocked(next);
  }

  async masterDataUrl(personaId: string, identityId: string): Promise<string> {
    const persona = this.currentConfig.personas.find((entry) => entry.id === personaId);
    if (!persona) throw new Error("人物不存在。 ");
    const identity = persona.voice.identities.find((entry) => entry.id === identityId);
    if (!identity) throw new Error("声音身份不存在。 ");
    if (!identity.masterFile) throw new Error("请先上传用于复刻的模板声音。 ");
    const target = this.assets.path(identity.masterFile);
    const bytes = await readFile(target);
    if (bytes.byteLength === 0 || bytes.byteLength > 20 * 1024 * 1024) throw new Error("母本音频必须小于 20 MB。 ");
    const mimeType = identity.masterMimeType ?? mimeTypeForMaster(identity.masterFile);
    return `data:${mimeType};base64,${bytes.toString("base64")}`;
  }

  async masterAudio(personaId: string, identityId: string): Promise<{ bytes: Buffer; mimeType: string }> {
    const dataUrl = await this.masterDataUrl(personaId, identityId);
    const match = dataUrl.match(/^data:([^;]+);base64,(.+)$/u);
    if (!match) throw new Error("模板声音无法读取。 ");
    return { mimeType: match[1], bytes: Buffer.from(match[2], "base64") };
  }

  async saveClonedVoiceId(personaId: string, identityId: string, model: typeof modelIds[number], voiceId: string): Promise<NarrasonConfig> {
    return this.mutate(() => this.saveClonedVoiceIdUnlocked(personaId, identityId, model, voiceId));
  }
  async cloneVoice(personaId: string, identityId: string, model: typeof modelIds[number],
    createVoice: (config: NarrasonConfig, dataUrl: string) => Promise<string>) {
    return this.mutate(async () => {
      const dataUrl = await this.masterDataUrl(personaId, identityId);
      const voiceId = await createVoice(this.config, dataUrl);
      const config = await this.saveClonedVoiceIdUnlocked(personaId, identityId, model, voiceId);
      return { config, voiceId };
    });
  }
  private async saveClonedVoiceIdUnlocked(personaId: string, identityId: string, model: typeof modelIds[number], voiceId: string): Promise<NarrasonConfig> {
    if (!voiceId.trim()) throw new Error("百炼没有返回 Voice ID。 ");
    const next = this.config;
    const persona = next.personas.find((entry) => entry.id === personaId);
    if (!persona) throw new Error("人物不存在。 ");
    const identity = persona.voice.identities.find((entry) => entry.id === identityId);
    if (!identity) throw new Error("声音身份不存在。 ");
    if (model.endsWith("plus")) identity.plusVoiceId = voiceId.trim();
    else identity.flashVoiceId = voiceId.trim();
    persona.updatedAt = now();
    return this.saveConfigUnlocked(next);
  }

  private async writeConfig(config: NarrasonConfig): Promise<void> {
    await this.assets.prepare(config);
    await this.assets.writeManifests(config);
    const disk = { ...config, personas: config.personas.map((persona) => this.assets.diskPersona(persona)) };
    const temp = `${this.configPath}.${randomUUID()}.tmp`;
    await writeFile(temp, `${JSON.stringify(disk, null, 2)}\n`, { mode: 0o600 });
    await rename(temp, this.configPath);
  }

  private async writeEnv(values: Record<string, string>): Promise<void> {
    const temp = `${this.envPath}.${randomUUID()}.tmp`;
    await writeFile(temp, serializeEnv(values), { mode: 0o600 });
    await rename(temp, this.envPath);
    await chmod(this.envPath, 0o600);
  }
}

function mimeTypeForMaster(file: string): string {
  if (/\.m4a$/iu.test(file)) return "audio/mp4";
  if (/\.mp3$/iu.test(file)) return "audio/mpeg";
  return "audio/wav";
}

export function migrateConfig(input: unknown): NarrasonConfig {
  if (!input || typeof input !== "object") return configSchema.parse(input);
  const legacy = input as Record<string, unknown>;
  if (legacy.version !== 1 && legacy.version !== 2 && legacy.version !== 3) return configSchema.parse(input);
  const next = structuredClone(legacy) as Record<string, any>;
  if (next.output?.format === "flac" || next.output?.format === "aac") next.output.format = "mp3";
  if (next.output) {
    next.output.realtimeSampleRate = next.output.realtimeSampleRate ?? next.output.sampleRate ?? 24000;
    next.output.fileSampleRate = next.output.fileSampleRate ?? next.output.sampleRate ?? 44100;
    delete next.output.sampleRate;
  }
  const firstPersona = Array.isArray(next.personas) ? next.personas[0] : undefined;
  next.version = 3;
  if (legacy.version === 1) {
    next.engine = { defaultModel: firstPersona?.defaultModel ?? "qwen-audio-3.0-tts-flash" };
    next.oralization = {
      prompt: DEFAULT_ORALIZATION_PROMPT,
    };
  }
  if (next.oralization?.promptMode === "default") next.oralization.prompt = DEFAULT_ORALIZATION_PROMPT;
  if (next.oralization) {
    if (next.oralization.prompt === LEGACY_DEFAULT_ORALIZATION_PROMPT) next.oralization.prompt = DEFAULT_ORALIZATION_PROMPT;
    if (next.oralization.prompt === PREVIOUS_DEFAULT_ORALIZATION_PROMPT) next.oralization.prompt = DEFAULT_ORALIZATION_PROMPT;
    delete next.oralization.promptMode;
    delete next.oralization.fidelity;
    if (Array.isArray(next.oralization.rules)) {
      if (next.oralization.rules.length === 0 || (next.oralization.rules.length === 1 && next.oralization.rules[0]?.id === "basics")) {
        next.oralization.rules = structuredClone(DEFAULT_ORALIZATION_RULES);
      } else if (!next.oralization.rules.some((rule: { id?: string }) => rule.id === "basics")) {
        next.oralization.rules.unshift(structuredClone(DEFAULT_ORALIZATION_RULES[0]));
      }
    }
  }
  for (const persona of next.personas ?? []) {
    delete persona.defaultModel;
    if (persona.language) {
      persona.language.targetRatio = persona.language.targetRatio ?? next.oralization?.targetRatio ?? persona.language.oralization ?? 0.7;
      persona.language.temperature = persona.language.temperature ?? next.oralization?.temperature ?? persona.language.creativity ?? 0.3;
      delete persona.language.creativity;
      delete persona.language.oralization;
      delete persona.language.style;
      delete persona.language.tone;
      delete persona.language.traits;
    }
    if (persona.performance) {
      persona.performance.instructions = persona.performance.instructions ?? persona.performance.instruction;
      delete persona.performance.instruction;
      delete persona.performance.emotion;
      delete persona.performance.energy;
      delete persona.performance.rhythm;
      delete persona.performance.variation;
    }
    if (persona.voice) {
      if (!Array.isArray(persona.voice.identities)) {
        persona.voice.identities = [{
          id: "voice_1",
          name: persona.voice.masterName ? "主声音" : "声音 01",
          flashVoiceId: persona.voice.flashVoiceId ?? "",
          plusVoiceId: persona.voice.plusVoiceId ?? "",
          masterFile: persona.voice.masterFile,
          masterName: persona.voice.masterName,
          masterMimeType: persona.voice.masterMimeType,
          previewPrompt: "清晨的光落在窗边，今天也适合认真讲一个好故事。",
        }];
        persona.voice.activeIdentityId = "voice_1";
      }
      delete persona.voice.source;
      delete persona.voice.systemVoice;
      delete persona.voice.flashVoiceId;
      delete persona.voice.plusVoiceId;
      delete persona.voice.masterFile;
      delete persona.voice.masterName;
      delete persona.voice.masterMimeType;
      delete persona.voice.timbreWarmth;
      delete persona.voice.clarity;
      delete persona.voice.stability;
      delete persona.voice.consistency;
    }
  }
  if (next.oralization) {
    delete next.oralization.temperature;
    delete next.oralization.targetRatio;
  }
  const config = configSchema.parse(next);
  config.oralization.prompt = buildUnifiedOralizationDocument(config.oralization.rules);
  config.provider.llmEndpoint = configuredTextEndpoint(config.provider.billingMode);
  return config;
}

export function redactedConfig(store: ConfigStore) {
  return {
    config: store.config,
    credentials: {
      dashscopeConfigured: Boolean(store.secrets.dashscopeApiKey),
      tokenPlanConfigured: Boolean(store.secrets.tokenPlanApiKey),
    },
  };
}
