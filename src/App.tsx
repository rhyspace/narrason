import { PersonaOrderList } from "./PersonaOrderList";
import { useEffect, useMemo, useRef, useState, type ChangeEvent, type ReactNode } from "react";
import {
  ArrowRight, CaretDown, CheckCircle, Cloud, Cpu, DownloadSimple, FileText, FloppyDisk, Headphones, Star,
  Key, ListBullets, LockKey, Play, Plus, SlidersHorizontal, SpeakerHigh, Stack, UploadSimple,
  Trash, UserFocus, Waveform, X, XCircle,
} from "@phosphor-icons/react";

type ModelId = "qwen-audio-3.0-tts-flash" | "qwen-audio-3.0-tts-plus";
type AudioFormat = "mp3" | "wav" | "opus" | "pcm";

type Persona = {
  avatar?: string;
  id: string;
  name: string;
  description: string;
  tags: string[];
  language: { prompt: string; richLanguageTags: string; targetRatio: number; temperature: number };
  performance: { instructions: string };
  voice: {
    activeIdentityId: string;
    identities: VoiceIdentity[];
    speed: number;
    pitch: number;
    volume: number;
  };
  createdAt: string;
  updatedAt: string;
};

type VoiceIdentity = {
  id: string;
  name: string;
  flashVoiceId: string;
  plusVoiceId: string;
  masterFile?: string;
  masterName?: string;
  masterMimeType?: string;
  enableVolumeNormalization?: boolean;
  previewPrompt: string;
};

type OralizationRule = { id: string; subject: string; handling: string };

const DEFAULT_ORALIZATION_RULES: OralizationRule[] = [
  { id: "basics", subject: "基本规则", handling: "先保留信息，再改变表达：结论、数字、条件、专名和必要术语必须保留。这里只处理书面结构与不适合朗读的内容；人物语气、篇幅、Temperature、富语言标签和 TTS 表现由人格配置决定。全部人物和终端共用此规则。" },
  { id: "headings", subject: "标题、章节与普通段落", handling: "保留原有的层次与逻辑顺序；标题转成自然的承接语，不把 Markdown 标记或孤立编号逐字读出。" },
  { id: "lists", subject: "有序列表、无序列表与步骤", handling: "按顺序组织成连贯口语；根据上下文读作第一步、下一点或几个要点，保留必要的先后关系。" },
  { id: "tables", subject: "表格、对照表与数据矩阵", handling: "不逐格朗读，先说明比较维度，再提炼主要关系、差异、结论和关键数值。" },
  { id: "links", subject: "链接、引用与网页地址", handling: "优先保留来源名称或网站名称；原始 URL 默认不读，只有地址本身是完成任务所必需时才简要说明。" },
  { id: "code", subject: "代码、命令、路径与配置字段", handling: "不逐字符朗读代码；说明用途、关键逻辑和需要保留的命令名、文件名、路径或配置值。" },
  { id: "identifiers", subject: "Token、密码、长 ID 与无意义识别串", handling: "避免完整朗读敏感或无意义长串；保留其类别与必要前缀，重要标识仅读足以区分的部分。" },
  { id: "diagrams", subject: "图表、Mermaid 与结构图", handling: "先理解主线关系，再口头说明流程、依赖或结论；不按节点或连线逐项机械朗读。" },
];

type NarrasonConfig = {
  version: 3;
  activePersonaId: string;
  engine: { defaultModel: ModelId };
  server: { host: string; port: number; maxQueue: number; maxConcurrent: number };
  provider: { billingMode: "auto" | "payg" | "token-plan"; workspaceId: string; region: "cn-beijing"; llmEndpoint: string; llmModel: string; llmThinking: boolean; enabledModels: ModelId[] };
  oralization: { prompt: string; rules: OralizationRule[] };
  output: { format: AudioFormat; realtimeSampleRate: 8000 | 16000 | 22050 | 24000 | 44100 | 48000; fileSampleRate: 8000 | 16000 | 22050 | 24000 | 44100 | 48000; bitRateKbps: number };
  chunking: { targetChars: number; maxInputChars: number; pauseMs: number };
  personas: Persona[];
};

type Readiness = { ready: boolean; checks: { apiKey: boolean; llmModel: boolean; voice: boolean; ffmpeg: boolean } };
type CloudVoiceDeletion = { pendingCount: number; message: string };
type ConfigResponse = { configRevision?: string; cloudVoiceDeletion?: CloudVoiceDeletion };
type ApiState = ConfigResponse & { config: NarrasonConfig; credentials: { dashscopeConfigured: boolean; tokenPlanConfigured: boolean }; readiness: Readiness };
type RunLogStatus = "queued" | "running" | "succeeded" | "failed" | "cancelled";
type RunLog = {
  id: string;
  requestedAt: string;
  startedAt?: string;
  completedAt?: string;
  status: RunLogStatus;
  endpoint: string;
  transport: "http" | "websocket";
  protocol: string;
  source: string;
  terminalId: string;
  request: { model: string; personaId: string; personaName: string; voiceIdentityId: string; voiceIdentityName: string; format: string; sampleRate: number; speed: number; speedSource: "request" | "persona"; oralizationRatio: number; instructionsChars: number; inputChars: number; inputSha256?: string };
  service: { billingMode: string; languageModel: string; thinkingEnabled: boolean };
  stages: Array<{ stage: string; at: string; elapsedMs: number; current?: number; total?: number }>;
  result?: { providerModel: string; providerRoute: "payg" | "token-plan"; upstream: { accessPoint: "按量付费" | "Token Plan"; textEndpoint: string; speechEndpoint: string; speechTransport: "websocket" | "http" }; fallbackReason?: "token-plan-quota" | "token-plan-unpurchased"; audioBytes: number; segments: number; timings: { queueWaitMs: number; prepareMs: number; oralizeMs: number; ttsMs: number; downloadMs: number; mergeMs: number; totalMs: number; segments: number }; textStats: { inputChars: number; oralizedChars: number; targetRatio: number }; tokenUsage?: { promptTokens: number; completionTokens: number; totalTokens: number; cachedInputTokens?: number }; metrics: { actualCompressionRatio: number; textFirstTokenMs: number | null; textTotalMs: number; textCharsPerSecond: number; voiceFirstAudioMs: number; voiceTotalMs: number; audioDurationMs: number; rtf: number | null } };
  error?: { code: string; message: string };
};
type RunLogPayload = { records: RunLog[]; summary: { total: number; succeeded: number; failed: number; cancelled: number; active: number; successRate: number; inputChars: number; oralizedChars: number; audioBytes: number; averageTotalMs: number; tokenUsageRuns: number; promptTokens: number; completionTokens: number; totalTokens: number; bySource: Array<{ source: string; count: number }>; byUpstream: Array<{ route: "payg" | "token-plan"; accessPoint: "按量付费" | "Token Plan"; count: number; succeeded: number; failed: number; cancelled: number; inputChars: number; oralizedChars: number; audioBytes: number; totalTokens: number; averageTotalMs: number }> }; retention: { maxEntries: number; retentionDays: number } };

const navItems = [
  ["engine", "模型与引擎", "核心能力与服务接入", Cpu],
  ["oralization", "口语化改造", "全文流式改写与通用规则", FileText],
  ["personalization", "讲述人格化", "人物、语言与声音身份", UserFocus],
  ["delivery", "输出与合成", "实时协议、文件输出与服务", SpeakerHigh],
  ["logs", "运行记录", "跨终端调用与性能统计", ListBullets],
] as const;

type PageId = typeof navItems[number][0];

const pageMeta: Record<PageId, { title: string; subtitle: string }> = {
  engine: { title: "模型与引擎", subtitle: "设置所有人物共享的核心模型、连接与服务能力" },
  oralization: { title: "口语化改造", subtitle: "定义文字怎样流式变成连续、可直接朗读的口播稿" },
  personalization: { title: "讲述人格化", subtitle: "为每个人物单独定义语言、表演方式和声音身份" },
  delivery: { title: "输出与合成", subtitle: "区分实时 PCM 播放与完整音频文件的兼容输出" },
  logs: { title: "运行记录", subtitle: "集中查看所有终端的调用、路由与完整性能链路" },
};

const VOICE_PREVIEW_PROMPTS = [
  "清晨的光落在窗边，今天也适合认真讲一个好故事。",
  "真正让人记住的，往往不是答案，而是抵达答案的过程。",
  "慢一点听，你会发现每个细节都在悄悄改变故事的方向。",
  "我们从一个简单的问题开始，再一起看见它背后的完整世界。",
  "此刻，让声音带着温度，把复杂的内容讲得清楚又自然。",
];

function normalizeConfigShape(config: NarrasonConfig): NarrasonConfig {
  const savedRules = config.oralization?.rules ?? [];
  const rules = savedRules.length === 0
    ? structuredClone(DEFAULT_ORALIZATION_RULES)
    : savedRules.some((rule) => rule.id === "basics")
      ? savedRules.length === 1
        ? structuredClone(DEFAULT_ORALIZATION_RULES)
        : savedRules
      : [structuredClone(DEFAULT_ORALIZATION_RULES[0]), ...savedRules];
  return {
    ...config,
    personas: [...config.personas.filter((persona) => persona.id === config.activePersonaId), ...config.personas.filter((persona) => persona.id !== config.activePersonaId)].map((persona) => ({ ...persona, tags: persona.tags ?? [] })),
    oralization: {
      ...config.oralization,
      rules,
      prompt: buildUnifiedOralizationDocument(rules),
    },
  };
}

