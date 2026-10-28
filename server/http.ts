import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import { createHash, randomUUID } from "node:crypto";
import { access, readFile } from "node:fs/promises";
import { extname, join, normalize, resolve } from "node:path";
import { spawnSync } from "node:child_process";
import { z } from "zod";
import { WebSocket, WebSocketServer, type RawData } from "ws";
import { removedVoiceIds, VoiceDeletionConflict } from "./voice-deletions.js";
import { ConfigStore, configSchema, migrateConfig, redactedConfig, type NarrasonConfig } from "./config.js";
import { contentTypeFor, NarrationPipeline, PipelineQueue, RequestError, type PipelineProgress, type ResolvedNarrationIdentity, type PipelineTimings, type SpeechRequest, type StreamingSpeechRequest, type SynthesisResult, type TextStatistics, type TokenPlanFallbackReason, type TokenUsage } from "./pipeline.js";
import { RequestLogStore, type RequestCancellationReason, type RequestLogEntry, type RequestLogModelFilter, type RequestLogStatus } from "./request-log.js";

const speechSchema = z.object({
  model: z.enum(["narrason-auto", "narrason-flash-3.1", "narrason-flash", "narrason-plus"]),
  input: z.string().min(1),
  voice: z.string().min(1),
  instructions: z.string().max(1600).optional(),
  response_format: z.enum(["mp3", "wav", "opus", "pcm"]).optional(),
  speed: z.number().min(0.5).max(2).optional(),
  oralization_ratio: z.number().min(0.3).max(1.2).optional(),
  stream_format: z.enum(["audio", "sse"]).optional(),
  terminal_id: z.string().trim().min(1).max(96).optional(),
});

const streamingStartSchema = z.object({
  type: z.literal("start"),
  request: speechSchema.omit({ input: true, stream_format: true }),
});
const streamingInputSchema = z.discriminatedUnion("type", [
  z.object({ type: z.literal("append"), text: z.string().min(1) }),
  z.object({ type: z.literal("finish") }),
]);
const clientMessageSchema = z.discriminatedUnion("type", [
  z.object({ type: z.literal("narrate"), request_id: z.string().uuid(), text: z.string().min(1) }),
  z.object({ type: z.literal("cancel"), request_id: z.string().uuid() }),
]);

const previewText = `# 为什么需要 Narrason\n\n复杂内容不应该被机械地逐字朗读。Narrason 会先理解标题、列表和重点，再把它们组织成自然、清晰、有个性的讲述。`;

type ActiveObservation = PipelineProgress & { requestId: string; startedAt: string };

export type NarrasonRuntime = {
  store: ConfigStore;
  pipeline: NarrationPipeline;
  queue: PipelineQueue;
  requestLogs: RequestLogStore;
  ffmpegAvailable: boolean;
  activeRequests: Map<string, ActiveObservation>;
  observation: {
    active: ActiveObservation | null;
    lastRun: { requestId: string; completedAt: string; success: boolean; timings?: PipelineTimings; textStats?: TextStatistics; totalMs?: number; error?: string; fallbackReason?: TokenPlanFallbackReason } | null;
  };
};

export async function createNarrasonRuntime(root = process.cwd(), stateRoot?: string): Promise<{ runtime: NarrasonRuntime }> {
  const store = new ConfigStore(root, stateRoot);
  await store.init();
  const requestLogs = new RequestLogStore(store.stateDir);
  await requestLogs.init();
  const ffmpegPath = process.env.FFMPEG_PATH ?? "ffmpeg";
  const ffmpegAvailable = spawnSync(ffmpegPath, ["-version"], { stdio: "ignore" }).status === 0;
  const runtime: NarrasonRuntime = {
    store,
    pipeline: new NarrationPipeline(root, { ffmpegPath, stateDirectory: store.stateDir }),
    queue: new PipelineQueue(() => store.config.server.maxQueue, () => store.config.server.maxConcurrent),
    requestLogs,
    ffmpegAvailable,
    activeRequests: new Map(),
    observation: { active: null, lastRun: null },
  };
  return { runtime };
}

export function createNarrasonServer(runtime: NarrasonRuntime) {
  const server = createServer(async (request, response) => {
    try {
      await route(request, response, runtime);
    } catch (error) {
      sendError(response, error, request.url?.startsWith("/v1/") ?? false);
    }
  });
  const webSocketServer = new WebSocketServer({ noServer: true });
  server.on("upgrade", (request, socket, head) => {
    const url = new URL(request.url ?? "/", "http://narrason.local");
    if (url.pathname !== "/v1/audio/speech/ws" && url.pathname !== "/ws") {
      socket.destroy();
      return;
    }
    const headerTerminalId = terminalIdFromHeaders(request);
    const peerId = peerIdFromRequest(request);
    webSocketServer.handleUpgrade(request, socket, head, (webSocket) => {
      if (url.pathname === "/ws") handleNarrasonClientSocket(webSocket, runtime, resolveTerminalId(undefined, headerTerminalId, peerId));
      else void handleStreamingSpeech(webSocket, runtime, headerTerminalId, peerId);
    });
  });
  server.on("close", () => webSocketServer.close());
  return server;
}

