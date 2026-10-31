import type { TtsTokenUsage } from "./qwen-websocket.js";
import { randomUUID } from "node:crypto";
import { mkdir, readFile, rename, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import type { PipelineTimings, PipelineProgress, TextStatistics, TokenUsage } from "./pipeline.js";

export const REQUEST_LOG_MAX_ENTRIES = 5_000;
export const REQUEST_LOG_RETENTION_DAYS = 180;

export type RequestLogStatus = "queued" | "running" | "succeeded" | "failed" | "cancelled";
export type RequestLogModelFilter = "3.1-flash" | "3.0-flash" | "3.0-plus";
export type RequestCancellationReason = "user_cancelled" | "pause_timeout" | "superseded" | "client_disconnected";

export type RequestLogStage = {
  stage: "queued" | PipelineProgress["stage"];
  at: string;
  elapsedMs: number;
  current?: number;
  total?: number;
};

export type RequestLogEntry = {
  id: string;
  requestedAt: string;
  startedAt?: string;
  completedAt?: string;
  status: RequestLogStatus;
  endpoint: string;
  transport: "http" | "websocket";
  protocol: string;
  source: string;
  terminalId: string;
  request: {
    model: string;
    personaId: string;
    personaName: string;
    voiceIdentityId: string;
    voiceIdentityName: string;
    format: string;
    sampleRate: number;
    speed: number;
    speedSource: "request" | "persona";
    oralizationRatio: number;
    instructionsChars: number;
    inputChars: number;
    inputSha256?: string;
  };
  service: {
    billingMode: string;
    languageModel: string;
    thinkingEnabled: boolean;
  };
  stages: RequestLogStage[];
  result?: {
    providerModel: string;
    providerRoute: "payg" | "token-plan";
    upstream: {
      accessPoint: "按量付费" | "Token Plan";
      textEndpoint: string;
      speechEndpoint: string;
      speechTransport: "websocket" | "http";
    };
    fallbackReason?: "token-plan-quota" | "token-plan-unpurchased";
    audioBytes: number;
    segments: number;
    timings: PipelineTimings;
    textStats: TextStatistics;
    /** Present only when the upstream text model returned exact token usage. */
    tokenUsage?: TokenUsage;
    ttsTokenUsage?: TtsTokenUsage;
    metrics: {
      actualCompressionRatio: number;
      textFirstTokenMs: number | null;
      textTotalMs: number;
      textCharsPerSecond: number;
      voiceFirstAudioMs: number;
      voiceTotalMs: number;
      audioDurationMs: number;
      rtf: number | null;
    };
  };
  error?: { code: string; message: string };
  cancellation?: { reason: RequestCancellationReason };
};

export type RequestLogSummary = {
  total: number;
  succeeded: number;
  failed: number;
  cancelled: number;
  cancellations: Record<RequestCancellationReason, number>;
  active: number;
  successRate: number;
  inputChars: number;
  oralizedChars: number;
  audioBytes: number;
  averageTotalMs: number;
  ttsTokenUsageRuns: number;
  ttsInputTokens: number;
  ttsOutputTokens: number;
  tokenUsageRuns: number;
  promptTokens: number;
  completionTokens: number;
  totalTokens: number;
  bySource: Array<{ source: string; count: number }>;
  byUpstream: Array<{
    route: "payg" | "token-plan";
    accessPoint: "按量付费" | "Token Plan";
    count: number;
    succeeded: number;
    failed: number;
    cancelled: number;
    inputChars: number;
    oralizedChars: number;
    audioBytes: number;
    totalTokens: number;
    averageTotalMs: number;
  }>;
};

export class RequestLogStore {
  readonly path: string;
  private entries: RequestLogEntry[] = [];
  private writes: Promise<void> = Promise.resolve();

  constructor(stateDir: string) {
    this.path = join(stateDir, "request-log.json");
  }

  async init(): Promise<void> {
    await mkdir(dirname(this.path), { recursive: true });
    try {
      const parsed = JSON.parse(await readFile(this.path, "utf8")) as unknown;
      this.entries = Array.isArray(parsed) ? parsed.filter(isLogEntry).map(normalizeLogEntry).sort((left, right) => right.requestedAt.localeCompare(left.requestedAt)) : [];
      this.prune();
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
    }
  }

  async create(entry: Omit<RequestLogEntry, "id"> & { id?: string }): Promise<string> {
    const id = entry.id ?? randomUUID();
    this.entries.unshift({ ...entry, id });
    this.prune();
    await this.persist();
    return id;
  }

  update(id: string, patch: Partial<RequestLogEntry>): void {
    const entry = this.entries.find((item) => item.id === id);
    if (!entry) return;
    Object.assign(entry, patch);
  }

  recordProgress(id: string, progress: PipelineProgress): void {
    const entry = this.entries.find((item) => item.id === id);
    if (!entry) return;
    const previous = entry.stages.at(-1);
    if (previous?.stage === progress.stage) return;
    entry.stages.push({
      stage: progress.stage,
      at: new Date().toISOString(),
      elapsedMs: progress.elapsedMs,
      current: progress.current,
      total: progress.total,
    });
  }

  async finalize(id: string, patch: Pick<RequestLogEntry, "status" | "completedAt"> & Partial<Pick<RequestLogEntry, "result" | "error" | "cancellation">>): Promise<void> {
    this.update(id, patch);
    await this.persist();
  }

  list(limit = 80, status?: RequestLogStatus | "active", model?: RequestLogModelFilter): RequestLogEntry[] {
    const validLimit = Math.max(1, Math.min(limit, 200));
    const matching = this.entries.filter((entry) => {
      if (status === "active" && entry.status !== "queued" && entry.status !== "running") return false;
      if (status && status !== "active" && entry.status !== status) return false;
      if (model && requestLogModel(entry) !== model) return false;
      return true;
    });
    return structuredClone(matching.slice(0, validLimit));
  }

  summary(): RequestLogSummary {
    const completed = this.entries.filter((entry) => entry.status === "succeeded" || entry.status === "failed" || entry.status === "cancelled");
    const succeeded = this.entries.filter((entry) => entry.status === "succeeded");
    const failed = this.entries.filter((entry) => entry.status === "failed");
    const cancelled = this.entries.filter((entry) => entry.status === "cancelled");
    const cancellations: Record<RequestCancellationReason, number> = { user_cancelled: 0, pause_timeout: 0, superseded: 0, client_disconnected: 0 };
    for (const entry of cancelled) if (entry.cancellation) cancellations[entry.cancellation.reason] += 1;
    const sourceCounts = new Map<string, number>();
    for (const entry of this.entries) sourceCounts.set(entry.source, (sourceCounts.get(entry.source) ?? 0) + 1);
    const upstreamStats = new Map<"payg" | "token-plan", { count: number; succeeded: number; failed: number; cancelled: number; inputChars: number; oralizedChars: number; audioBytes: number; totalTokens: number; totalMs: number }>();
    for (const entry of this.entries) {
      const route = entry.result?.providerRoute;
      if (!route) continue;
      const stats = upstreamStats.get(route) ?? { count: 0, succeeded: 0, failed: 0, cancelled: 0, inputChars: 0, oralizedChars: 0, audioBytes: 0, totalTokens: 0, totalMs: 0 };
      stats.count += 1;
      stats.inputChars += entry.request.inputChars;
      if (entry.status === "succeeded" && entry.result) {
        stats.succeeded += 1;
        stats.oralizedChars += entry.result.textStats.oralizedChars;
        stats.audioBytes += entry.result.audioBytes;
        stats.totalTokens += entry.result.tokenUsage?.totalTokens ?? 0;
        stats.totalMs += entry.result.timings.totalMs;
      } else if (entry.status === "failed") stats.failed += 1;
      else if (entry.status === "cancelled") stats.cancelled += 1;
      upstreamStats.set(route, stats);
    }
    const totalDuration = succeeded.reduce((sum, entry) => sum + (entry.result?.timings.totalMs ?? 0), 0);
    const tokenUsage = succeeded.reduce((sum, entry) => ({
      runs: sum.runs + (entry.result?.tokenUsage ? 1 : 0),
      promptTokens: sum.promptTokens + (entry.result?.tokenUsage?.promptTokens ?? 0),
      completionTokens: sum.completionTokens + (entry.result?.tokenUsage?.completionTokens ?? 0),
      totalTokens: sum.totalTokens + (entry.result?.tokenUsage?.totalTokens ?? 0),
    }), { runs: 0, promptTokens: 0, completionTokens: 0, totalTokens: 0 });
    return {
      total: this.entries.length,
      succeeded: succeeded.length,
      failed: failed.length,
      cancelled: cancelled.length,
      cancellations,
      active: this.entries.length - completed.length,
      successRate: succeeded.length + failed.length ? Math.round(succeeded.length / (succeeded.length + failed.length) * 10_000) / 100 : 0,
      inputChars: this.entries.reduce((sum, entry) => sum + entry.request.inputChars, 0),
      oralizedChars: succeeded.reduce((sum, entry) => sum + (entry.result?.textStats.oralizedChars ?? 0), 0),
      audioBytes: succeeded.reduce((sum, entry) => sum + (entry.result?.audioBytes ?? 0), 0),
      averageTotalMs: succeeded.length ? Math.round(totalDuration / succeeded.length) : 0,
      ttsTokenUsageRuns: succeeded.filter((entry) => entry.result?.ttsTokenUsage).length,
      ttsInputTokens: succeeded.reduce((sum, entry) => sum + (entry.result?.ttsTokenUsage?.inputTokens ?? 0), 0),
      ttsOutputTokens: succeeded.reduce((sum, entry) => sum + (entry.result?.ttsTokenUsage?.outputTokens ?? 0), 0),
      tokenUsageRuns: tokenUsage.runs,
      promptTokens: tokenUsage.promptTokens,
      completionTokens: tokenUsage.completionTokens,
      totalTokens: tokenUsage.totalTokens,
      bySource: [...sourceCounts.entries()].sort((left, right) => right[1] - left[1]).map(([source, count]) => ({ source, count })),
      byUpstream: [...upstreamStats.entries()].map(([route, stats]) => ({
        route,
        accessPoint: route === "token-plan" ? "Token Plan" as const : "按量付费" as const,
        ...stats,
        averageTotalMs: stats.succeeded ? Math.round(stats.totalMs / stats.succeeded) : 0,
      })).sort((left, right) => right.count - left.count),
    };
  }

  retention(): { maxEntries: number; retentionDays: number } {
    return { maxEntries: REQUEST_LOG_MAX_ENTRIES, retentionDays: REQUEST_LOG_RETENTION_DAYS };
  }

  private prune(): void {
    const cutoff = Date.now() - REQUEST_LOG_RETENTION_DAYS * 24 * 60 * 60 * 1_000;
    this.entries = this.entries.filter((entry) => Date.parse(entry.requestedAt) >= cutoff).slice(0, REQUEST_LOG_MAX_ENTRIES);
  }

  private async persist(): Promise<void> {
    this.writes = this.writes.catch(() => undefined).then(async () => {
      const temporary = `${this.path}.${randomUUID()}.tmp`;
      await writeFile(temporary, `${JSON.stringify(this.entries)}\n`, { mode: 0o600 });
      await rename(temporary, this.path);
    });
    await this.writes;
  }
}

function requestLogModel(entry: RequestLogEntry): RequestLogModelFilter | undefined {
  const actual = entry.result?.providerModel.toLowerCase();
  if (actual?.includes("qwen-audio-3.1-tts-flash")) return "3.1-flash";
  if (actual?.includes("qwen-audio-3.0-tts-flash")) return "3.0-flash";
  if (actual?.includes("qwen-audio-3.0-tts-plus")) return "3.0-plus";

  // For queued/running or older incomplete records, the requested route is the
  // only model information available. A completed actual model always wins,
  // which correctly attributes Token Plan fallback to the model that ran.
  if (entry.request.model === "narrason-flash-3.1") return "3.1-flash";
  if (entry.request.model === "narrason-flash") return "3.0-flash";
  if (entry.request.model === "narrason-plus") return "3.0-plus";
  return undefined;
}

function isLogEntry(value: unknown): value is RequestLogEntry {
  return Boolean(value && typeof value === "object" && typeof (value as { id?: unknown }).id === "string" && typeof (value as { requestedAt?: unknown }).requestedAt === "string");
}

function normalizeLogEntry(entry: RequestLogEntry): RequestLogEntry {
  if (!entry.result) return entry;
  const result = entry.result as NonNullable<RequestLogEntry["result"]> & { metrics?: Partial<NonNullable<RequestLogEntry["result"]>["metrics"]> & { ttfaMs?: number } };
  if (!result.upstream) {
    const tokenPlan = result.providerRoute === "token-plan";
    result.upstream = {
      accessPoint: tokenPlan ? "Token Plan" : "按量付费",
      textEndpoint: tokenPlan ? "https://token-plan.cn-beijing.maas.aliyuncs.com/compatible-mode/v1/chat/completions" : "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions",
      speechEndpoint: tokenPlan ? "wss://token-plan.cn-beijing.maas.aliyuncs.com/api-ws/v1/inference" : "wss://dashscope.aliyuncs.com/api-ws/v1/inference",
      speechTransport: "websocket",
    };
  }
  const inputChars = result.textStats?.inputChars ?? entry.request.inputChars;
  const oralizedChars = result.textStats?.oralizedChars ?? 0;
  const oldMetrics = result.metrics ?? {};
  if (!oldMetrics.audioDurationMs && entry.request.format === "pcm" && entry.request.sampleRate > 0) {
    oldMetrics.audioDurationMs = Math.round(result.audioBytes / (entry.request.sampleRate * 2) * 1_000);
    oldMetrics.rtf = oldMetrics.audioDurationMs > 0 ? result.timings.ttsMs / oldMetrics.audioDurationMs : null;
  }
  if (oldMetrics.textFirstTokenMs !== undefined && oldMetrics.voiceFirstAudioMs !== undefined) return entry;
  result.metrics = {
    actualCompressionRatio: inputChars > 0 ? oralizedChars / inputChars : 0,
    textFirstTokenMs: null,
    textTotalMs: result.timings.oralizeMs,
    textCharsPerSecond: result.timings.oralizeMs > 0 ? oralizedChars / (result.timings.oralizeMs / 1_000) : 0,
    voiceFirstAudioMs: oldMetrics.ttfaMs ?? result.timings.ttsMs + result.timings.downloadMs,
    voiceTotalMs: result.timings.ttsMs,
    audioDurationMs: oldMetrics.audioDurationMs ?? 0,
    rtf: oldMetrics.rtf ?? null,
  };
  return entry;
}