function buildUnifiedOralizationDocument(rules: OralizationRule[]): string {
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

export function App() {
  const [state, setState] = useState<ApiState | null>(null);
  const [apiKeys, setApiKeys] = useState({ payg: "", tokenPlan: "" });
  const [loading, setLoading] = useState(false);
  const [notice, setNotice] = useState<{ kind: "success" | "error"; text: string } | null>(null);
  const [previewUrl, setPreviewUrl] = useState<string | null>(null);
  const [previewOpen, setPreviewOpen] = useState(false);
  const [previewing, setPreviewing] = useState(false);
  const [cloningTarget, setCloningTarget] = useState<string | null>(null);
  const [voicePreviewTarget, setVoicePreviewTarget] = useState<string | null>(null);
  const [voicePreviewUrls, setVoicePreviewUrls] = useState<Record<string, string>>({});
  const [uploadIdentityId, setUploadIdentityId] = useState<string | null>(null);
  const [activePage, setActivePage] = useState<PageId>("engine");
  const [personasExpanded, setPersonasExpanded] = useState(true);
  const [editingPersonaId, setEditingPersonaId] = useState<string | null>(null);
  const [mobilePersonaView, setMobilePersonaView] = useState<"list" | "detail">("list");
  const [personaSearch, setPersonaSearch] = useState("");
  const [personaActionsOpen, setPersonaActionsOpen] = useState(false);
  const [reorderingPersonas, setReorderingPersonas] = useState(false);
  const [retryingVoiceDeletion, setRetryingVoiceDeletion] = useState(false);
  const [tagDraft, setTagDraft] = useState("");
  const [runLogs, setRunLogs] = useState<RunLogPayload | null>(null);
  const [logsLoading, setLogsLoading] = useState(false);
  const [logStatus, setLogStatus] = useState<"all" | RunLogStatus>("all");
  const [selectedLogId, setSelectedLogId] = useState<string | null>(null);
  const [editingOralizationRuleId, setEditingOralizationRuleId] = useState<string | null>(null);
  const mainRef = useRef<HTMLElement>(null);
  const importRef = useRef<HTMLInputElement>(null);
  const masterRef = useRef<HTMLInputElement>(null);

  const config = state?.config;
  const persona = useMemo(() => config?.personas.find((item) => item.id === editingPersonaId) ?? config?.personas.find((item) => item.id === config.activePersonaId), [config, editingPersonaId]);

  useEffect(() => {
    void loadConfig();
    void loadLogs();
    return () => { if (previewUrl) URL.revokeObjectURL(previewUrl); };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    if (activePage === "logs") void loadLogs();
    // The page switch intentionally refreshes a concise operational view.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [activePage]);

  async function api(path: string, init: RequestInit = {}) {
    const response = await fetch(path, {
      ...init,
      headers: { ...(init.body ? { "content-type": "application/json" } : {}), ...init.headers, "x-narrason-cloud-voice-deletion": "1" },
    });
    if (!response.ok) {
      const payload = await response.json().catch(() => ({})) as { error?: string | { message?: string } };
      throw new Error(typeof payload.error === "string" ? payload.error : payload.error?.message ?? `请求失败（${response.status}）`);
    }
    return response;
  }

  async function loadConfig() {
    setLoading(true);
    try {
      const response = await api("/api/config");
      const payload = await response.json() as ApiState;
      setState({ ...payload, config: normalizeConfigShape(payload.config) });
    } catch (error) { showError(error); }
    finally { setLoading(false); }
  }

  async function loadLogs() {
    setLogsLoading(true);
    try {
      const response = await api("/api/request-logs?limit=100");
      setRunLogs(normalizeRunLogPayload(await response.json() as RunLogPayload));
    } catch (error) { showError(error); }
    finally { setLogsLoading(false); }
  }

  function updateConfig(mutator: (next: NarrasonConfig) => void) {
    setState((current) => {
      if (!current) return current;
      const next = structuredClone(current);
      mutator(next.config);
      next.config.oralization.prompt = buildUnifiedOralizationDocument(next.config.oralization.rules);
      return next;
    });
  }

  function updatePersona(mutator: (next: Persona) => void) {
    updateConfig((next) => {
      const active = next.personas.find((item) => item.id === persona?.id);
      if (!active) return;
      mutator(active);
      active.updatedAt = new Date().toISOString();
    });
  }

  function togglePersonaOrder() {
    setPersonaSearch("");
    setReorderingPersonas((value) => !value);
  }

  function orderPersonas(ids: string[]) {
    updateConfig((next) => {
      if (ids.length !== next.personas.length || new Set(ids).size !== ids.length || ids.some((id) => !next.personas.some((item) => item.id === id))) return;
      next.personas = ids.map((id) => next.personas.find((item) => item.id === id)!);
      next.activePersonaId = next.personas[0].id;
    });
  }

  function selectPersona(personaId: string) {
    if (reorderingPersonas) { setEditingPersonaId(personaId); return; }
    setEditingPersonaId(personaId);
    setTagDraft("");
    setMobilePersonaView("detail");
    setPersonaActionsOpen(false);
    setActivePage("personalization");
    if (window.matchMedia("(max-width: 760px)").matches) window.scrollTo({ top: 0, behavior: "smooth" });
    else mainRef.current?.scrollTo({ top: 0 });
  }

  function updatePersonaId(value: string) {
    if (!config || !persona || value === persona.id) return;
    if (config.personas.some((item) => item.id !== persona.id && item.id === value)) {
      showError(new Error("人物 ID 必须唯一。"));
      return;
    }
    updateConfig((next) => {
      const active = next.personas.find((item) => item.id === persona.id);
      if (!active) return;
      active.id = value;
      active.updatedAt = new Date().toISOString();
      if (next.activePersonaId === persona.id) next.activePersonaId = value;
    });
    setEditingPersonaId(value);
  }

  async function save() {
    if (!config) return false;
    setLoading(true);
    try {
      if (apiKeys.payg.trim()) await api("/api/credentials", { method: "PUT", body: JSON.stringify({ mode: "payg", apiKey: apiKeys.payg }) });
      if (apiKeys.tokenPlan.trim()) await api("/api/credentials", { method: "PUT", body: JSON.stringify({ mode: "token-plan", apiKey: apiKeys.tokenPlan }) });
      setApiKeys({ payg: "", tokenPlan: "" });
      const response = await api("/api/config", { method: "PUT", headers: state?.configRevision ? { "if-match": state.configRevision } : {}, body: JSON.stringify(config) });
      const payload = await response.json() as ConfigResponse & { config: NarrasonConfig; readiness: Readiness };
      setState((current) => current ? {
        ...current,
        config: payload.config,
        configRevision: payload.configRevision,
        cloudVoiceDeletion: payload.cloudVoiceDeletion,
        readiness: payload.readiness,
        credentials: {
          dashscopeConfigured: current.credentials.dashscopeConfigured || Boolean(apiKeys.payg.trim()),
          tokenPlanConfigured: current.credentials.tokenPlanConfigured || Boolean(apiKeys.tokenPlan.trim()),
        },
      } : current);
      if (payload.cloudVoiceDeletion?.pendingCount) {
        showError(new Error(payload.cloudVoiceDeletion.message));
        return false;
      }
      showSuccess("配置已保存；监听地址和端口会在服务重启后生效。 ");
      return true;
    } catch (error) { showError(error); return false; }
    finally { setLoading(false); }
  }

  async function retryCloudVoiceDeletion() {
    setRetryingVoiceDeletion(true);
    try {
      const response = await api("/api/voice-deletions/retry", { method: "POST" });
      const payload = await response.json() as { cloudVoiceDeletion: CloudVoiceDeletion };
      setState((current) => current ? { ...current, cloudVoiceDeletion: payload.cloudVoiceDeletion } : current);
      if (payload.cloudVoiceDeletion.pendingCount) showError(new Error(payload.cloudVoiceDeletion.message));
      else showSuccess("待删百炼音色已全部删除。");
    } catch (error) { showError(error); }
    finally { setRetryingVoiceDeletion(false); }
  }

  async function preview() {
    if (!persona) return;
    if (!await save()) return;
    setPreviewOpen(true);
    setPreviewing(true);
    try {
      const response = await api("/api/preview", { method: "POST", body: JSON.stringify({ personaId: persona.id, model: "narrason-auto" }) });
      const blob = await response.blob();
      if (previewUrl) URL.revokeObjectURL(previewUrl);
      setPreviewUrl(URL.createObjectURL(blob));
    } catch (error) { showError(error); }
    finally { setPreviewing(false); }
  }

  function addPersona() {
    if (!config || !persona) return;
    const id = `narrator_${Date.now().toString(36)}`;
    const createdAt = new Date().toISOString();
    const copy: Persona = structuredClone(persona);
    Object.assign(copy, { id, name: "新讲述者", description: "", tags: [], createdAt, updatedAt: createdAt });
    copy.voice.activeIdentityId = "voice_1";
    copy.voice.identities = [{ id: "voice_1", name: "声音 01", flashVoiceId: "", plusVoiceId: "", previewPrompt: VOICE_PREVIEW_PROMPTS[0] }];
    updateConfig((next) => { next.personas.push(copy); });
    setEditingPersonaId(id);
    setActivePage("personalization");
    setMobilePersonaView("detail");
    setPersonaActionsOpen(false);
    setPersonasExpanded(true);
    showSuccess("已创建新人物草稿，请自定义人物 ID 后保存。 ");
  }

  function deletePersona() {
    if (!config || !persona) return;
    if (config.personas.length <= 1) {
      showError(new Error("至少需要保留一个讲述人物。 "));
      return;
    }
    if (!window.confirm(`确定删除“${persona.name}”吗？保存后会同步删除其不再被其他人物使用的百炼 Flash / Plus 音色，云端删除不可撤销。本地模板和原音归档保留。`)) return;
    updateConfig((next) => {
      next.personas = next.personas.filter((item) => item.id !== persona.id);
      next.activePersonaId = next.personas[0].id;
    });
    setEditingPersonaId(null);
    if (window.matchMedia("(max-width: 760px)").matches) setMobilePersonaView("list");
    setPersonaActionsOpen(false);
    showSuccess(`已删除“${persona.name}”草稿，请保存配置以生效。 `);
  }

  function addTag() {
    if (!config || !persona) return;
    const tag = tagDraft.trim();
    if (!tag) return;
    if (tag.length > 40 || ["自动", "auto"].includes(tag.toLocaleLowerCase()) || config.personas.some((item) => item.tags?.some((value) => value.toLocaleLowerCase() === tag.toLocaleLowerCase()))) {
      showError(new Error("标签最多 40 字，须全局唯一，且不能是“自动”。"));
      return;
    }
    updatePersona((next) => { next.tags = [...(next.tags ?? []), tag]; });
    setTagDraft("");
  }

  async function uploadMaster(event: ChangeEvent<HTMLInputElement>) {
    const file = event.target.files?.[0];
    const identityId = uploadIdentityId;
    if (!file || !persona || !identityId) return;
    if (file.size > 20 * 1024 * 1024) { showError(new Error("母本音频不能超过 20 MB。 ")); return; }
    if (!await save()) return;
    setLoading(true);
    try {
      const data = await fileToDataUrl(file);
      const response = await api(`/api/personas/${encodeURIComponent(persona.id)}/voices/${encodeURIComponent(identityId)}/master`, { method: "POST", body: JSON.stringify({ fileName: file.name, mimeType: file.type, data }) });
      const payload = await response.json() as ConfigResponse & { config: NarrasonConfig; readiness: Readiness };
      setState((current) => current ? { ...current, config: payload.config, configRevision: payload.configRevision, cloudVoiceDeletion: payload.cloudVoiceDeletion, readiness: payload.readiness } : current);
      showSuccess("模板声音已保存，可以试听并创建与它对应的复刻音色。 ");
    } catch (error) { showError(error); }
    finally { setLoading(false); setUploadIdentityId(null); event.target.value = ""; }
  }

  async function cloneVoice(identityId: string, model: ModelId) {
    if (!persona) return;
    const identity = persona.voice.identities.find((item) => item.id === identityId);
    if (!identity?.masterFile) { showError(new Error("请先上传用于复刻的模板声音。 ")); return; }
    if (!await save()) return;
    const target = `${identityId}:${model}`;
    setCloningTarget(target);
    try {
      const response = await api(`/api/personas/${encodeURIComponent(persona.id)}/voices/${encodeURIComponent(identityId)}/clone`, { method: "POST", body: JSON.stringify({ model, enableVolumeNormalization: identity.enableVolumeNormalization ?? true }) });
      const payload = await response.json() as ConfigResponse & { config: NarrasonConfig; readiness: Readiness; voiceId: string };
      setState((current) => current ? { ...current, config: payload.config, configRevision: payload.configRevision, cloudVoiceDeletion: payload.cloudVoiceDeletion, readiness: payload.readiness } : current);
      showSuccess(`${identity.name}的 ${model.endsWith("plus") ? "Plus" : "Flash"} 复刻声音已创建，可以立即试听。 `);
    } catch (error) { showError(error); }
    finally { setCloningTarget(null); }
  }

  async function previewClonedVoice(identity: VoiceIdentity, model: ModelId) {
    if (!persona) return;
    if (!await save()) return;
    const target = `${identity.id}:${model}`;
    setVoicePreviewTarget(target);
    try {
      const response = await api(`/api/personas/${encodeURIComponent(persona.id)}/voices/${encodeURIComponent(identity.id)}/preview`, { method: "POST", body: JSON.stringify({ model, text: identity.previewPrompt }) });
      const url = URL.createObjectURL(await response.blob());
      setVoicePreviewUrls((current) => {
        if (current[target]) URL.revokeObjectURL(current[target]);
        return { ...current, [target]: url };
      });
    } catch (error) { showError(error); }
    finally { setVoicePreviewTarget(null); }
  }

  function addVoiceIdentity() {
    const id = `voice_${Date.now().toString(36)}`;
    updatePersona((next) => {
      next.voice.identities.push({ id, name: `声音 ${String(next.voice.identities.length + 1).padStart(2, "0")}`, flashVoiceId: "", plusVoiceId: "", previewPrompt: VOICE_PREVIEW_PROMPTS[next.voice.identities.length % VOICE_PREVIEW_PROMPTS.length] });
    });
    window.setTimeout(() => document.getElementById(`voice-card-${id}`)?.scrollIntoView({ behavior: "smooth", block: "center" }), 0);
  }

  function removeVoiceIdentity(identityId: string) {
    if (!persona || persona.voice.identities.length <= 1) { showError(new Error("至少保留一组声音身份。")); return; }
    if (!window.confirm("删除这组声音？保存后会同步删除不再被其他人物或声音使用的百炼 Flash / Plus 音色，云端删除不可撤销。本地模板和原音归档保留。")) return;
    updatePersona((next) => {
      next.voice.identities = next.voice.identities.filter((item) => item.id !== identityId);
      if (next.voice.activeIdentityId === identityId) next.voice.activeIdentityId = next.voice.identities[0].id;
    });
  }

  function randomizeVoicePrompt(identityId: string) {
    updatePersona((next) => {
      const identity = next.voice.identities.find((item) => item.id === identityId);
      if (!identity) return;
      const currentIndex = VOICE_PREVIEW_PROMPTS.indexOf(identity.previewPrompt);
      identity.previewPrompt = VOICE_PREVIEW_PROMPTS[(currentIndex + 1 + Math.floor(Math.random() * (VOICE_PREVIEW_PROMPTS.length - 1))) % VOICE_PREVIEW_PROMPTS.length];
    });
  }

  function addOralizationRule() {
    const id = `rule_${Date.now().toString(36)}`;
    updateConfig((next) => {
      next.oralization.rules.push({ id, subject: "新的内容类型", handling: "说明遇到这类内容时，应当保留哪些信息，并怎样转换为自然口语。" });
    });
    setEditingOralizationRuleId(id);
  }

  function updateOralizationRule(ruleId: string, field: "subject" | "handling", value: string) {
    updateConfig((next) => {
      const rule = next.oralization.rules.find((item) => item.id === ruleId);
      if (rule) rule[field] = value;
    });
  }

  function removeOralizationRule(ruleId: string) {
    updateConfig((next) => { next.oralization.rules = next.oralization.rules.filter((item) => item.id !== ruleId); });
    if (editingOralizationRuleId === ruleId) setEditingOralizationRuleId(null);
  }

  async function exportConfig() {
    try {
      const response = await api("/api/export");
      const url = URL.createObjectURL(await response.blob());
      const anchor = document.createElement("a");
      anchor.href = url; anchor.download = "narrason-config.json"; anchor.click();
      URL.revokeObjectURL(url);
    } catch (error) { showError(error); }
  }

  async function importConfig(event: ChangeEvent<HTMLInputElement>) {
    const file = event.target.files?.[0];
    if (!file) return;
    try {
      const parsed = JSON.parse(await file.text());
      if (!window.confirm("导入会替换当前配置。若移除了现有人物或声音，会同步删除不再使用的百炼 Flash / Plus 音色，云端删除不可撤销。本地模板和原音归档保留。继续导入？")) return;
      setLoading(true);
      const response = await api("/api/import", { method: "POST", headers: state?.configRevision ? { "if-match": state.configRevision } : {}, body: JSON.stringify(parsed) });
      const payload = await response.json() as ConfigResponse & { config: NarrasonConfig; readiness: Readiness };
      setState((current) => current ? { ...current, config: payload.config, configRevision: payload.configRevision, cloudVoiceDeletion: payload.cloudVoiceDeletion, readiness: payload.readiness } : current);
      if (payload.cloudVoiceDeletion?.pendingCount) showError(new Error(payload.cloudVoiceDeletion.message));
      else showSuccess("配置已校验并导入。 ");
    } catch (error) { showError(error); }
    finally { setLoading(false); event.target.value = ""; }
  }

  function showSuccess(text: string) { setNotice({ kind: "success", text }); window.setTimeout(() => setNotice(null), 3200); }
  function showError(error: unknown) { setNotice({ kind: "error", text: error instanceof Error ? error.message : String(error) }); }

  async function uploadAvatar(file?: File) {
    if (!file) return;
    try {
      if (!["image/jpeg", "image/png", "image/webp"].includes(file.type) || file.size > 10 * 1024 * 1024) throw new Error("请选择 10 MB 以内的 PNG、JPEG 或 WebP 图片。");
      const image = await createImageBitmap(file);
      const canvas = document.createElement("canvas");
      canvas.width = canvas.height = 256;
      const context = canvas.getContext("2d");
      if (!context) throw new Error("无法处理头像图片");
      const side = Math.min(image.width, image.height);
      context.fillStyle = "#ffffff";
      context.fillRect(0, 0, 256, 256);
      context.drawImage(image, (image.width - side) / 2, (image.height - side) / 2, side, side, 0, 0, 256, 256);
      image.close();
      const avatar = canvas.toDataURL("image/jpeg", 0.8);
      updatePersona((next) => { next.avatar = avatar; });
    } catch (error) { showError(error); }
  }

  if (!state || !config || !persona) return <div className="loading-screen"><img src="/assets/narrason-mark.png" alt="" /><span>{loading ? "正在连接 Narrason…" : "无法读取配置"}</span>{notice && <p role="alert">{notice.text}</p>}<button className="secondary" disabled={loading} onClick={() => void loadConfig()}>重新连接</button></div>;
  const tokenPlanEndpoints = aliyunEndpoints("token-plan");
  const paygEndpoints = aliyunEndpoints("payg");
  const categoryReady: Record<PageId, boolean> = {
    engine: state.readiness.checks.apiKey && state.readiness.checks.llmModel && config.provider.enabledModels.includes(config.engine.defaultModel),
    oralization: Boolean(config.oralization.prompt.trim()),
    personalization: state.readiness.checks.voice,
    delivery: config.chunking.targetChars > 0 && config.output.realtimeSampleRate > 0 && config.output.fileSampleRate > 0,
    logs: false,
  };
  const normalizedPersonaSearch = personaSearch.trim().toLocaleLowerCase();
  const filteredPersonas = config.personas.filter((item) =>
    [item.name, item.id, ...(item.tags ?? [])].some((value) => value.toLocaleLowerCase().includes(normalizedPersonaSearch)),
  );

  return (
    <div inert={loading || retryingVoiceDeletion || previewing || cloningTarget !== null || voicePreviewTarget !== null} className={activePage === "personalization" && mobilePersonaView === "list" ? "app-shell mobile-persona-list" : "app-shell"}>
      <aside className="sidebar">
        <Brand />
        <nav aria-label="配置导航">
          <div className="nav-section">
            <div className="nav-section-heading server"><LockKey size={14} weight="fill" /><span><strong>服务端</strong><small>全局处理与运行配置</small></span></div>
            {navItems.filter(([id]) => id !== "personalization").map(([id, title, subtitle, Icon]) => (
                <button key={id} className={activePage === id ? "nav-item active" : "nav-item"} onClick={() => { setActivePage(id); setPersonaActionsOpen(false); mainRef.current?.scrollTo({ top: 0 }); }}>
                <Icon size={19} weight={activePage === id ? "fill" : "regular"} />
                <span><strong>{title}</strong><small>{subtitle}</small></span>
                {id !== "logs" && categoryReady[id] && <CheckCircle className="nav-check" size={16} weight="fill" aria-label="已配置" />}
              </button>
            ))}
          </div>
          <div className="nav-section client">
            <div className="nav-section-heading client"><UserFocus size={14} weight="fill" /><span><strong>客户端</strong><small>个人的个性化讲述</small></span></div>
            {navItems.filter(([id]) => id === "personalization").map(([id, title, subtitle, Icon]) => (
              <div className="nav-group" key={id}>
                <button className={activePage === id ? "nav-item active" : "nav-item"} onClick={() => {
                  setActivePage(id);
                  setPersonaActionsOpen(false);
                  if (window.matchMedia("(max-width: 760px)").matches) {
                    setMobilePersonaView("list");
                    window.scrollTo({ top: 0, behavior: "smooth" });
                  } else {
                    setMobilePersonaView("detail");
                    setPersonasExpanded((current) => activePage === id ? !current : true);
                    mainRef.current?.scrollTo({ top: 0 });
                  }
                }} aria-expanded={window.matchMedia("(max-width: 760px)").matches ? undefined : personasExpanded}>
                  <Icon size={19} weight={activePage === id ? "fill" : "regular"} />
                  <span><strong>{title}</strong><small>{subtitle}</small></span>
                  {categoryReady[id] && <CheckCircle className="nav-check" size={16} weight="fill" aria-label="已配置" />}
                  <CaretDown className={personasExpanded ? "nav-caret expanded" : "nav-caret"} size={13} weight="bold" />
                </button>
                {personasExpanded && <div className="persona-nav-list" aria-label="讲述人物">
                  <button type="button" className="persona-order-toggle" onClick={togglePersonaOrder} disabled={config.personas.length < 2}>{reorderingPersonas ? "完成排序" : "调整顺序"}</button>
                  <PersonaOrderList items={config.personas} enabled={reorderingPersonas} className="persona-order-list" onOrder={orderPersonas}>
                    {(item, index) => <button key={item.id} type="button" className={activePage === "personalization" && item.id === persona.id ? "persona-nav-item active" : "persona-nav-item"} onClick={() => selectPersona(item.id)}><span className="persona-nav-avatar">{item.avatar ? <img src={item.avatar} alt="" /> : item.name.trim().slice(0, 1) || "人"}</span><span><strong>{item.name || "未命名人物"}{index === 0 && <Star size={11} weight="fill" className="default-star" aria-label="默认人物" />}</strong><small>{item.tags?.length ? item.tags.join(" · ") : "暂无标签"}</small></span></button>}
                  </PersonaOrderList>
                  {reorderingPersonas && <p className="persona-order-hint">拖动把手排列，第一位为默认人物。保存后生效。</p>}
                  <button type="button" className="persona-nav-add" onClick={addPersona}><Plus size={13} weight="bold" /> 添加人物</button>
                </div>}
              </div>
            ))}
          </div>
        </nav>
        <div className="sidebar-context"><strong>{activePage === "personalization" ? "客户端人格库" : activePage === "logs" ? "运行观察" : "服务端全局设置"}</strong><span>{activePage === "logs" ? "覆盖所有终端；仅保存统计元数据" : activePage === "personalization" ? "由客户端管理，统一保存并供所有终端使用" : "仅服务端可编辑；对所有人格生效"}</span></div>
        <div className="sidebar-footer">© 2026 Narrason<br />AI Narrator with Personality</div>
      </aside>

      <main ref={mainRef} className="main-panel">
        {!!state.cloudVoiceDeletion?.pendingCount && <div className="cloud-deletion-notice" role="status">
          <span>{state.cloudVoiceDeletion.message}</span>
          <button type="button" className="secondary" onClick={() => void retryCloudVoiceDeletion()} disabled={retryingVoiceDeletion}>重试云端删除</button>
        </div>}
        <header className="page-header">
          <div><span className="page-eyebrow">{activePage === "logs" ? "OBSERVABILITY" : "SETTINGS"}</span><h1>{pageMeta[activePage].title}</h1><p>{pageMeta[activePage].subtitle}</p></div>
          <div className="header-actions">
            {activePage === "logs" ? <button className="secondary" onClick={() => void loadLogs()} disabled={logsLoading}><ArrowRight size={17} /> {logsLoading ? "刷新中…" : "刷新记录"}</button> : <>
              <StatusBadge readiness={state.readiness} />
              {activePage === "personalization" && <>
                <div className="persona-desktop-actions">
                  <button className="danger-ghost" onClick={deletePersona} disabled={config.personas.length <= 1}><Trash size={17} /> 删除人物</button>
                  <button className="secondary" onClick={() => void preview()} disabled={previewing}><Play size={17} weight="fill" /> 预览人物</button>
                </div>
                <div className="persona-mobile-actions">
                  <button className="secondary" aria-expanded={personaActionsOpen} onClick={() => setPersonaActionsOpen((open) => !open)}><ListBullets size={16} /> 更多 <CaretDown size={12} /></button>
                  {personaActionsOpen && <div className="persona-mobile-action-menu">
                    <button type="button" onClick={() => { setPersonaActionsOpen(false); void preview(); }} disabled={previewing}><Play size={16} /> 预览人物</button>
                    <button type="button" className="danger" onClick={deletePersona} disabled={config.personas.length <= 1}><Trash size={16} /> 删除人物</button>
                  </div>}
                </div>
              </>}
              <button className="primary" onClick={() => { setPersonaActionsOpen(false); void save(); }} disabled={loading}><FloppyDisk size={17} /> {loading ? "处理中…" : "保存配置"}</button>
            </>}
          </div>
        </header>

        {activePage === "engine" && <div className="page-content">
          <section className="settings-section cloud-service-section">
            <SectionTitle number="01" title="阿里云百炼服务" />
            <div className="cloud-service-heading">
              <div className="cloud-provider"><span><Cloud size={23} weight="duotone" /></span><div><strong>阿里云百炼 · Model Studio</strong><small>华北 2（北京）· 文本与语音共用业务空间凭据</small></div></div>
              <div className="automatic-billing-control">
                <Toggle label="优先使用 Token Plan，额度用尽后自动切换按量付费" checked={config.provider.billingMode === "auto"} onChange={(checked) => updateConfig((next) => {
                  next.provider.billingMode = checked ? "auto" : "payg";
                  next.provider.workspaceId = "";
                  next.provider.llmEndpoint = aliyunEndpoints(next.provider.billingMode).text;
                  if (checked) {
                    next.engine.defaultModel = "qwen-audio-3.0-tts-plus";
                    next.provider.enabledModels = ["qwen-audio-3.0-tts-flash", "qwen-audio-3.0-tts-plus"];
                  }
                })} />
                <p>开启时先用 Token Plan Plus；只有套餐额度明确用尽，才从头改走按量付费 Flash。</p>
              </div>
            </div>
            <div className="provider-access-grid">
              <ProviderAccessCard
                title="按量付费"
                subtitle="标准北京接入点 · 自动模式的回退路径"
                apiKeyLabel={`API Key · ${state.credentials.dashscopeConfigured ? "已配置" : "未配置"}`}
                apiKey={apiKeys.payg}
                apiKeyPlaceholder={state.credentials.dashscopeConfigured ? "留空则保持现有密钥" : "sk-..."}
                onApiKeyChange={(value) => setApiKeys((current) => ({ ...current, payg: value }))}
                endpoints={paygEndpoints}
              />
              <ProviderAccessCard
                title="Token Plan"
                subtitle="套餐专属接入点 · 自动模式的优先路径"
                apiKeyLabel={`API Key · ${state.credentials.tokenPlanConfigured ? "已配置" : "未配置"}`}
                apiKey={apiKeys.tokenPlan}
                apiKeyPlaceholder={state.credentials.tokenPlanConfigured ? "留空则保持现有密钥" : "sk-sp-..."}
                onApiKeyChange={(value) => setApiKeys((current) => ({ ...current, tokenPlan: value }))}
                endpoints={tokenPlanEndpoints}
              />
            </div>
            <p className="hint">{config.provider.billingMode === "auto" ? "默认先用右侧 Token Plan 专属接入点与 Plus；仅在上游明确返回套餐额度耗尽时，整次请求从头改走左侧按量付费接入点与 Flash。普通限流和连接错误不会触发付费回退。" : "自动回退未开启，所有调用只使用左侧按量付费接入点；右侧 Token Plan 配置会保留备用。"}</p>
          </section>

          <section className="settings-section model-config-section">
            <SectionTitle number="02" title="模型配置" />
            <div className="model-channels">
              <div className="model-channel">
                <div className="channel-heading"><FileText size={20} weight="duotone" /><div><strong>语言模型</strong><span>负责把原始内容整理成口播稿</span></div></div>
                <Field label="文本 Model ID" value={config.provider.llmModel} placeholder="例如 qwen3.7-flash" onChange={(value) => updateConfig((next) => { next.provider.llmModel = value; })} />
                <Toggle label="启用改写模型推理" checked={config.provider.llmThinking} onChange={(checked) => updateConfig((next) => { next.provider.llmThinking = checked; })} />
                <p className="hint">默认关闭以缩短改写等待时间；启用后模型会先推理再生成口播稿。通用格式规则在“口语化改造”，压缩率与随机度按人物维护。</p>
              </div>
              <div className="model-channel speech-channel">
                <div className="channel-heading"><Waveform size={20} weight="duotone" /><div><strong>语音模型</strong><span>Qwen Audio 3.0 TTS · 中国北京</span></div></div>
                <Select label="全局默认模型" value={config.engine.defaultModel} onChange={(value) => updateConfig((next) => { next.engine.defaultModel = value as ModelId; })} options={config.provider.billingMode === "auto" ? [["qwen-audio-3.0-tts-plus", "自动：优先 Plus · 额度用尽回退 Flash"]] : config.provider.billingMode === "token-plan" ? [["qwen-audio-3.0-tts-plus", "qwen-audio-3.0-tts-plus · Token Plan"]] : [["qwen-audio-3.0-tts-flash", "qwen-audio-3.0-tts-flash · 默认"], ["qwen-audio-3.0-tts-plus", "qwen-audio-3.0-tts-plus · 高质量"]]} />
                {config.provider.billingMode === "auto" ? <div className="plan-model-lock"><ArrowRight size={15} /><span><strong>自动策略：Token Plan Plus → 按量 Flash</strong><small>两种模型与两组对应 Voice ID 都会启用，保存时再次校验。</small></span></div> : config.provider.billingMode === "token-plan" ? <div className="plan-model-lock"><LockKey size={15} /><span><strong>Token Plan 仅启用 Plus</strong><small>Flash 已自动关闭，保存时也会再次校验。</small></span></div> : <div className="model-toggles">
                  <Toggle label="启用 Flash" checked={config.provider.enabledModels.includes("qwen-audio-3.0-tts-flash")} onChange={(checked) => updateConfig((next) => { next.provider.enabledModels = toggleModel(next.provider.enabledModels, "qwen-audio-3.0-tts-flash", checked); })} />
                  <Toggle label="启用 Plus" checked={config.provider.enabledModels.includes("qwen-audio-3.0-tts-plus")} onChange={(checked) => updateConfig((next) => { next.provider.enabledModels = toggleModel(next.provider.enabledModels, "qwen-audio-3.0-tts-plus", checked); })} />
                </div>}
              </div>
            </div>
          </section>

        </div>}

        {activePage === "oralization" && <div className="page-content oralization-page">
          <section className="settings-section oralization-method-section">
            <SectionTitle title="处理流程与逻辑" />
            <p className="section-intro">普通文档保持全文上下文并流式改写；只有超过 12,000 字符的超长文档才进入章节级处理。这里描述当前实际流水线，后续优化以它为基线。</p>
            <div className="oralization-method-grid">
              <div className="method-step"><span>1</span><div><strong>全文或章节级输入</strong><p>12,000 字符以内一次提交全文；超长文档优先沿用 Markdown / HTML 标题，再按自然段组合，极端长段才按句子与字符兜底。</p></div></div>
              <div className="method-step"><span>2</span><div><strong>语言模型流式改写</strong><p>每个全文或章节单元只发起一次 SSE 请求，从全局判断结构、重点与压缩比例，不再按约 500 字拆成多次改写。</p></div></div>
              <div className="method-step"><span>3</span><div><strong>完整句持续进入 TTS</strong><p>口播稿形成完整句后立即送入同一个 Qwen WebSocket 任务；PCM 边生成边播放，不等待整篇口播稿或完整音频。</p></div></div>
            </div>
            <div className="rule-summary"><Cpu size={18} /><div><strong>章节边界只服务于超长文档稳定性</strong><span>它不恢复固定小分段；同一处理单元保留完整上下文，章节之间只携带上一单元的衔接结尾。</span></div></div>
          </section>

          <section className="settings-section oralization-rules-section">
            <div className="oralization-rules-heading"><div><SectionTitle title="纯口语化规则" /><p>把要处理的内容类型逐项拆开：每条只说明内容和处理。这些是所有人物共用的硬格式转换规则，不涉及人物语气、篇幅或随机度。</p></div><button className="secondary" type="button" onClick={addOralizationRule}><Plus size={16} /> 添加规则</button></div>
            <div className="oralization-rule-list">
              {config.oralization.rules.map((rule, index) => <article className={`oralization-rule-card ${rule.id === "basics" ? "is-basic" : ""} ${editingOralizationRuleId === rule.id ? "editing" : ""}`} key={rule.id}>
                <header><span>{rule.id === "basics" ? "基本规则" : `规则 ${String(index).padStart(2, "0")}`}</span><div>{editingOralizationRuleId === rule.id ? <button className="text-button" type="button" onClick={() => setEditingOralizationRuleId(null)}>完成</button> : <button className="text-button" type="button" onClick={() => setEditingOralizationRuleId(rule.id)}>编辑</button>}<button className="text-button danger" type="button" onClick={() => removeOralizationRule(rule.id)}><Trash size={15} /> 删除</button></div></header>
                {editingOralizationRuleId === rule.id ? <div className="oralization-rule-fields">
                  <Field label="内容" value={rule.subject} onChange={(value) => updateOralizationRule(rule.id, "subject", value)} />
                  <TextArea label="处理" value={rule.handling} maxLength={800} onChange={(value) => updateOralizationRule(rule.id, "handling", value)} />
                </div> : <div className="oralization-rule-view"><div><span>内容</span><strong>{rule.subject}</strong></div><div><span>处理</span><p>{rule.handling}</p></div></div>}
              </article>)}
            </div>
          </section>

          <section className="settings-section unified-document-section">
            <div className="unified-document-heading"><div><SectionTitle title="统一口语化文档" /><p>这是实际发送给口语化 LLM 的全局执行文档，由上方规则实时生成。请在对应规则中编辑内容。</p></div><span className="sync-state">实时同步</span></div>
            <pre className="unified-document-preview">{config.oralization.prompt}</pre>
          </section>
        </div>}

        {activePage === "personalization" && <div className="page-content persona-page">
          <section className={mobilePersonaView === "list" ? "persona-mobile-directory active" : "persona-mobile-directory"} aria-labelledby="persona-directory-title">
            <div className="persona-directory-heading">
              <div><span>PERSONAS</span><h2 id="persona-directory-title">讲述人物</h2><p>选择要编辑的人物。第一位为默认人物；调整顺序后保存生效。</p></div>
              <div className="persona-directory-actions">
                <button type="button" className="secondary" onClick={togglePersonaOrder} disabled={config.personas.length < 2}>{reorderingPersonas ? "完成排序" : "调整顺序"}</button>
                <button type="button" className="secondary" onClick={addPersona}><Plus size={16} weight="bold" /> 添加人物</button>
              </div>
            </div>
            <label className="persona-search">
              <span>搜索人物、ID 或标签</span>
              <input disabled={reorderingPersonas} value={personaSearch} onChange={(event) => setPersonaSearch(event.target.value)} placeholder="输入名称、ID 或标签" />
            </label>
            {reorderingPersonas && <p className="persona-order-hint">拖动人物右侧的把手调整顺序。</p>}
            <PersonaOrderList items={filteredPersonas} enabled={reorderingPersonas} className="persona-directory-list" onOrder={orderPersonas}>
              {(item, index) => <button key={item.id} type="button" className={item.id === persona.id ? "persona-directory-item active" : "persona-directory-item"} aria-current={item.id === persona.id ? "page" : undefined} onClick={() => selectPersona(item.id)}>
                <span className="persona-directory-avatar">{item.avatar ? <img src={item.avatar} alt="" /> : item.name.trim().slice(0, 1) || "人"}</span>
                <span className="persona-directory-copy">
                  <span className="persona-directory-name"><strong>{item.name || "未命名人物"}</strong><span className="persona-directory-badges">{index === 0 && !normalizedPersonaSearch && <span className="persona-default-badge"><Star size={11} weight="fill" /> 默认</span>}{item.id === persona.id && <span className="persona-editing-badge">正在编辑</span>}</span></span>
                  <small>{item.id}</small>
                  <span className="persona-directory-tags">{item.tags?.length ? item.tags.map((tag) => <span key={tag}>{tag}</span>) : <span>暂无标签</span>}</span>
                </span>
                <span className="persona-directory-index">{index + 1}</span>
              </button>}
            </PersonaOrderList>
            {filteredPersonas.length === 0 && <p className="persona-directory-empty">没有找到匹配的人物。</p>}
            <div className="persona-directory-save"><button type="button" className="primary" disabled={loading} onClick={async () => {
              if (await save()) setReorderingPersonas(false);
            }}><FloppyDisk size={17} /> 保存配置</button></div>
          </section>

          <div className={mobilePersonaView === "detail" ? "persona-mobile-editor active" : "persona-mobile-editor"}>
          <div className="persona-mobile-back"><button type="button" onClick={() => { setPersonaActionsOpen(false); setMobilePersonaView("list"); window.scrollTo({ top: 0, behavior: "smooth" }); }}>← 人物列表</button><span>{config.personas.findIndex((item) => item.id === persona.id) + 1} / {config.personas.length}</span></div>
          <section className="persona-switcher persona-summary">
            <div className="persona-avatar">{persona.avatar ? <img src={persona.avatar} alt={`${persona.name}头像`} /> : <UserFocus size={22} weight="duotone" />}</div>
            <div><small>正在编辑的人物</small><strong>{persona.name}</strong><span>{persona.id === config.activePersonaId ? "默认兜底人物 · " : ""}{persona.tags?.length ? persona.tags.join(" · ") : "尚未分配自动选择标签"}</span></div>
            <span className="persona-count">人物 {config.personas.findIndex((item) => item.id === persona.id) + 1} / {config.personas.length}</span>
          </section>

          <section className="settings-section">
          <SectionTitle number="01" title="人物信息" />
          <div className="persona-avatar-editor"><label className="secondary">上传头像<input type="file" accept="image/png,image/jpeg,image/webp" onChange={(event) => { void uploadAvatar(event.target.files?.[0]); event.target.value = ""; }} /></label>{persona.avatar && <button className="danger-ghost" onClick={() => updatePersona((next) => { next.avatar = ""; })}>移除头像</button>}<span className="hint">居中裁剪为方形，保存配置后用于播放列表。</span></div>
          <div className="persona-name-row">
            <Field label="人物 ID（API voice）" value={persona.id} placeholder="例如 knowledge_podcast" onChange={updatePersonaId} />
            <Field label="人物名称" value={persona.name} onChange={(value) => updatePersona((next) => { next.name = value; })} />
            <div className="persona-tags-field"><label htmlFor={`persona-tags-${persona.id}`}>自动选择标签</label><div className="persona-tags">{(persona.tags ?? []).map((tag) => <span className="persona-tag" key={tag}>{tag}<button type="button" title={`删除标签 ${tag}`} aria-label={`删除标签 ${tag}`} onClick={() => updatePersona((next) => { next.tags = next.tags.filter((value) => value !== tag); })}><X size={10} weight="bold" /></button></span>)}<input id={`persona-tags-${persona.id}`} value={tagDraft} placeholder="输入标签，回车添加" maxLength={40} onChange={(event) => setTagDraft(event.target.value)} onKeyDown={(event) => { if (event.key === "Enter") { event.preventDefault(); addTag(); } }} /><button type="button" className="persona-tag-add" onClick={addTag}><Plus size={13} /> 添加</button></div></div>
          </div>
          <p className="persona-id-note">人物 ID 即 `/v1/audio/speech` 的 `voice`。使用英文开头，可包含英文、数字、连字符和下划线；修改后原 ID 将失效。</p>

          </section>

          <section className="settings-section">
          <SectionTitle number="02" title="LLM 口语化设置" />
          <div className="persona-llm-grid">
            <section className="llm-setting-block">
              <Subheading number="2.1" title="发散度" subtitle="控制改写时的表达多样性" />
              <div className="ratio-heading"><div><strong>Temperature</strong><span>数值越高，表达方式越多样</span></div><output>{(persona.language.temperature ?? 0.3).toFixed(2)}</output></div>
              <div className="temperature-presets">{[0.2, 0.4, 0.6, 0.8, 1].map((temperature) => <button key={temperature} className={(persona.language.temperature ?? 0.3) === temperature ? "active" : ""} onClick={() => updatePersona((next) => { next.language.temperature = temperature; })}>{temperature.toFixed(1)}</button>)}</div>
              <Range label="精细调整" value={persona.language.temperature ?? 0.3} min={0} max={1} step={0.05} onChange={(value) => updatePersona((next) => { next.language.temperature = value; })} />
              <p className="prompt-guide"><strong>发散度说明</strong>数值越低，措辞和结构越稳定；数值越高，表达方式越多样。它不决定篇幅，也不代表偏离主题。</p>
            </section>
            <section className="llm-setting-block">
              <Subheading number="2.2" title="口播压缩率" subtitle="控制此人格默认的口播篇幅" />
              <div className="ratio-heading"><div><strong>默认压缩率</strong><span>此人物的原文字数 × 比例</span></div><output>{(persona.language.targetRatio ?? 0.7).toFixed(2)}c</output></div>
              <div className="ratio-presets">{[0.3, 0.5, 0.7, 0.85, 1, 1.2].map((ratio) => <button key={ratio} className={(persona.language.targetRatio ?? 0.7) === ratio ? "active" : ""} onClick={() => updatePersona((next) => { next.language.targetRatio = ratio; })}>{ratio.toFixed(2)}</button>)}</div>
              <Range label="精细调整" value={persona.language.targetRatio ?? 0.7} min={0.3} max={1.2} step={0.05} suffix="c" onChange={(value) => updatePersona((next) => { next.language.targetRatio = value; })} />
              <RequestOverrideNotice parameter="压缩率" requestField="oralization_ratio" />
            </section>
            <section className="llm-setting-block">
              <Subheading number="2.3" title="语言风格" subtitle="作用于口播稿生成" />
              <TextArea label="语言风格提示词" value={persona.language?.prompt ?? ""} maxLength={4000} onChange={(value) => updatePersona((next) => { next.language.prompt = value; })} />
              <p className="prompt-guide"><strong>如何填写</strong>描述人物身份、措辞习惯、句式特点、解释复杂概念的方式，以及需要避免的表达。</p>
              <p className="prompt-example">例如：像一位知识型播客主持人，用自然清晰的口语讲解；复杂概念先给出直观解释，再补充细节，避免空洞开场和重复总结。</p>
            </section>
            <section className="llm-setting-block">
              <Subheading number="2.4" title="富语言标签" subtitle="指导 LLM 在口播稿中自然加入可识别标签" />
              <TextArea label="标签使用提示" value={persona.language?.richLanguageTags ?? ""} maxLength={1600} onChange={(value) => updatePersona((next) => { next.language.richLanguageTags = value; })} />
              <p className="prompt-guide"><strong>为什么需要它</strong>阿里云 Qwen Audio TTS 支持在待合成文本中嵌入情感与富语言标签，用于表现情绪、停顿或笑声等效果；这里决定 LLM 如何为该人格自然生成这些标签。</p>
              <p className="prompt-example">例如：只在自然的轻松语境加入轻微笑意；重点概念前可有短暂停顿；不连续堆叠标签，不让标签遮蔽正文。</p>
            </section>
          </div>
          </section>

          <section className="settings-section">
          <SectionTitle number="03" title="TTS 表现设置" />
          <div className="persona-tts-grid">
            <div className="panel-block">
              <Subheading number="3.1" title="表达与情绪" subtitle="统一输出为 TTS instructions" />
              <TextArea label="表演提示词（instructions）" value={persona.performance?.instructions ?? legacyPerformanceInstructions(persona)} maxLength={1600} onChange={(value) => updatePersona((next) => { next.performance.instructions = value; })} />
              <p className="prompt-guide"><strong>阿里云 TTS 参数</strong>这段内容会作为阿里云 Qwen Audio TTS 的 `instructions` 传入，用于控制情绪、语气、角色感、节奏、停顿和重点表达；默认留空，不自动添加提示词；单次请求可在其后补充要求。</p>
              <p className="prompt-example">例如：整体温暖、自然、克制，像专业而友好的播客讲述者；重点内容稍微加强语气，段落之间保留自然停顿。</p>
            </div>
            <div className="panel-block divided">
              <Subheading number="3.2" title="输出调整" subtitle="Qwen Audio 3 原生参数" />
              <Range label="语速" value={persona.voice.speed} min={0.5} max={2} step={0.05} suffix="×" onChange={(value) => updatePersona((next) => { next.voice.speed = value; })} />
              <Range label="音调" value={persona.voice.pitch} min={0.5} max={2} step={0.05} suffix="×" onChange={(value) => updatePersona((next) => { next.voice.pitch = value; })} />
              <Range label="音量" value={persona.voice.volume} min={0} max={100} step={1} onChange={(value) => updatePersona((next) => { next.voice.volume = value; })} />
              <RequestOverrideNotice parameter="语速" requestField="speed" />
              <p className="prompt-guide"><strong>固定人格参数</strong>音调和音量始终读取当前人格配置，不支持单次请求覆盖。</p>
            </div>
          </div>
          </section>

          <section className="settings-section">
          <SectionTitle number="04" title="声音复刻" />
          <div className="voice-section-intro">
            <div><strong>模板声音与复刻结果一一对应</strong><span>每一组都保留自己的模板录音、Flash / Plus 复刻结果和试听文案。</span></div>
            <span>{persona.voice.identities.length} 组声音</span>
          </div>
          <input ref={masterRef} hidden type="file" accept="audio/wav,audio/x-wav,audio/mpeg,audio/mp4" onChange={(event) => void uploadMaster(event)} />
          <div className="voice-identity-list">
            {persona.voice.identities.map((identity, index) => <VoiceIdentityCard
              key={identity.id}
              personaId={persona.id}
              identity={identity}
              index={index}
              active={persona.voice.activeIdentityId === identity.id}
              canDelete={persona.voice.identities.length > 1}
              enabledModels={config.provider.enabledModels}
              cloningTarget={cloningTarget}
              previewTarget={voicePreviewTarget}
              previewUrls={voicePreviewUrls}
              onNameChange={(value) => updatePersona((next) => { const item = next.voice.identities.find((entry) => entry.id === identity.id); if (item) item.name = value; })}
              onNormalizationChange={(value) => updatePersona((next) => { const item = next.voice.identities.find((entry) => entry.id === identity.id); if (item) item.enableVolumeNormalization = value; })}
              onUse={() => updatePersona((next) => { next.voice.activeIdentityId = identity.id; })}
              onUpload={() => { setUploadIdentityId(identity.id); window.setTimeout(() => masterRef.current?.click(), 0); }}
              onDelete={() => removeVoiceIdentity(identity.id)}
              onClone={(model) => void cloneVoice(identity.id, model)}
              onPreview={(model) => void previewClonedVoice(identity, model)}
              onRandomPrompt={() => randomizeVoicePrompt(identity.id)}
            />)}
          </div>
          <button className="add-voice-card" type="button" onClick={addVoiceIdentity}><Plus size={17} weight="bold" /><span><strong>添加其他声音</strong><small>再上传一份模板，并创建与它对应的复刻音色</small></span></button>
          </section>
          </div>
        </div>}

        {activePage === "delivery" && <div className="page-content delivery-page">
          <div className="bottom-grid">
          <section className="settings-section compact">
            <SectionTitle number="01" title="实时播放协议" />
            <div className="delivery-route-note realtime-route"><Waveform size={18} weight="duotone" /><div><strong>终端调用 · /v1/audio/speech/ws</strong><span>macOS、iOS 与 Obsidian 均通过共享终端协议发起 WebSocket 请求；服务持续推送 PCM 帧，客户端收到第一帧即可播放。</span></div></div>
            <div className="protocol-value"><strong>PCM</strong><span>Int16 LE · 单声道 · 连续音频帧</span></div>
            <Select label="PCM 采样率" value={String(config.output.realtimeSampleRate)} onChange={(value) => updateConfig((next) => { next.output.realtimeSampleRate = Number(value) as NarrasonConfig["output"]["realtimeSampleRate"]; })} options={[["8000", "8 kHz"], ["16000", "16 kHz"], ["22050", "22.05 kHz"], ["24000", "24 kHz"], ["44100", "44.1 kHz"], ["48000", "48 kHz"]]} />
            <p className="hint">这是实时播放的固定主路径，不读取下方的文件格式默认值，也不等待整段音频完成。</p>
          </section>
          <section className="settings-section compact">
            <SectionTitle number="02" title="完整音频输出（兼容）" />
            <div className="delivery-route-note"><Headphones size={18} weight="duotone" /><div><strong>HTTP 调用 · POST /v1/audio/speech</strong><span>供外部 OpenAI 兼容客户端获取完整音频文件。请求传入 <code>response_format</code> 时优先；未传入时使用这里的默认格式。</span></div></div>
            <Label>默认文件格式</Label>
            <div className="format-row">{(["mp3", "wav", "opus", "pcm"] as AudioFormat[]).map((format) => <Radio key={format} label={format.toUpperCase()} checked={config.output.format === format} onChange={() => updateConfig((next) => { next.output.format = format; })} />)}</div>
            <div className={config.output.format === "opus" ? "form-grid two compact-fields" : "form-grid compact-fields"}>
              <Select label="文件采样率" value={String(config.output.fileSampleRate)} onChange={(value) => updateConfig((next) => { next.output.fileSampleRate = Number(value) as NarrasonConfig["output"]["fileSampleRate"]; })} options={[["8000", "8 kHz"], ["16000", "16 kHz"], ["22050", "22.05 kHz"], ["24000", "24 kHz"], ["44100", "44.1 kHz"], ["48000", "48 kHz"]]} />
              {config.output.format === "opus" && <Select label="Opus 码率" value={String(config.output.bitRateKbps)} onChange={(value) => updateConfig((next) => { next.output.bitRateKbps = Number(value); })} options={[["16", "16 kbps"], ["24", "24 kbps"], ["32", "32 kbps · 推荐"], ["48", "48 kbps"], ["64", "64 kbps"], ["96", "96 kbps"], ["128", "128 kbps"], ["192", "192 kbps"], ["256", "256 kbps"]]} />}
            </div>
            <p className="hint">适用于完整文件下载、保存或导出；不会改变 macOS、iOS、Obsidian 的实时 PCM 播放。</p>
          </section>
          </div>
          <section className="settings-section synthesis-summary">
            <div className="synthesis-icon"><Stack size={24} weight="duotone" /></div>
            <div><strong>连续流式合成</strong><p>全文或章节先由 LLM 流式改写；完整口播句持续提交到同一个千问 WebSocket 任务，实时终端始终接收 PCM，不拆分、拼接或本地转码。</p></div>
            <div className="form-grid delivery-limits">
              <NumberField label="最大输入字符" value={config.chunking.maxInputChars} min={1000} max={200000} onChange={(value) => updateConfig((next) => { next.chunking.maxInputChars = value; })} />
            </div>
          </section>
          <section className="settings-section utility-section">
            <div><SectionTitle number="03" title="服务与配置" /><p>监听设置在重启后生效；导出的配置不包含 API Key。</p></div>
            <div className="form-grid service-fields">
              <Field label="监听地址" value={config.server.host} onChange={(value) => updateConfig((next) => { next.server.host = value; })} />
              <NumberField label="服务端口" value={config.server.port} min={1} max={65535} onChange={(value) => updateConfig((next) => { next.server.port = value; })} />
              <NumberField label="全服务最大并发朗读" value={config.server.maxConcurrent} min={1} max={16} onChange={(value) => updateConfig((next) => { next.server.maxConcurrent = value; })} />
              <NumberField label="单终端最大等待队列" value={config.server.maxQueue} min={0} max={32} onChange={(value) => updateConfig((next) => { next.server.maxQueue = value; })} />
            </div>
            <div className="manage-actions">
              <button className="secondary" onClick={() => void exportConfig()}><DownloadSimple size={17} /> 导出</button>
              <input hidden ref={importRef} type="file" accept="application/json" onChange={(event) => void importConfig(event)} />
              <button className="secondary" onClick={() => importRef.current?.click()}><UploadSimple size={17} /> 导入</button>
            </div>
          </section>
        </div>}

        {activePage === "logs" && <RunLogPage
          payload={runLogs}
          loading={logsLoading}
          status={logStatus}
          selectedLogId={selectedLogId}
          onStatusChange={(value) => { setLogStatus(value); setSelectedLogId(null); }}
          onSelect={setSelectedLogId}
        />}
      </main>

      {notice && <div className={`toast ${notice.kind}`}>{notice.kind === "success" ? <CheckCircle size={20} weight="fill" /> : <XCircle size={20} weight="fill" />}{notice.text}<button onClick={() => setNotice(null)}><X size={14} /></button></div>}
      {previewOpen && <PreviewDrawer url={previewUrl} loading={previewing} onClose={() => setPreviewOpen(false)} persona={persona} />}
    </div>
  );
}

function RunLogPage({ payload, loading, status, selectedLogId, onStatusChange, onSelect }: { payload: RunLogPayload | null; loading: boolean; status: "all" | RunLogStatus; selectedLogId: string | null; onStatusChange: (value: "all" | RunLogStatus) => void; onSelect: (id: string | null) => void }) {
  const records = payload?.records.filter((record) => status === "all" || record.status === status) ?? [];
  const selected = records.find((record) => record.id === selectedLogId) ?? null;
  const summary = payload?.summary;
  return <div className="page-content run-log-page">
    <section className="settings-section log-overview">
      <div className="log-overview-heading"><div><SectionTitle number="01" title="服务总览" /><p>一个请求一条可追溯记录。原文和口播全文不会落盘，只保存不可逆指纹、字符统计和运行元数据。</p></div><span className="retention-note">保留 {payload?.retention.retentionDays ?? 180} 天 / 最近 {payload?.retention.maxEntries?.toLocaleString() ?? "5,000"} 条</span></div>
      <div className="log-metrics">
        <LogMetric label="记录请求" value={summary?.total.toLocaleString() ?? "—"} detail={summary ? `${summary.active} 条进行中` : "正在读取"} />
        <LogMetric label="成功率" value={summary ? `${summary.successRate.toFixed(1)}%` : "—"} detail={summary ? `${summary.succeeded} 成功 · ${summary.failed + summary.cancelled} 未完成` : ""} tone="success" />
        <LogMetric label="累计输入 / 口播" value={summary ? `${compactNumber(summary.inputChars)} / ${compactNumber(summary.oralizedChars)}` : "—"} detail="字符数" />
        <LogMetric label="口语化 LLM Token" value={summary?.tokenUsageRuns ? compactNumber(summary.totalTokens) : "—"} detail={summary?.tokenUsageRuns ? `${compactNumber(summary.promptTokens)} 输入 · ${compactNumber(summary.completionTokens)} 输出` : "等待上游返回 usage"} />
        <LogMetric label="平均总耗时" value={summary ? formatMilliseconds(summary.averageTotalMs) : "—"} detail={summary ? `已输出 ${formatBytes(summary.audioBytes)}` : ""} />
      </div>
      {summary && summary.byUpstream.length > 0 && <div className="source-breakdown"><span>已完成接入点</span>{summary.byUpstream.map((item) => <span className="source-chip" key={item.route} title={`${item.succeeded} 条已完成 · 平均 ${formatMilliseconds(item.averageTotalMs)}`}>{item.accessPoint}<b>{item.count}</b><small>{item.succeeded} 完成 · {formatBytes(item.audioBytes)} · {item.totalTokens ? `${compactNumber(item.totalTokens)} Token` : "Token 待返回"}</small></span>)}</div>}
      {summary && summary.bySource.length > 0 && <div className="source-breakdown"><span>请求来源</span>{summary.bySource.map((item) => <span className="source-chip" key={item.source}>{item.source}<b>{item.count}</b></span>)}</div>}
    </section>

    <section className="settings-section log-list-section">
      <div className="log-list-header"><div><SectionTitle number="02" title="请求明细" /><p>选择一条记录可查看阶段时间线、实际路由和完整参数快照。</p></div><div className="log-filters" role="group" aria-label="请求状态筛选">{(["all", "succeeded", "failed", "cancelled", "running"] as const).map((item) => <button key={item} type="button" className={status === item ? "active" : ""} onClick={() => onStatusChange(item)}>{logStatusLabel(item)}</button>)}</div></div>
      {loading && !payload ? <div className="log-empty">正在读取运行记录…</div> : records.length === 0 ? <div className="log-empty"><ListBullets size={24} weight="duotone" /><strong>还没有符合条件的请求</strong><span>新的 HTTP、WebSocket 和各终端调用会自动出现在这里。</span></div> : <div className="run-log-list">
        {records.map((record) => <button key={record.id} type="button" className={selected?.id === record.id ? "run-log-row selected" : "run-log-row"} onClick={() => onSelect(selected?.id === record.id ? null : record.id)}>
          <div className="log-time"><strong>{formatLogTime(record.requestedAt)}</strong><span>{formatLogDate(record.requestedAt)}</span></div>
          <div className="log-source"><strong>{record.terminalId}</strong><span>{record.source} · {record.protocol}</span></div>
          <div className="log-route"><strong>{record.result?.upstream.accessPoint ?? "待确定"}</strong><span>{record.result ? record.result.providerModel.replace("qwen-audio-3.0-tts-", "") : "尚未完成"}</span></div>
          <div className="log-request"><strong>{record.request.personaName} · {record.request.model.replace("narrason-", "")}</strong><span>{record.request.speed.toFixed(1)}x · {record.request.oralizationRatio.toFixed(1)}c · {record.request.format.toUpperCase()}</span></div>
          <div className="log-volume"><strong>{record.result ? `${compactNumber(record.result.textStats.inputChars)} → ${compactNumber(record.result.textStats.oralizedChars)}` : `${compactNumber(record.request.inputChars)} 字`}</strong><span>{record.result ? `${record.result.metrics.actualCompressionRatio.toFixed(2)}c · ${record.result.segments} 段 · ${formatBytes(record.result.audioBytes)}` : "等待结果"}</span></div>
          <div className="log-result"><span className={`log-status ${record.status}`}>{logStatusLabel(record.status)}</span><small>{record.result ? formatMilliseconds(record.result.timings.totalMs) : record.error?.code ?? "处理中"}</small></div>
        </button>)}
      </div>}
    </section>

    {selected && <section className="settings-section log-detail">
      <div className="log-detail-heading"><div><SectionTitle number="03" title="本次运行详情" /><p>{selected.endpoint} · {selected.transport.toUpperCase()} · 请求 ID {selected.id}</p></div><span className={`log-status ${selected.status}`}>{logStatusLabel(selected.status)}</span></div>
      <div className="log-detail-grid">
        <LogDetail label="终端" value={`${selected.terminalId} · ${selected.source}`} />
        <LogDetail label="人格与声音" value={`${selected.request.personaName} (${selected.request.personaId}) · ${selected.request.voiceIdentityName || "未配置"}`} />
        <LogDetail label="请求参数" value={`${selected.request.model} · ${selected.request.format.toUpperCase()} ${selected.request.sampleRate} Hz · ${selected.request.speed.toFixed(1)}x${selected.request.speedSource === "request" ? "（本次覆盖）" : ""} · ${selected.request.oralizationRatio.toFixed(1)}c`} />
        <LogDetail label="语言模型" value={`${selected.service.languageModel || "未配置"} · ${selected.service.thinkingEnabled ? "启用推理" : "非推理"} · ${selected.service.billingMode}`} />
        {selected.result && <LogDetail label="实际接入点" value={`${selected.result.upstream.accessPoint} · ${selected.result.providerModel}${selected.result.fallbackReason === "token-plan-quota" ? " · 套餐额度用尽后回退" : selected.result.fallbackReason === "token-plan-unpurchased" ? " · Token Plan 无模型权限后回退" : ""}`} />}
        {selected.result && <LogDetail label="口语化 LLM Token" value={selected.result.tokenUsage ? `${selected.result.tokenUsage.totalTokens.toLocaleString()} 总计 · ${selected.result.tokenUsage.promptTokens.toLocaleString()} 输入 · ${selected.result.tokenUsage.completionTokens.toLocaleString()} 输出${selected.result.tokenUsage.cachedInputTokens !== undefined ? ` · ${selected.result.tokenUsage.cachedInputTokens.toLocaleString()} 缓存命中` : ""}` : "上游未返回 usage"} />}
        {selected.result && <LogDetail endpoint label="文字接入点" value={selected.result.upstream.textEndpoint} />}
        {selected.result && <LogDetail endpoint label={`语音接入点 · ${selected.result.upstream.speechTransport === "websocket" ? "实时语音 WebSocket" : "SpeechSynthesizer"}`} value={selected.result.upstream.speechEndpoint} />}
        <LogDetail label="输入指纹" value={selected.request.inputSha256 ? `${selected.request.inputSha256.slice(0, 16)}…（SHA-256，不含原文）` : "流式会话不保存内容指纹"} />
        <LogDetail label="请求附加 instructions" value={`${selected.request.instructionsChars} 个字符`} />
      </div>
      <div className="log-timeline"><span>阶段时间线</span><div>{selected.stages.filter((stage) => stage.stage !== "queued" && stage.stage !== "preparing").map((stage, index) => <div className="timeline-step" key={`${stage.stage}-${stage.at}`}><i>{index + 1}</i><strong>{stageLabel(stage.stage)}</strong><small>{formatMilliseconds(stage.elapsedMs)}{stage.total ? ` · ${stage.current}/${stage.total}` : ""}</small></div>)}</div></div>
      {selected.result ? <div className="log-track-rows">
        <LogTrackRow kind="text" title="文字" subtitle="语言模型改写" items={[
          ["首字", selected.result.metrics.textFirstTokenMs === null ? "未提供" : formatMilliseconds(selected.result.metrics.textFirstTokenMs)],
          ["整体", formatMilliseconds(selected.result.metrics.textTotalMs)],
          ["效率", `${Math.round(selected.result.metrics.textCharsPerSecond).toLocaleString()} 字/s`],
          ["压缩", `${selected.result.metrics.actualCompressionRatio.toFixed(2)}c · ${selected.result.textStats.inputChars} → ${selected.result.textStats.oralizedChars}`],
        ]} />
        <LogTrackRow kind="voice" title="语音" subtitle="TTS 合成与音频" items={[
          ["首音 TTFA", formatMilliseconds(selected.result.metrics.voiceFirstAudioMs)],
          ["整体", formatMilliseconds(selected.result.metrics.voiceTotalMs)],
          ["效率 RTF", formatRtf(selected.result.metrics.rtf)],
          ["音频时长", selected.result.metrics.audioDurationMs > 0 ? formatMilliseconds(selected.result.metrics.audioDurationMs) : "当前格式不可直接估算"],
        ]} />
      </div> : selected.error && <div className="log-error"><strong>{selected.error.code}</strong><span>{selected.error.message}</span></div>}
    </section>}
  </div>;
}

function LogMetric({ label, value, detail, tone = "" }: { label: string; value: string; detail: string; tone?: "" | "success" }) { return <div className={`log-metric ${tone}`}><span>{label}</span><strong>{value}</strong><small>{detail}</small></div>; }
function LogDetail({ label, value, endpoint = false }: { label: string; value: string; endpoint?: boolean }) { return <div className={`log-detail-item${endpoint ? " endpoint" : ""}`}><span>{label}</span><strong title={value}>{value}</strong></div>; }
function LogTrackRow({ kind, title, subtitle, items }: { kind: "text" | "voice"; title: string; subtitle: string; items: Array<[string, string]> }) { return <div className={`log-track-row ${kind}`}><div className="log-track-label"><strong>{title}</strong><small>{subtitle}</small></div><div className="log-track-metrics">{items.map(([label, value]) => <div className="log-track-metric" key={label}><span>{label}</span><strong title={value}>{value}</strong></div>)}</div></div>; }
function logStatusLabel(status: "all" | RunLogStatus) { return ({ all: "全部", queued: "排队中", running: "运行中", succeeded: "已完成", failed: "失败", cancelled: "已取消" })[status]; }
function stageLabel(stage: string) { return ({ queued: "进入队列", preparing: "准备", oralizing: "口语化改写", synthesizing: "提交语音合成", downloading: "接收音频", merging: "整理输出" })[stage] ?? stage; }
function formatMilliseconds(value: number) { return value >= 1_000 ? `${(value / 1_000).toFixed(value >= 10_000 ? 0 : 1)} s` : `${value} ms`; }
function formatRtf(value: number | null) { return value === null ? "暂不可用" : value.toFixed(2); }
function formatBytes(value: number) { return value >= 1_048_576 ? `${(value / 1_048_576).toFixed(1)} MB` : value >= 1_024 ? `${Math.round(value / 1_024)} KB` : `${value} B`; }
function compactNumber(value: number) { return value >= 10_000 ? `${(value / 10_000).toFixed(1)} 万` : value.toLocaleString(); }
function formatLogDate(value: string) { return new Date(value).toLocaleDateString("zh-CN", { month: "2-digit", day: "2-digit" }); }
function formatLogTime(value: string) { return new Date(value).toLocaleTimeString("zh-CN", { hour: "2-digit", minute: "2-digit", second: "2-digit", hour12: false }); }
function normalizeRunLogPayload(payload: RunLogPayload): RunLogPayload {
  return {
    ...payload,
    summary: {
      ...payload.summary,
      tokenUsageRuns: payload.summary.tokenUsageRuns ?? 0,
      promptTokens: payload.summary.promptTokens ?? 0,
      completionTokens: payload.summary.completionTokens ?? 0,
      totalTokens: payload.summary.totalTokens ?? 0,
      byUpstream: payload.summary.byUpstream ?? [],
    },
    records: payload.records.map((record) => {
      if (!record.result) return record;
      const metrics = record.result.metrics as NonNullable<RunLog["result"]>["metrics"] & { ttfaMs?: number };
      const upstream = record.result.upstream ?? legacyUpstream(record.result.providerRoute);
      if (metrics.textFirstTokenMs !== undefined && metrics.voiceFirstAudioMs !== undefined) return { ...record, result: { ...record.result, upstream } };
      const oldMetrics = metrics as typeof metrics & { ttfaMs?: number };
      const inputChars = record.result.textStats.inputChars;
      const oralizedChars = record.result.textStats.oralizedChars;
      return { ...record, result: { ...record.result, upstream, metrics: {
        actualCompressionRatio: inputChars > 0 ? oralizedChars / inputChars : 0,
        textFirstTokenMs: null,
        textTotalMs: record.result.timings.oralizeMs,
        textCharsPerSecond: record.result.timings.oralizeMs > 0 ? oralizedChars / (record.result.timings.oralizeMs / 1_000) : 0,
        voiceFirstAudioMs: oldMetrics.ttfaMs ?? record.result.timings.ttsMs + record.result.timings.downloadMs,
        voiceTotalMs: record.result.timings.ttsMs,
        audioDurationMs: metrics.audioDurationMs ?? 0,
        rtf: metrics.rtf ?? null,
      } } };
    }),
  };
}

function legacyUpstream(route: "payg" | "token-plan"): NonNullable<RunLog["result"]>["upstream"] {
  const tokenPlan = route === "token-plan";
  return {
    accessPoint: tokenPlan ? "Token Plan" : "按量付费",
    textEndpoint: tokenPlan ? "https://token-plan.cn-beijing.maas.aliyuncs.com/compatible-mode/v1/responses" : "https://dashscope.aliyuncs.com/compatible-mode/v1/responses",
    speechEndpoint: tokenPlan ? "wss://token-plan.cn-beijing.maas.aliyuncs.com/api-ws/v1/inference" : "wss://dashscope.aliyuncs.com/api-ws/v1/inference",
    speechTransport: "websocket",
  };
}

function Brand() {
  return <div className="brand"><img src="/assets/narrason-mark.png" alt="Narrason" /><div><strong>Narrason</strong><span>AI Narrator with Personality</span></div></div>;
}

function SectionTitle({ number, title }: { number?: string; title: string }) { return <div className="section-title">{number && <span>{number}</span>}<h2>{title}</h2></div>; }
function Subheading({ number, title, subtitle }: { number: string; title: string; subtitle: string }) { return <div className="subheading"><strong><span>{number}</span>{title}</strong><small>{subtitle}</small></div>; }
function RequestOverrideNotice({ parameter, requestField }: { parameter: string; requestField: string }) { return <div className="request-override-notice"><SlidersHorizontal size={17} weight="fill" /><div><strong>支持单次临时调整</strong><span>客户端请求传入 `{requestField}` 时覆盖本次{parameter}，不会改写人格保存值。</span></div></div>; }
function Label({ children }: { children: ReactNode }) { return <label className="label">{children}</label>; }

function Field({ label, value, onChange, placeholder, type = "text", disabled, autoFocus, onEnter }: { label: string; value: string; onChange: (value: string) => void; placeholder?: string; type?: string; disabled?: boolean; autoFocus?: boolean; onEnter?: () => void }) {
  return <label className="field"><span>{label}</span><input autoFocus={autoFocus} disabled={disabled} type={type} value={value} placeholder={placeholder} onChange={(event) => onChange(event.target.value)} onKeyDown={(event) => { if (event.key === "Enter") onEnter?.(); }} /></label>;
}

function ProviderAccessCard({ title, subtitle, apiKeyLabel, apiKey, apiKeyPlaceholder, onApiKeyChange, endpoints }: { title: string; subtitle: string; apiKeyLabel: string; apiKey: string; apiKeyPlaceholder: string; onApiKeyChange: (value: string) => void; endpoints: { text: string; speech: string; clone: string; websocket: string } }) {
  return <div className="provider-access-card">
    <header><strong>{title}</strong><span>{subtitle}</span></header>
    <Field label={apiKeyLabel} type="password" value={apiKey} placeholder={apiKeyPlaceholder} onChange={onApiKeyChange} />
    <div className="endpoint-grid">
      <Field label="文本接入点 · Responses API" value={endpoints.text} disabled onChange={() => {}} />
      <Field label="语音接入点 · SpeechSynthesizer" value={endpoints.speech} disabled onChange={() => {}} />
      <Field label="声音复刻接入点 · Customization" value={endpoints.clone} disabled onChange={() => {}} />
      <Field label="WebSocket 接入点 · 实时语音合成" value={endpoints.websocket} disabled onChange={() => {}} />
    </div>
  </div>;
}

function NumberField({ label, value, min, max, onChange }: { label: string; value: number; min: number; max: number; onChange: (value: number) => void }) {
  return <label className="field"><span>{label}</span><input type="number" value={value} min={min} max={max} onChange={(event) => onChange(Number(event.target.value))} /></label>;
}

function legacyPerformanceInstructions(persona: Persona): string {
  const legacyInstruction = (persona.performance as Persona["performance"] & { instruction?: unknown }).instruction;
  return typeof legacyInstruction === "string" ? legacyInstruction : "";
}

function TextArea({ label, value, maxLength, onChange, disabled = false }: { label: string; value: string; maxLength: number; onChange: (value: string) => void; disabled?: boolean }) {
  const safeValue = value ?? "";
  return <label className="field textarea"><span>{label}</span><textarea disabled={disabled} value={safeValue} maxLength={maxLength} onChange={(event) => onChange(event.target.value)} /><small>{safeValue.length}/{maxLength}</small></label>;
}

function Select({ label, value, options, onChange }: { label: string; value: string; options: string[][]; onChange: (value: string) => void }) {
  return <label className="field"><span>{label}</span><select value={value} onChange={(event) => onChange(event.target.value)}>{options.map(([key, title]) => <option key={key} value={key}>{title}</option>)}</select></label>;
}

function Range({ label, value, min, max, step, onChange, suffix = "" }: { label: string; value: number; min: number; max: number; step: number; onChange: (value: number) => void; suffix?: string }) {
  return <label className="range"><span>{label}</span><input type="range" min={min} max={max} step={step} value={value} onChange={(event) => onChange(Number(event.target.value))} /><output>{value.toFixed(step < 1 ? 2 : 0)}{suffix}</output></label>;
}

function Toggle({ label, checked, onChange }: { label: string; checked: boolean; onChange: (checked: boolean) => void }) {
  return <label className="toggle-row"><input type="checkbox" checked={checked} onChange={(event) => onChange(event.target.checked)} /><span className="switch" /><strong>{label}</strong></label>;
}

function Radio({ label, checked, onChange }: { label: string; checked: boolean; onChange: () => void }) {
  return <label className="radio"><input type="radio" checked={checked} onChange={onChange} /><span />{label}</label>;
}

function VoiceIdentityCard(props: {
  personaId: string;
  identity: VoiceIdentity;
  index: number;
  active: boolean;
  canDelete: boolean;
  enabledModels: ModelId[];
  cloningTarget: string | null;
  previewTarget: string | null;
  previewUrls: Record<string, string>;
  onNameChange: (value: string) => void;
  onNormalizationChange: (value: boolean) => void;
  onUse: () => void;
  onUpload: () => void;
  onDelete: () => void;
  onClone: (model: ModelId) => void;
  onPreview: (model: ModelId) => void;
  onRandomPrompt: () => void;
}) {
  const { personaId, identity, index, active, canDelete, enabledModels, cloningTarget, previewTarget, previewUrls } = props;
  const masterUrl = `/api/personas/${encodeURIComponent(personaId)}/voices/${encodeURIComponent(identity.id)}/master`;
  const models: Array<{ label: string; model: ModelId; voiceId: string }> = [
    { label: "Flash", model: "qwen-audio-3.0-tts-flash", voiceId: identity.flashVoiceId },
    { label: "Plus", model: "qwen-audio-3.0-tts-plus", voiceId: identity.plusVoiceId },
  ];
  return <article id={`voice-card-${identity.id}`} className={active ? "voice-identity-card active" : "voice-identity-card"}>
    <header className="voice-card-header">
      <div className="voice-card-index">{String(index + 1).padStart(2, "0")}</div>
      <label><span>声音名称</span><input value={identity.name} onChange={(event) => props.onNameChange(event.target.value)} /></label>
      <div className="voice-card-actions">
        {active ? <span className="active-voice-badge"><CheckCircle size={14} weight="fill" /> 当前使用</span> : <button className="text-button" type="button" onClick={props.onUse}>设为当前声音</button>}
        <button className="icon-danger" type="button" title="删除这组声音" disabled={!canDelete} onClick={props.onDelete}><Trash size={15} /></button>
      </div>
    </header>

    <div className="voice-pair-grid">
      <section className="template-voice-panel">
        <div className="voice-panel-title"><span>1</span><div><strong>模板声音</strong><small>这份本地录音只属于当前声音组</small></div></div>
        <div className={identity.masterFile ? "audio-file-card ready" : "audio-file-card"}>
          <div className="audio-file-icon"><Headphones size={21} weight="duotone" /></div>
          <div><strong>{identity.masterName || "还没有模板声音"}</strong><small>{identity.masterFile ? "已保存在本机 · 可直接试听" : "WAV、MP3 或 M4A · 不超过 20 MB"}</small></div>
          <button className="secondary" type="button" onClick={props.onUpload}><UploadSimple size={15} /> {identity.masterFile ? "替换" : "上传"}</button>
        </div>
        {identity.masterFile ? <audio className="inline-audio" controls preload="none" src={masterUrl} /> : <div className="empty-audio"><Play size={14} weight="fill" /> 上传后可预览模板声音</div>}
      </section>

      <div className="voice-link" aria-hidden="true"><span /><ArrowRight size={16} weight="bold" /><span /></div>

      <section className="cloned-voice-panel">
        <div className="voice-panel-title"><span>2</span><div><strong>对应的复刻声音</strong><small>每个模型独立创建，始终关联左侧模板</small></div></div>
        <Toggle label="样本音量归一化" checked={identity.enableVolumeNormalization ?? true} onChange={props.onNormalizationChange} />
        <p className="prompt-guide">复刻时规整模板音量；修改后需重新复刻才会影响音色，不改变本地模板录音。</p>
        <div className="clone-result-list">
          {models.map(({ label, model, voiceId }) => {
            const target = `${identity.id}:${model}`;
            const enabled = enabledModels.includes(model);
            const cloning = cloningTarget === target;
            const previewing = previewTarget === target;
            return <div className={voiceId ? "clone-result-row ready" : "clone-result-row"} key={model}>
              <div className="clone-result-meta"><strong>{label}</strong><small>{voiceId ? `已和“${identity.name}”对应` : enabled ? "等待创建" : "模型未启用"}</small></div>
              {voiceId ? <span className="clone-state ready"><CheckCircle size={13} weight="fill" /> 已复刻</span> : <span className="clone-state">待创建</span>}
              <button className="secondary compact-button" type="button" disabled={!enabled || !identity.masterFile || cloning} onClick={() => props.onClone(model)}><Waveform size={14} /> {cloning ? "创建中…" : voiceId ? "重新复刻" : "开始复刻"}</button>
              <button className="preview-icon-button" type="button" title={`试听 ${label} 复刻声音`} disabled={!voiceId || previewing} onClick={() => props.onPreview(model)}><Play size={14} weight="fill" /> {previewing ? "生成中" : "试听"}</button>
              {previewUrls[target] && <audio className="clone-preview-audio" controls autoPlay src={previewUrls[target]} />}
            </div>;
          })}
        </div>
      </section>
    </div>

    <div className="voice-prompt-row">
      <div><span>随机试听文案</span><p>{identity.previewPrompt}</p></div>
      <button className="text-button" type="button" onClick={props.onRandomPrompt}>换一句</button>
    </div>
  </article>;
}

function StatusBadge({ readiness }: { readiness: Readiness }) { return <span className={readiness.ready ? "status ready" : "status pending"}>{readiness.ready ? <CheckCircle size={15} weight="fill" /> : <Cloud size={15} />} {readiness.ready ? "服务就绪" : "配置未完成"}</span>; }

function PreviewDrawer({ url, loading, onClose, persona }: { url: string | null; loading: boolean; onClose: () => void; persona: Persona }) {
  return <div className="drawer-backdrop" onMouseDown={onClose}><aside className="preview-drawer" onMouseDown={(event) => event.stopPropagation()}><header><div><small>固定样例 · 完整链路</small><h2>{persona.name} 配置预览</h2></div><button onClick={onClose}><X size={20} /></button></header><div className="pipeline-steps"><span>解析结构</span><i /><span>生成口播</span><i /><span>人格表演</span><i /><span>合成音频</span></div><div className="sample-card"><ListBullets size={20} /><p><strong>预览样例</strong><br />复杂内容不应该被机械地逐字朗读。Narrason 会先理解结构，再组织成自然、有个性的讲述。</p></div>{loading ? <div className="preview-loading"><Waveform size={34} weight="duotone" /><strong>正在完成理解、改写与合成…</strong><span>长链路需要一些时间</span></div> : url ? <div className="audio-result"><Headphones size={28} weight="duotone" /><strong>音频已生成</strong><audio controls src={url} /></div> : <div className="preview-error">预览未生成，请检查顶部提示。</div>}<p className="hint">这里仅验证配置，不提供自由文本工作台。</p></aside></div>;
}

function toggleModel(current: ModelId[], model: ModelId, checked: boolean): ModelId[] {
  if (checked) return current.includes(model) ? current : [...current, model];
  return current.length === 1 ? current : current.filter((item) => item !== model);
}

function aliyunEndpoints(billingMode: "auto" | "payg" | "token-plan") {
  if (billingMode === "token-plan" || billingMode === "auto") {
    const host = "token-plan.cn-beijing.maas.aliyuncs.com";
    return {
      text: `https://${host}/compatible-mode/v1/responses`,
      speech: `https://${host}/api/v1/services/audio/tts/SpeechSynthesizer`,
      clone: `https://${host}/api/v1/services/audio/tts/customization`,
      websocket: `wss://${host}/api-ws/v1/inference`,
    };
  }
  const host = "dashscope.aliyuncs.com";
  return {
    text: `https://${host}/compatible-mode/v1/responses`,
    speech: `https://${host}/api/v1/services/audio/tts/SpeechSynthesizer`,
    clone: `https://${host}/api/v1/services/audio/tts/customization`,
    websocket: `wss://${host}/api-ws/v1/inference`,
  };
}

function fileToDataUrl(file: File): Promise<string> {
  return new Promise((resolveFile, rejectFile) => { const reader = new FileReader(); reader.onload = () => resolveFile(String(reader.result)); reader.onerror = () => rejectFile(reader.error); reader.readAsDataURL(file); });
}