async function route(request: IncomingMessage, response: ServerResponse, runtime: NarrasonRuntime) {
  const url = new URL(request.url ?? "/", "http://narrason.local");
  const method = request.method ?? "GET";

  response.setHeader("x-content-type-options", "nosniff");
  response.setHeader("referrer-policy", "no-referrer");
  response.setHeader("cache-control", url.pathname.startsWith("/assets/") ? "public, max-age=3600" : "no-store");

  if (method === "OPTIONS") {
    response.statusCode = 204;
    response.end();
    return;
  }

  if (method === "GET" && url.pathname === "/health") {
    const config = runtime.store.config;
    sendJson(response, 200, {
      status: "ok",
      service: "narrason",
      configured: isConfigured(runtime),
      ffmpeg: runtime.ffmpegAvailable,
      queue: runtime.queue.state(),
      pipeline: runtime.observation,
      models: publicModels(config),
    });
    return;
  }

  if (method === "GET" && url.pathname === "/api/config") {
    sendJson(response, 200, { ...redactedConfig(runtime.store), configRevision: runtime.store.revision, readerCatalogUpdatedAt: runtime.store.readerCatalogUpdatedAt, previewRevision: runtime.store.previewRevision, cloudVoiceDeletion: runtime.store.voiceDeletions.summary(runtime.store.config), personaAssetSyncWarning: runtime.store.personaAssetSyncWarning, readiness: readiness(runtime) });
    return;
  }

  if (method === "POST" && url.pathname === "/api/content/resolve") {
    const body = z.object({ url: z.string().url().max(8192) }).parse(await readJson(request, 16_384));
    const controller = new AbortController();
    const disconnected = () => { if (!response.writableEnded) controller.abort(); };
    response.once("close", disconnected);
    try {
      const content = await runtime.pipeline.resolveWebContent(body.url, runtime.store.config, runtime.store.secrets, controller.signal);
      if (!response.destroyed) sendJson(response, 200, content);
    } finally { response.off("close", disconnected); }
    return;
  }

  if (method === "POST" && url.pathname === "/api/content/image") {
    const body = z.object({ data: z.string().min(4).max(14_000_000).regex(/^[A-Za-z0-9+/]+={0,2}$/) }).parse(await readJson(request, 15 * 1024 * 1024));
    const controller = new AbortController();
    const disconnected = () => { if (!response.writableEnded) controller.abort(); };
    response.once("close", disconnected);
    try {
      const content = await runtime.pipeline.resolveImageContent(body.data, runtime.store.config, runtime.store.secrets, controller.signal);
      if (!response.destroyed) sendJson(response, 200, content);
    } finally { response.off("close", disconnected); }
    return;
  }

  if (method === "GET" && url.pathname === "/api/request-logs") {
    const limit = Number(url.searchParams.get("limit") ?? "80");
    const status = url.searchParams.get("status");
    const validStatus = status === "active" || status === "queued" || status === "running" || status === "succeeded" || status === "failed" || status === "cancelled"
      ? status
      : undefined;
    const model = url.searchParams.get("model");
    const validModel: RequestLogModelFilter | undefined = model === "3.1-flash" || model === "3.0-flash" || model === "3.0-plus" ? model : undefined;
    sendJson(response, 200, {
      records: runtime.requestLogs.list(Number.isFinite(limit) ? limit : 80, validStatus, validModel),
      summary: runtime.requestLogs.summary(),
      retention: runtime.requestLogs.retention(),
    });
    return;
  }

  if (method === "PUT" && url.pathname === "/api/config") {
    const body = await readJson(request, 32 * 1024 * 1024);
    const envelope = body && typeof body === "object" && "config" in body ? body as { config: unknown; personaIdRenames?: Record<string, string> } : undefined;
    const configBody = envelope?.config ?? body;
    requireCloudDeletionContract(request, runtime, configBody);
    const saved = await runtime.store.saveConfig(configBody, request.headers["if-match"] as string | undefined, envelope?.personaIdRenames);
    sendJson(response, 200, { config: saved, configRevision: runtime.store.revision, readerCatalogUpdatedAt: runtime.store.readerCatalogUpdatedAt, previewRevision: runtime.store.previewRevision, cloudVoiceDeletion: runtime.store.voiceDeletions.summary(runtime.store.config), personaAssetSyncWarning: runtime.store.personaAssetSyncWarning, readiness: readiness(runtime) });
    return;
  }

  if (method === "POST" && url.pathname === "/api/voice-deletions/retry") {
    const cloudVoiceDeletion = await runtime.store.retryVoiceDeletions();
    sendJson(response, 200, { cloudVoiceDeletion });
    return;
  }

  if (method === "PUT" && url.pathname === "/api/credentials") {
    const body = z.object({ mode: z.enum(["payg", "token-plan"]), apiKey: z.string().max(512) }).parse(await readJson(request));
    await runtime.store.saveApiKey(body.mode, body.apiKey);
    sendJson(response, 200, { status: "ok", configured: providerKeysReady(runtime), readiness: readiness(runtime) });
    return;
  }

  const masterMatch = url.pathname.match(/^\/api\/personas\/([^/]+)\/voices\/([^/]+)\/master$/u);
  if (method === "POST" && masterMatch) {
    const body = z.object({ fileName: z.string().min(1).max(256), mimeType: z.string().min(1).max(128), data: z.string().min(1) }).parse(await readJson(request, 30 * 1024 * 1024));
    const config = await runtime.store.saveMaster(decodeURIComponent(masterMatch[1]), decodeURIComponent(masterMatch[2]), body);
    sendJson(response, 200, { config, configRevision: runtime.store.revision, readerCatalogUpdatedAt: runtime.store.readerCatalogUpdatedAt, previewRevision: runtime.store.previewRevision, cloudVoiceDeletion: runtime.store.voiceDeletions.summary(runtime.store.config), readiness: readiness(runtime) });
    return;
  }

  if (method === "GET" && masterMatch) {
    const audio = await runtime.store.masterAudio(decodeURIComponent(masterMatch[1]), decodeURIComponent(masterMatch[2]));
    response.statusCode = 200;
    response.setHeader("content-type", audio.mimeType);
    response.setHeader("content-length", String(audio.bytes.byteLength));
    response.setHeader("content-disposition", "inline");
    response.end(audio.bytes);
    return;
  }

  const cloneMatch = url.pathname.match(/^\/api\/personas\/([^/]+)\/voices\/([^/]+)\/clone$/u);
  if (method === "POST" && cloneMatch) {
    const body = z.object({
      model: z.enum(["qwen-audio-3.1-tts-flash", "qwen-audio-3.0-tts-flash", "qwen-audio-3.0-tts-plus"]),
      enableVolumeNormalization: z.boolean().optional(),
      maxPromptAudioLength: z.number().min(3).max(30).optional(),
    }).parse(await readJson(request));
    const personaId = decodeURIComponent(cloneMatch[1]);
    const identityId = decodeURIComponent(cloneMatch[2]);
    const { config: saved, voiceId } = await runtime.store.cloneVoice(personaId, identityId, body.model, async (config, dataUrl) => {
    const cloneApiKey = providerApiKeyForModel(runtime, body.model);
    if (!cloneApiKey) throw new RequestError(`尚未配置${providerModeForModel(config, body.model) === "token-plan" ? " Token Plan" : "按量付费"} API Key。`, 422, "configuration_error");
    const persona = config.personas.find((entry) => entry.id === personaId);
    if (!persona) throw new RequestError("人物不存在。 ", 404, "not_found");
    const identity = persona.voice.identities.find((entry) => entry.id === identityId);
    if (!identity) throw new RequestError("声音身份不存在。 ", 404, "not_found");
    const upstream = await fetch(cloneEndpoint(config, body.model), {
      method: "POST",
      headers: { authorization: `Bearer ${cloneApiKey}`, "content-type": "application/json" },
      signal: AbortSignal.timeout(120_000),
      body: JSON.stringify({
        model: "voice-enrollment",
        input: {
          action: "create_voice",
          target_model: body.model,
          prefix: clonePrefix(`${persona.id}${identity.id}`),
          // The API accepts a local master as a Base64 Data URI here; no public hosting is required.
          url: dataUrl,
          language_hints: ["zh"],
          enable_volume_normalization: String(body.enableVolumeNormalization ?? identity.enableVolumeNormalization),
          ...(body.maxPromptAudioLength === undefined ? {} : { max_prompt_audio_length: body.maxPromptAudioLength }),
        },
      }),
    });
    const payload = await upstream.json().catch(() => ({})) as { output?: { voice_id?: string }; message?: string; code?: string };
    if (!upstream.ok) throw new RequestError(`声音复刻失败（${upstream.status}）：${payload.message ?? payload.code ?? "百炼未返回可用结果"}`, upstream.status === 429 ? 429 : 502, upstream.status === 429 ? "rate_limit_exceeded" : "provider_error");
    const voiceId = payload.output?.voice_id;
    if (!voiceId) throw new RequestError("声音复刻未返回 Voice ID。", 502, "provider_error");
    return voiceId;
    });
    sendJson(response, 200, { config: saved, configRevision: runtime.store.revision, readerCatalogUpdatedAt: runtime.store.readerCatalogUpdatedAt, previewRevision: runtime.store.previewRevision, cloudVoiceDeletion: runtime.store.voiceDeletions.summary(runtime.store.config), readiness: readiness(runtime), voiceId, model: body.model });
    return;
  }

  const voicePreviewMatch = url.pathname.match(/^\/api\/personas\/([^/]+)\/voices\/([^/]+)\/preview$/u);
  if (method === "POST" && voicePreviewMatch) {
    const body = z.object({ model: z.enum(["qwen-audio-3.1-tts-flash", "qwen-audio-3.0-tts-flash", "qwen-audio-3.0-tts-plus"]), text: z.string().min(1).max(240) }).parse(await readJson(request));
    const bytes = await runtime.pipeline.previewClonedVoice({
      personaId: decodeURIComponent(voicePreviewMatch[1]),
      identityId: decodeURIComponent(voicePreviewMatch[2]),
      model: body.model,
      text: body.text,
      config: runtime.store.config,
      credentials: runtime.store.secrets,
    });
    sendAudio(response, bytes, "wav", decodeURIComponent(voicePreviewMatch[1]), body.model, 1);
    return;
  }

  if (method === "GET" && url.pathname === "/api/export") {
    response.statusCode = 200;
    response.setHeader("content-type", "application/json; charset=utf-8");
    response.setHeader("content-disposition", "attachment; filename=\"narrason-config.json\"");
    response.end(`${JSON.stringify(runtime.store.config, null, 2)}\n`);
    return;
  }

  if (method === "POST" && url.pathname === "/api/import") {
    const body = await readJson(request);
    requireCloudDeletionContract(request, runtime, body);
    const config = await runtime.store.saveConfig(body, request.headers["if-match"] as string | undefined);
    sendJson(response, 200, { config, configRevision: runtime.store.revision, readerCatalogUpdatedAt: runtime.store.readerCatalogUpdatedAt, previewRevision: runtime.store.previewRevision, cloudVoiceDeletion: runtime.store.voiceDeletions.summary(runtime.store.config), readiness: readiness(runtime) });
    return;
  }

  if (method === "POST" && url.pathname === "/api/preview") {
    const body = z.object({ personaId: z.string().min(1), model: z.enum(["narrason-auto", "narrason-flash-3.1", "narrason-flash", "narrason-plus"]).default("narrason-auto") }).parse(await readJson(request));
    const result = await trackedSynthesis(runtime, { model: body.model, input: previewText, voice: body.personaId, response_format: "mp3" }, {
      terminalId: "web-settings-preview",
      origin: { endpoint: "/api/preview", transport: "http", protocol: "settings-preview", source: "Web 设置预览" },
    });
    sendAudio(response, result.bytes, result.format, result.persona.id, result.providerModel, result.segments, result.timings, result.displayTitle);
    return;
  }

  if (method === "GET" && url.pathname === "/v1/models") {
    sendJson(response, 200, { object: "list", data: publicModels(runtime.store.config).map((id) => ({ id, object: "model", owned_by: "narrason" })) });
    return;
  }

  if (method === "POST" && url.pathname === "/v1/audio/speech") {
    const body = speechSchema.parse(await readJson(request)) as SpeechRequest;
    const abortController = new AbortController();
    const abortOnDisconnect = () => {
      if (!response.writableEnded) abortController.abort();
    };
    request.once("aborted", abortOnDisconnect);
    response.once("close", abortOnDisconnect);
    let result: SynthesisResult;
    try {
      result = await trackedSynthesis(runtime, body, {
        signal: abortController.signal,
        terminalId: resolveTerminalId(body.terminal_id, terminalIdFromHeaders(request), peerIdFromRequest(request)),
        origin: { endpoint: "/v1/audio/speech", transport: "http", protocol: "openai-compatible", source: "OpenAI 兼容 API" },
      });
    } finally {
      request.off("aborted", abortOnDisconnect);
      response.off("close", abortOnDisconnect);
    }
    sendAudio(response, result.bytes, result.format, result.persona.id, result.providerModel, result.segments, result.timings, result.displayTitle);
    return;
  }

  if (method === "GET" && !url.pathname.startsWith("/api/") && !url.pathname.startsWith("/v1/")) {
    await serveStatic(url.pathname, response, runtime.store.root);
    return;
  }

  throw new RequestError("Not found", 404, "not_found");
}

function publicModels(config: NarrasonConfig) {
  const models = ["narrason-auto"];
  if (config.provider.enabledModels.includes("qwen-audio-3.1-tts-flash")) models.push("narrason-flash-3.1");
  if (config.provider.enabledModels.includes("qwen-audio-3.0-tts-flash")) models.push("narrason-flash");
  if (config.provider.enabledModels.includes("qwen-audio-3.0-tts-plus")) models.push("narrason-plus");
  return models;
}

function terminalIdFromHeaders(request: IncomingMessage): string {
  const header = request.headers["x-narrason-terminal-id"];
  return typeof header === "string" ? normalizeTerminalId(header) : "";
}

function peerIdFromRequest(request: IncomingMessage): string {
  return normalizeTerminalId(request.socket.remoteAddress ?? "") || "unknown-peer";
}

function resolveTerminalId(requestTerminalId: string | undefined, headerTerminalId: string, peerId = "unknown-peer"): string {
  const surfaceId = normalizeTerminalId(requestTerminalId) || headerTerminalId || "anonymous-terminal";
  return `${surfaceId}@${peerId}`;
}

function normalizeTerminalId(value: string | undefined): string {
  const normalized = value?.trim().replace(/[^A-Za-z0-9._:-]/gu, "-").slice(0, 96);
  return normalized || "";
}

function isConfigured(runtime: NarrasonRuntime): boolean {
  const config = runtime.store.config;
  const active = config.personas.find((persona) => persona.id === config.activePersonaId);
  const identity = active?.voice.identities.find((item) => item.id === active.voice.activeIdentityId) ?? active?.voice.identities[0];
  const voiceReady = defaultVoiceReady(config, identity);
  return Boolean(providerKeysReady(runtime) && config.provider.llmModel && voiceReady);
}

function defaultSpeechModel(config: NarrasonConfig): string {
  return config.engine.defaultModel === "narrason-auto"
    ? config.provider.billingMode === "payg" ? "qwen-audio-3.0-tts-flash" : "qwen-audio-3.0-tts-plus"
    : config.engine.defaultModel;
}

function defaultVoiceReady(config: NarrasonConfig, identity: NarrasonConfig["personas"][number]["voice"]["identities"][number] | undefined): boolean {
  const model = defaultSpeechModel(config);
  if (model === "qwen-audio-3.1-tts-flash") return Boolean(identity?.flash31VoiceId);
  if (model === "qwen-audio-3.0-tts-flash") return Boolean(identity?.flashVoiceId);
  return Boolean(identity?.plusVoiceId && (config.provider.billingMode !== "auto" || identity?.flashVoiceId));
}

function providerKeysReady(runtime: NarrasonRuntime): boolean {
  const config = runtime.store.config;
  const mode = providerModeForModel(config, defaultSpeechModel(config));
  if (mode === "token-plan" && config.provider.billingMode === "auto") return Boolean(runtime.store.secrets.tokenPlanApiKey && runtime.store.secrets.dashscopeApiKey);
  return Boolean(mode === "token-plan" ? runtime.store.secrets.tokenPlanApiKey : runtime.store.secrets.dashscopeApiKey);
}

function providerModeForModel(config: NarrasonConfig, model: string): "payg" | "token-plan" {
  return config.provider.billingMode !== "payg" && model === "qwen-audio-3.0-tts-plus" ? "token-plan" : "payg";
}

function providerApiKeyForModel(runtime: NarrasonRuntime, model: string): string {
  return providerModeForModel(runtime.store.config, model) === "token-plan"
    ? runtime.store.secrets.tokenPlanApiKey
    : runtime.store.secrets.dashscopeApiKey;
}

function cloneEndpoint(config: NarrasonConfig, model: string): string {
  if (providerModeForModel(config, model) === "token-plan") return "https://token-plan.cn-beijing.maas.aliyuncs.com/api/v1/services/audio/tts/customization";
  return "https://dashscope.aliyuncs.com/api/v1/services/audio/tts/customization";
}

function clonePrefix(personaId: string): string {
  const normalized = personaId.toLowerCase().replace(/[^a-z0-9]/gu, "");
  return (normalized || "voice").slice(0, 10);
}

function readiness(runtime: NarrasonRuntime) {
  const config = runtime.store.config;
  const active = config.personas.find((persona) => persona.id === config.activePersonaId);
  const identity = active?.voice.identities.find((item) => item.id === active.voice.activeIdentityId) ?? active?.voice.identities[0];
  return {
    ready: isConfigured(runtime),
    checks: {
      apiKey: providerKeysReady(runtime),
      llmModel: Boolean(config.provider.llmModel),
      voice: defaultVoiceReady(config, identity),
      ffmpeg: runtime.ffmpegAvailable,
    },
  };
}

async function readJson(request: IncomingMessage, limit = 2 * 1024 * 1024): Promise<unknown> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of request) {
    const buffer = Buffer.from(chunk);
    size += buffer.length;
    if (size > limit) throw new RequestError("请求体过大。", 413, "request_too_large");
    chunks.push(buffer);
  }
  try { return JSON.parse(Buffer.concat(chunks).toString("utf8") || "{}"); }
  catch { throw new RequestError("请求体必须是有效 JSON。 "); }
}

function sendJson(response: ServerResponse, status: number, value: unknown) {
  response.statusCode = status;
  response.setHeader("content-type", "application/json; charset=utf-8");
  response.end(JSON.stringify(value));
}

type SynthesisHooks = {
  sampleRate?: number;
  onProgress?: (progress: PipelineProgress) => void;
  onScript?: (script: string) => void;
  onTitle?: (title: string) => void;
  onIdentity?: (identity: ResolvedNarrationIdentity) => void;
  onTextToken?: () => void;
  onAudioChunk?: (bytes: Buffer) => void;
  signal?: AbortSignal;
  terminalId?: string;
  origin?: { endpoint: string; transport: "http" | "websocket"; protocol: string; source: string };
  cancellationReason?: () => RequestCancellationReason | undefined;
};

function setActiveObservation(runtime: NarrasonRuntime, observation: ActiveObservation): void {
  runtime.activeRequests.set(observation.requestId, observation);
  runtime.observation.active = observation;
}

function clearActiveObservation(runtime: NarrasonRuntime, requestId: string): void {
  runtime.activeRequests.delete(requestId);
  if (runtime.observation.active?.requestId === requestId) {
    runtime.observation.active = [...runtime.activeRequests.values()].at(-1) ?? null;
  }
}

async function trackedSynthesis(runtime: NarrasonRuntime, request: SpeechRequest, hooks: SynthesisHooks = {}): Promise<SynthesisResult> {
  const requestId = randomUUID();
  const queuedAt = performance.now();
  const inputSha256 = fingerprint(request.input);
  const logId = await createRequestLog(runtime, requestId, request, hooks, request.input.length, inputSha256);
  let finalized = false;
  let textFirstTokenMs: number | null = null;
  let voiceFirstAudioMs: number | null = null;
  let tokenUsage: TokenUsage | undefined;
  const fail = async (error: unknown) => {
    if (finalized) return;
    finalized = true;
    const requestError = cancellationError(error, hooks.signal, hooks.cancellationReason?.());
    const completedAt = new Date().toISOString();
    runtime.observation.lastRun = {
      requestId,
      completedAt,
      success: false,
      totalMs: Math.max(0, Math.round(performance.now() - queuedAt)),
      error: requestError.message,
    };
    await finalizeRequestLog(runtime, logId, {
      status: isCancellationCode(requestError.code) ? "cancelled" : "failed",
      completedAt,
      error: { code: requestError.code, message: requestError.message.slice(0, 480) },
      ...(isCancellationReason(requestError.code) ? { cancellation: { reason: requestError.code } } : {}),
    });
  };
  try {
  return await runtime.queue.run(async () => {
    const queueWaitMs = Math.max(0, Math.round(performance.now() - queuedAt));
    const startedAt = new Date().toISOString();
    const persona = runtime.store.config.personas.find((item) => item.id === request.voice);
    const targetRatio = request.oralization_ratio ?? persona?.language.targetRatio ?? 0.7;
    runtime.requestLogs.update(logId, { status: "running", startedAt });
    setActiveObservation(runtime, { requestId, startedAt, stage: "preparing", current: 0, total: 0, elapsedMs: 0, textStats: { inputChars: request.input.length, oralizedChars: 0, targetRatio } });
    try {
      const result = await runtime.pipeline.synthesize(request, runtime.store.config, runtime.store.secrets, {
        sampleRate: hooks.sampleRate,
        queueWaitMs,
        onProgress: (progress) => {
          setActiveObservation(runtime, { requestId, startedAt, ...progress });
          runtime.requestLogs.recordProgress(logId, progress);
          if (progress.stage === "downloading" && voiceFirstAudioMs === null) voiceFirstAudioMs = progress.elapsedMs + queueWaitMs;
          hooks.onProgress?.(progress);
        },
        onScript: hooks.onScript,
        onTitle: hooks.onTitle,
        onIdentity: (identity) => {
          runtime.requestLogs.update(logId, { request: { ...requestLogRequest(runtime, { ...request, voice: identity.persona }), inputChars: request.input.length, inputSha256 } });
          hooks.onIdentity?.(identity);
        },
        onTextToken: () => {
          if (textFirstTokenMs === null) textFirstTokenMs = Math.max(0, Math.round(performance.now() - queuedAt));
          hooks.onTextToken?.();
        },
        onTokenUsage: (usage) => { tokenUsage = combineTokenUsage(tokenUsage, usage); },
        onAudioChunk: hooks.onAudioChunk,
        signal: hooks.signal,
      });
      runtime.observation.lastRun = {
        requestId,
        completedAt: new Date().toISOString(),
        success: true,
        timings: result.timings,
        textStats: result.textStats,
        ...(result.fallbackReason ? { fallbackReason: result.fallbackReason } : {}),
      };
      finalized = true;
      await completeRequestLog(runtime, logId, result, request, "succeeded", fingerprint(request.input), textFirstTokenMs, voiceFirstAudioMs, tokenUsage);
      return result;
    } catch (error) {
      await fail(error);
      throw error;
    } finally {
      clearActiveObservation(runtime, requestId);
    }
  }, { terminalId: hooks.terminalId, signal: hooks.signal });
  } catch (error) {
    await fail(error);
    throw error;
  }
}

async function trackedStreamingSynthesis(
  runtime: NarrasonRuntime,
  request: StreamingSpeechRequest,
  texts: AsyncIterable<string>,
  hooks: SynthesisHooks = {},
): Promise<SynthesisResult> {
  const requestId = randomUUID();
  const queuedAt = performance.now();
  const logId = await createRequestLog(runtime, requestId, request, hooks, 0);
  let finalized = false;
  let textFirstTokenMs: number | null = null;
  let voiceFirstAudioMs: number | null = null;
  let tokenUsage: TokenUsage | undefined;
  const fail = async (error: unknown) => {
    if (finalized) return;
    finalized = true;
    const requestError = cancellationError(error, hooks.signal, hooks.cancellationReason?.());
    const completedAt = new Date().toISOString();
    runtime.observation.lastRun = { requestId, completedAt, success: false, totalMs: Math.max(0, Math.round(performance.now() - queuedAt)), error: requestError.message };
    await finalizeRequestLog(runtime, logId, {
      status: isCancellationCode(requestError.code) ? "cancelled" : "failed",
      completedAt,
      error: { code: requestError.code, message: requestError.message.slice(0, 480) },
      ...(isCancellationReason(requestError.code) ? { cancellation: { reason: requestError.code } } : {}),
    });
  };
  try {
  return await runtime.queue.run(async () => {
    const queueWaitMs = Math.max(0, Math.round(performance.now() - queuedAt));
    const startedAt = new Date().toISOString();
    const persona = runtime.store.config.personas.find((item) => item.id === request.voice);
    const targetRatio = request.oralization_ratio ?? persona?.language.targetRatio ?? 0.7;
    runtime.requestLogs.update(logId, { status: "running", startedAt });
    setActiveObservation(runtime, { requestId, startedAt, stage: "preparing", current: 0, total: 0, elapsedMs: 0, textStats: { inputChars: 0, oralizedChars: 0, targetRatio } });
    try {
      const result = await runtime.pipeline.synthesizeStream(request, texts, runtime.store.config, runtime.store.secrets, {
        sampleRate: hooks.sampleRate,
        queueWaitMs,
        onProgress: (progress) => {
          setActiveObservation(runtime, { requestId, startedAt, ...progress });
          runtime.requestLogs.recordProgress(logId, progress);
          if (progress.stage === "downloading" && voiceFirstAudioMs === null) voiceFirstAudioMs = progress.elapsedMs + queueWaitMs;
          hooks.onProgress?.(progress);
        },
        onScript: hooks.onScript,
        onTitle: hooks.onTitle,
        onIdentity: (identity) => {
          runtime.requestLogs.update(logId, { request: requestLogRequest(runtime, { ...request, voice: identity.persona }) });
          hooks.onIdentity?.(identity);
        },
        onTextToken: () => {
          if (textFirstTokenMs === null) textFirstTokenMs = Math.max(0, Math.round(performance.now() - queuedAt));
          hooks.onTextToken?.();
        },
        onTokenUsage: (usage) => { tokenUsage = combineTokenUsage(tokenUsage, usage); },
        onAudioChunk: hooks.onAudioChunk,
        signal: hooks.signal,
      });
      runtime.observation.lastRun = {
        requestId,
        completedAt: new Date().toISOString(),
        success: true,
        timings: result.timings,
        textStats: result.textStats,
        ...(result.fallbackReason ? { fallbackReason: result.fallbackReason } : {}),
      };
      finalized = true;
      await completeRequestLog(runtime, logId, result, request, "succeeded", undefined, textFirstTokenMs, voiceFirstAudioMs, tokenUsage);
      return result;
    } catch (error) {
      await fail(error);
      throw error;
    } finally {
      clearActiveObservation(runtime, requestId);
    }
  }, { terminalId: hooks.terminalId, signal: hooks.signal });
  } catch (error) {
    await fail(error);
    throw error;
  }
}

async function createRequestLog(runtime: NarrasonRuntime, id: string, request: StreamingSpeechRequest, hooks: SynthesisHooks, inputChars: number, inputSha256?: string): Promise<string> {
  const config = runtime.store.config;
  const persona = config.personas.find((item) => item.id === request.voice);
  const identity = persona?.voice.identities.find((item) => item.id === persona.voice.activeIdentityId) ?? persona?.voice.identities[0];
  const origin = hooks.origin ?? { endpoint: "/v1/audio/speech", transport: "http" as const, protocol: "openai-compatible", source: "OpenAI 兼容 API" };
  const entry: Omit<RequestLogEntry, "id"> & { id: string } = {
    id,
    requestedAt: new Date().toISOString(),
    status: "queued",
    endpoint: origin.endpoint,
    transport: origin.transport,
    protocol: origin.protocol,
    source: origin.source,
    terminalId: terminalLabel(hooks.terminalId),
    request: {
      model: request.model,
      personaId: persona?.id ?? request.voice,
      personaName: persona?.name ?? (request.voice === "auto" ? "自动" : "未知人物"),
      voiceIdentityId: identity?.id ?? "",
      voiceIdentityName: identity?.name ?? "未配置声音",
      format: request.response_format ?? config.output.format,
      sampleRate: hooks.sampleRate ?? config.output.fileSampleRate,
      speed: request.speed ?? persona?.voice.speed ?? 1,
      speedSource: request.speed === undefined ? "persona" : "request",
      oralizationRatio: request.oralization_ratio ?? persona?.language.targetRatio ?? 0.7,
      instructionsChars: request.instructions?.length ?? 0,
      inputChars,
      inputSha256,
    },
    service: {
      billingMode: config.provider.billingMode,
      languageModel: config.provider.llmModel,
      thinkingEnabled: config.provider.llmThinking,
    },
    stages: [{ stage: "queued", at: new Date().toISOString(), elapsedMs: 0 }],
  };
  try {
    return await runtime.requestLogs.create(entry);
  } catch {
    return id;
  }
}

async function completeRequestLog(runtime: NarrasonRuntime, id: string, result: SynthesisResult, request: StreamingSpeechRequest, status: RequestLogStatus, inputSha256?: string, textFirstTokenMs: number | null = null, voiceFirstAudioMs: number | null = null, tokenUsage?: TokenUsage): Promise<void> {
  const config = runtime.store.config;
  const fallbackReason = result.fallbackReason;
  runtime.requestLogs.update(id, {
    request: {
      ...requestLogRequest(runtime, { ...request, voice: result.persona.id }),
      inputChars: result.textStats.inputChars,
      ...(inputSha256 ? { inputSha256 } : {}),
    },
  });
  await finalizeRequestLog(runtime, id, {
    status,
    completedAt: new Date().toISOString(),
    result: {
      providerModel: result.providerModel,
      providerRoute: providerModeForModel(config, result.providerModel),
      upstream: upstreamForResult(config, result),
      ...(fallbackReason ? { fallbackReason } : {}),
      audioBytes: result.bytes.byteLength,
      segments: result.segments,
      timings: result.timings,
      textStats: result.textStats,
      ...(tokenUsage ? { tokenUsage } : {}),
      ...(result.ttsTokenUsage ? { ttsTokenUsage: result.ttsTokenUsage } : {}),
      metrics: {
        actualCompressionRatio: result.textStats.inputChars > 0 ? result.textStats.oralizedChars / result.textStats.inputChars : 0,
        textFirstTokenMs,
        textTotalMs: result.timings.oralizeMs,
        textCharsPerSecond: result.timings.oralizeMs > 0 ? result.textStats.oralizedChars / (result.timings.oralizeMs / 1_000) : 0,
        voiceFirstAudioMs: voiceFirstAudioMs ?? result.ttfaMs ?? result.timings.ttsMs + result.timings.downloadMs,
        voiceTotalMs: result.timings.ttsMs,
        audioDurationMs: result.audioDurationMs ?? 0,
        rtf: result.audioDurationMs && result.audioDurationMs > 0 ? result.timings.ttsMs / result.audioDurationMs : null,
      },
    },
  });
}

function combineTokenUsage(current: TokenUsage | undefined, next: TokenUsage): TokenUsage {
  return {
    promptTokens: (current?.promptTokens ?? 0) + next.promptTokens,
    completionTokens: (current?.completionTokens ?? 0) + next.completionTokens,
    totalTokens: (current?.totalTokens ?? 0) + next.totalTokens,
    ...((current?.cachedInputTokens !== undefined || next.cachedInputTokens !== undefined)
      ? { cachedInputTokens: (current?.cachedInputTokens ?? 0) + (next.cachedInputTokens ?? 0) } : {}),
  };
}

function upstreamForResult(config: NarrasonConfig, result: SynthesisResult): NonNullable<RequestLogEntry["result"]>["upstream"] {
  const route = providerModeForModel(config, result.providerModel);
  const tokenPlan = route === "token-plan";
  return {
    accessPoint: tokenPlan ? "Token Plan" : "按量付费",
    textEndpoint: tokenPlan ? "https://token-plan.cn-beijing.maas.aliyuncs.com/compatible-mode/v1/responses" : "https://dashscope.aliyuncs.com/compatible-mode/v1/responses",
    speechEndpoint: result.providerTransport === "websocket"
      ? tokenPlan ? "wss://token-plan.cn-beijing.maas.aliyuncs.com/api-ws/v1/inference" : "wss://dashscope.aliyuncs.com/api-ws/v1/inference"
      : tokenPlan ? "https://token-plan.cn-beijing.maas.aliyuncs.com/api/v1/services/audio/tts/SpeechSynthesizer" : "https://dashscope.aliyuncs.com/api/v1/services/audio/tts/SpeechSynthesizer",
    speechTransport: result.providerTransport,
  };
}

function requestLogRequest(runtime: NarrasonRuntime, request: StreamingSpeechRequest): RequestLogEntry["request"] {
  const config = runtime.store.config;
  const persona = config.personas.find((item) => item.id === request.voice) ?? config.personas.find((item) => item.id === config.activePersonaId);
  const identity = persona?.voice.identities.find((item) => item.id === persona.voice.activeIdentityId) ?? persona?.voice.identities[0];
  return {
    model: request.model,
    personaId: persona?.id ?? request.voice,
    personaName: persona?.name ?? "未知人物",
    voiceIdentityId: identity?.id ?? "",
    voiceIdentityName: identity?.name ?? "未配置声音",
    format: request.response_format ?? config.output.format,
    sampleRate: request.response_format === "pcm" ? config.output.realtimeSampleRate : config.output.fileSampleRate,
    speed: request.speed ?? persona?.voice.speed ?? 1,
    speedSource: request.speed === undefined ? "persona" : "request",
    oralizationRatio: request.oralization_ratio ?? persona?.language.targetRatio ?? 0.7,
    instructionsChars: request.instructions?.length ?? 0,
    inputChars: 0,
  };
}

async function finalizeRequestLog(runtime: NarrasonRuntime, id: string, patch: Parameters<RequestLogStore["finalize"]>[1]): Promise<void> {
  try { await runtime.requestLogs.finalize(id, patch); } catch { /* Logging must never interrupt narration. */ }
}

function fingerprint(text: string): string {
  return createHash("sha256").update(text).digest("hex");
}

function terminalLabel(terminalId: string | undefined): string {
  return terminalId?.split("@")[0] || "anonymous-terminal";
}

class AsyncTextQueue implements AsyncIterable<string> {
  private values: string[] = [];
  private waiters: Array<(value: IteratorResult<string>) => void> = [];
  private ended = false;

  push(value: string): void {
    if (this.ended) throw new RequestError("语音会话已经结束。", 409, "session_finished");
    const waiter = this.waiters.shift();
    if (waiter) waiter({ value, done: false });
    else this.values.push(value);
  }

  end(): void {
    if (this.ended) return;
    this.ended = true;
    for (const waiter of this.waiters.splice(0)) waiter({ value: undefined, done: true });
  }

  [Symbol.asyncIterator](): AsyncIterator<string> {
    return {
      next: () => {
        const value = this.values.shift();
        if (value !== undefined) return Promise.resolve({ value, done: false });
        if (this.ended) return Promise.resolve({ value: undefined, done: true });
        return new Promise<IteratorResult<string>>((resolveNext) => this.waiters.push(resolveNext));
      },
    };
  }
}

async function handleStreamingSpeech(webSocket: WebSocket, runtime: NarrasonRuntime, headerTerminalId: string, peerId: string): Promise<void> {
  const abortController = new AbortController();
  let cancellationReason: RequestCancellationReason | undefined;
  let started = false;
  const requestTimeout = setTimeout(() => {
    sendWebSocketJson(webSocket, { type: "error", error: { message: "请在连接后发送语音请求。", code: "request_timeout" } });
    webSocket.close(1008, "request timeout");
  }, 10_000);
  webSocket.once("close", (_code, reason) => {
    cancellationReason = cancellationReasonFromClose(reason);
    abortController.abort();
  });

  webSocket.once("message", async (data: RawData, isBinary: boolean) => {
    clearTimeout(requestTimeout);
    if (isBinary) {
      sendWebSocketJson(webSocket, { type: "error", error: { message: "首帧必须是 JSON 语音请求。", code: "invalid_request_error" } });
      webSocket.close(1003, "JSON request required");
      return;
    }
    try {
      const firstFrame = JSON.parse(data.toString()) as unknown;
      if (typeof firstFrame === "object" && firstFrame !== null && (firstFrame as { type?: unknown }).type === "start") {
        const { request } = streamingStartSchema.parse(firstFrame) as { request: StreamingSpeechRequest };
        started = true;
        await handleStreamingSession(webSocket, runtime, request, abortController, resolveTerminalId(request.terminal_id, headerTerminalId, peerId));
        return;
      }
      const parsedRequest = speechSchema.parse(firstFrame) as SpeechRequest;
      const request: SpeechRequest = { ...parsedRequest, response_format: "pcm" };
      started = true;
      const format = "pcm";
      sendWebSocketJson(webSocket, {
        type: "accepted",
        transport: "websocket",
        format,
        sample_rate: runtime.store.config.output.realtimeSampleRate,
      });
      const result = await trackedSynthesis(runtime, request, {
        sampleRate: runtime.store.config.output.realtimeSampleRate,
        signal: abortController.signal,
        cancellationReason: () => cancellationReason,
        terminalId: resolveTerminalId(request.terminal_id, headerTerminalId, peerId),
        origin: { endpoint: "/v1/audio/speech/ws", transport: "websocket", protocol: "one-shot", source: "原生流式客户端" },
        onProgress: (progress) => sendWebSocketJson(webSocket, { type: "progress", ...progress }),
        onScript: (script) => sendWebSocketJson(webSocket, { type: "script", text: script }),
        onTitle: (title) => sendWebSocketJson(webSocket, { type: "metadata", display_title: title }),
        onIdentity: (identity) => sendWebSocketJson(webSocket, { type: "metadata", ...identity }),
        onAudioChunk: (bytes) => {
          if (webSocket.readyState === WebSocket.OPEN) webSocket.send(bytes, { binary: true });
        },
      });
      const iconName = await runtime.pipeline.selectHistoryIcon(request.input, request.model, runtime.store.config, runtime.store.secrets, result, abortController.signal);
      sendWebSocketJson(webSocket, {
        type: "completed",
        format: result.format,
        sample_rate: runtime.store.config.output.realtimeSampleRate,
        persona: result.persona.id,
        effective_speed: request.speed ?? result.persona.voice.speed,
        effective_compression: result.textStats.targetRatio,
        provider_model: result.providerModel,
        segments: result.segments,
        timings: result.timings,
        text_stats: result.textStats,
        display_title: result.displayTitle,
        icon_name: iconName,
      });
      webSocket.close(1000, "completed");
    } catch (error) {
      if (abortController.signal.aborted && started) return;
      const requestError = normalizeRequestError(error);
      sendWebSocketJson(webSocket, { type: "error", error: { message: requestError.message, code: requestError.code } });
      webSocket.close(1011, "synthesis failed");
    }
  });
}

type ActiveClientNarration = {
  requestId: string;
  abortController: AbortController;
};

function handleNarrasonClientSocket(webSocket: WebSocket, runtime: NarrasonRuntime, terminalId: string): void {
  let active: ActiveClientNarration | null = null;

  webSocket.on("message", (data: RawData, isBinary: boolean) => {
    if (isBinary) {
      sendClientError(webSocket, "", "INVALID_INPUT", "Narrason 客户端协议只接受 JSON 文本帧。");
      return;
    }

    let raw: unknown;
    try {
      raw = JSON.parse(data.toString());
    } catch {
      sendClientError(webSocket, "", "INVALID_INPUT", "无法解析 JSON 消息。");
      return;
    }

    const requestId = typeof raw === "object" && raw !== null && typeof (raw as { request_id?: unknown }).request_id === "string"
      ? (raw as { request_id: string }).request_id
      : "";
    try {
      const frame = clientMessageSchema.parse(raw);
      if (frame.type === "cancel") {
        if (active?.requestId === frame.request_id) {
          active.abortController.abort();
          active = null;
          sendWebSocketJson(webSocket, { type: "status", request_id: frame.request_id, status: "cancelled" });
        }
        return;
      }

      active?.abortController.abort();
      const operation: ActiveClientNarration = { requestId: frame.request_id, abortController: new AbortController() };
      active = operation;
      sendWebSocketJson(webSocket, { type: "status", request_id: frame.request_id, status: "accepted" });
      void runClientNarration(webSocket, runtime, frame.request_id, frame.text, operation, () => active === operation, terminalId)
        .finally(() => {
          if (active === operation) active = null;
        });
    } catch (error) {
      const requestError = normalizeRequestError(error);
      sendClientError(webSocket, requestId, mapClientErrorCode(requestError), requestError.message);
    }
  });

  webSocket.once("close", () => active?.abortController.abort());
}

async function runClientNarration(
  webSocket: WebSocket,
  runtime: NarrasonRuntime,
  requestId: string,
  text: string,
  operation: ActiveClientNarration,
  isCurrent: () => boolean,
  terminalId: string,
): Promise<void> {
  let lastStatus = "accepted";
  let announcedAudio = false;
  let sentAudio = false;
  const sampleRate = runtime.store.config.output.realtimeSampleRate;
  const announceAudio = () => {
    if (announcedAudio || !isCurrent()) return;
    announcedAudio = true;
    sendWebSocketJson(webSocket, {
      type: "audio_ready",
      request_id: requestId,
      format: "pcm",
      sample_rate: sampleRate,
    });
  };
  try {
    const result = await trackedSynthesis(runtime, {
      model: "narrason-auto",
      input: text,
      voice: runtime.store.config.activePersonaId,
      response_format: "pcm",
  }, {
    sampleRate,
    signal: operation.abortController.signal,
    terminalId,
    origin: { endpoint: "/ws", transport: "websocket", protocol: "terminal-v1", source: "Narrason 终端" },
      onProgress: (progress) => {
        if (!isCurrent()) return;
        const status = progress.stage === "synthesizing" || progress.stage === "downloading" || progress.stage === "merging"
          ? "generating_audio"
          : "processing";
        if (status !== lastStatus) {
          lastStatus = status;
          sendWebSocketJson(webSocket, { type: "status", request_id: requestId, status });
        }
      },
      onIdentity: (identity) => {
        if (isCurrent()) sendWebSocketJson(webSocket, { type: "metadata", request_id: requestId, ...identity });
      },
      onTitle: (title) => {
        if (isCurrent()) sendWebSocketJson(webSocket, { type: "metadata", request_id: requestId, display_title: title });
      },
      onAudioChunk: (bytes) => {
        if (!isCurrent() || webSocket.readyState !== WebSocket.OPEN) return;
        announceAudio();
        sentAudio = true;
        webSocket.send(bytes, { binary: true });
      },
    });
    if (!isCurrent()) return;
    announceAudio();
    if (!sentAudio && result.bytes.byteLength > 0 && webSocket.readyState === WebSocket.OPEN) {
      webSocket.send(result.bytes, { binary: true });
    }
    sendWebSocketJson(webSocket, {
      type: "completed",
      request_id: requestId,
      duration: result.format === "pcm" ? result.bytes.byteLength / 2 / sampleRate : undefined,
      format: result.format,
      sample_rate: sampleRate,
      persona: result.persona.id,
      effective_speed: result.persona.voice.speed,
      effective_compression: result.textStats.targetRatio,
      provider_model: result.providerModel,
      timings: result.timings,
      text_stats: result.textStats,
      display_title: result.displayTitle,
    });
  } catch (error) {
    if (operation.abortController.signal.aborted || !isCurrent()) return;
    const requestError = normalizeRequestError(error);
    sendClientError(webSocket, requestId, mapClientErrorCode(requestError), requestError.message);
  }
}

function mapClientErrorCode(error: RequestError): string {
  if (error.code === "rate_limit_exceeded") return "SERVER_BUSY";
  if (error.code === "invalid_request_error") return "INVALID_INPUT";
  if (error.code === "provider_error") return "TTS_FAILED";
  if (error.code === "configuration_error") return "INTERNAL_ERROR";
  return "NARRATION_FAILED";
}

function sendClientError(webSocket: WebSocket, requestId: string, code: string, message: string): void {
  sendWebSocketJson(webSocket, { type: "error", request_id: requestId, code, message });
}

async function handleStreamingSession(
  webSocket: WebSocket,
  runtime: NarrasonRuntime,
  request: StreamingSpeechRequest,
  abortController: AbortController,
  terminalId: string,
): Promise<void> {
  const texts = new AsyncTextQueue();
  let cancellationReason: RequestCancellationReason | undefined;
  const realtimeRequest: StreamingSpeechRequest = { ...request, response_format: "pcm" };
  const format = "pcm";
  const onMessage = (data: RawData, isBinary: boolean) => {
    if (isBinary) {
      sendWebSocketJson(webSocket, { type: "error", error: { message: "语音会话只接受 JSON 文本帧。", code: "invalid_request_error" } });
      abortController.abort();
      texts.end();
      webSocket.close(1008, "invalid session frame");
      return;
    }
    try {
      const frame = streamingInputSchema.parse(JSON.parse(data.toString()));
      if (frame.type === "append") texts.push(frame.text);
      else texts.end();
    } catch (error) {
      const requestError = normalizeRequestError(error);
      sendWebSocketJson(webSocket, { type: "error", error: { message: requestError.message, code: requestError.code } });
      abortController.abort();
      texts.end();
      webSocket.close(1008, "invalid session frame");
    }
  };
  webSocket.on("message", onMessage);
  webSocket.once("close", (_code, reason) => {
    cancellationReason = cancellationReasonFromClose(reason);
    abortController.abort();
    texts.end();
  });
  sendWebSocketJson(webSocket, { type: "accepted", transport: "websocket", protocol: "session-v1", format, sample_rate: runtime.store.config.output.realtimeSampleRate });
  try {
  const result = await trackedStreamingSynthesis(runtime, realtimeRequest, texts, {
    sampleRate: runtime.store.config.output.realtimeSampleRate,
    signal: abortController.signal,
    cancellationReason: () => cancellationReason,
    terminalId,
    origin: { endpoint: "/v1/audio/speech/ws", transport: "websocket", protocol: "session-v1", source: "原生流式客户端" },
      onProgress: (progress) => sendWebSocketJson(webSocket, { type: "progress", ...progress }),
      onScript: (script) => sendWebSocketJson(webSocket, { type: "script", text: script }),
      onTitle: (title) => sendWebSocketJson(webSocket, { type: "metadata", display_title: title }),
      onIdentity: (identity) => sendWebSocketJson(webSocket, { type: "metadata", ...identity }),
      onAudioChunk: (bytes) => { if (webSocket.readyState === WebSocket.OPEN) webSocket.send(bytes, { binary: true }); },
    });
    sendWebSocketJson(webSocket, { type: "completed", format: result.format, sample_rate: runtime.store.config.output.realtimeSampleRate, persona: result.persona.id, effective_speed: request.speed ?? result.persona.voice.speed, effective_compression: result.textStats.targetRatio, provider_model: result.providerModel, segments: result.segments, timings: result.timings, text_stats: result.textStats, display_title: result.displayTitle });
    webSocket.close(1000, "completed");
  } catch (error) {
    if (abortController.signal.aborted) return;
    const requestError = normalizeRequestError(error);
    sendWebSocketJson(webSocket, { type: "error", error: { message: requestError.message, code: requestError.code } });
    webSocket.close(1011, "synthesis failed");
  } finally {
    webSocket.off("message", onMessage);
    texts.end();
  }
}

function sendWebSocketJson(webSocket: WebSocket, value: unknown): void {
  if (webSocket.readyState === WebSocket.OPEN) webSocket.send(JSON.stringify(value));
}

function sendAudio(response: ServerResponse, bytes: Buffer, format: string, personaId: string, providerModel: string, segments: number, timings?: PipelineTimings, displayTitle?: string) {
  response.statusCode = 200;
  response.setHeader("content-type", contentTypeFor(format as never));
  response.setHeader("content-length", String(bytes.byteLength));
  response.setHeader("content-disposition", `inline; filename=\"narrason.${format}\"`);
  response.setHeader("x-narrason-persona", encodeURIComponent(personaId));
  response.setHeader("x-narrason-provider-model", encodeURIComponent(providerModel));
  response.setHeader("x-narrason-segments", String(segments));
  if (displayTitle) response.setHeader("x-narrason-title", encodeURIComponent(displayTitle));
  if (timings) response.setHeader("x-narrason-timings", encodeURIComponent(JSON.stringify(timings)));
  response.end(bytes);
}

function sendError(response: ServerResponse, error: unknown, openAiShape: boolean) {
  const requestError = normalizeRequestError(error);
  if (response.headersSent) { response.end(); return; }
  sendJson(response, requestError.statusCode, openAiShape
    ? { error: { message: requestError.message, type: requestError.code, param: null, code: requestError.code } }
    : { error: requestError.message, code: requestError.code });
}

function requireCloudDeletionContract(request: IncomingMessage, runtime: NarrasonRuntime, body: unknown) {
  if (request.headers["x-narrason-cloud-voice-deletion"] === "1") return;
  if (removedVoiceIds(runtime.store.config, migrateConfig(body)).length) {
    throw new RequestError("当前客户端尚未支持百炼同步删除提示，请更新或重开新版 App 后再保存删除。", 409, "client_update_required");
  }
}

function normalizeRequestError(error: unknown): RequestError {
  return error instanceof VoiceDeletionConflict ? new RequestError(error.message, 409, "configuration_conflict") : error instanceof RequestError ? error : error instanceof z.ZodError
    ? new RequestError(error.issues.map((issue) => `${issue.path.join(".")}：${issue.message}`).join("；"))
    : new RequestError(error instanceof Error ? error.message : String(error), 500, "internal_error");
}

function isCancellationReason(code: string): code is RequestCancellationReason {
  return code === "user_cancelled" || code === "pause_timeout" || code === "superseded" || code === "client_disconnected";
}

function isCancellationCode(code: string): boolean {
  return code === "request_cancelled" || isCancellationReason(code);
}

function cancellationReasonFromClose(reason: Buffer): RequestCancellationReason {
  const value = reason.toString("utf8");
  return isCancellationReason(value) ? value : "client_disconnected";
}

function cancellationError(error: unknown, signal?: AbortSignal, reason?: RequestCancellationReason): RequestError {
  if (signal?.aborted) {
    const code = reason ?? "client_disconnected";
    const message = code === "user_cancelled" ? "用户已停止讲述。"
      : code === "pause_timeout" ? "暂停超时，已停止讲述。"
      : code === "superseded" ? "已由新的讲述请求替换。"
      : "客户端已断开连接。";
    return new RequestError(message, 499, code);
  }
  return normalizeRequestError(error);
}

async function serveStatic(pathname: string, response: ServerResponse, root: string) {
  const publicRoot = resolve(root, "dist", "client");
  const relative = pathname === "/" ? "index.html" : normalize(decodeURIComponent(pathname)).replace(/^[/\\]+/u, "");
  let target = resolve(publicRoot, relative);
  if (!target.startsWith(`${publicRoot}/`) && target !== join(publicRoot, "index.html")) throw new RequestError("Not found", 404, "not_found");
  try { await access(target); }
  catch { target = join(publicRoot, "index.html"); }
  const types: Record<string, string> = { ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8", ".png": "image/png", ".ico": "image/x-icon", ".svg": "image/svg+xml", ".woff2": "font/woff2" };
  response.statusCode = 200;
  response.setHeader("content-type", types[extname(target)] ?? "application/octet-stream");
  response.end(await readFile(target));
}
