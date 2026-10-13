import { randomUUID } from "node:crypto";
import { performance } from "node:perf_hooks";
import { RequestError, type AudioFormat } from "./pipeline.js";

export type QwenWebSocketFactory = (url: string, init: WebSocketInit) => WebSocket;

export type QwenWebSocketOptions = {
  url: string;
  apiKey: string;
  model: string;
  voice: string;
  format: AudioFormat;
  sampleRate: number;
  bitRateKbps: number;
  volume: number;
  rate: number;
  pitch: number;
  instruction: string;
  singleInput?: boolean;
  factory?: QwenWebSocketFactory;
  onAudioStart?: () => void;
  onAudioChunk?: (bytes: Buffer) => void;
};

export type TtsTokenUsage = { inputTokens: number; outputTokens: number; totalTokens: number };

export type QwenWebSocketResult = {
  tokenUsage?: TtsTokenUsage;
  bytes: Buffer;
  totalMs: number;
  audioTransferMs: number;
  firstAudioMs: number;
};

type ServerEvent = {
  payload?: { usage?: { input_tokens?: unknown; output_tokens?: unknown } };
  header?: {
    event?: string;
    task_id?: string;
    error_code?: string;
    error_message?: string;
  };
};

export class QwenWebSocketSynthesis {
  // A narration can legitimately run for much longer than this interval. These
  // limits therefore guard a stalled connection, not the total narration time.
  private static readonly CONNECT_TIMEOUT_MS = 30_000;
  private static readonly INACTIVITY_TIMEOUT_MS = 180_000;
  private static readonly CANCEL_ACK_TIMEOUT_MS = 5_000;
  private readonly taskId = randomUUID();
  private readonly chunks: Buffer[] = [];
  private socket: WebSocket | null = null;
  private startedAt = 0;
  private firstAudioAt = 0;
  private lastAudioAt = 0;
  private settled = false;
  private tokenUsage?: TtsTokenUsage;
  private taskStarted = false;
  private textSubmissions = 0;
  private cancelRequested = false;
  private connectTimeout: ReturnType<typeof setTimeout> | null = null;
  private inactivityTimeout: ReturnType<typeof setTimeout> | null = null;
  private cancelTimeout: ReturnType<typeof setTimeout> | null = null;
  private resolveStarted!: () => void;
  private rejectStarted!: (error: Error) => void;
  private resolveFinished!: () => void;
  private rejectFinished!: (error: Error) => void;
  private readonly started = new Promise<void>((resolve, reject) => {
    this.resolveStarted = resolve;
    this.rejectStarted = reject;
  });
  private readonly finished = new Promise<void>((resolve, reject) => {
    this.resolveFinished = resolve;
    this.rejectFinished = reject;
  });

  constructor(private readonly options: QwenWebSocketOptions) {
    // `finished` may reject before `finish()` gets a chance to await it (for
    // example, when the provider closes during startup or cancellation). Mark
    // that rejection handled now while preserving the original rejection for
    // the eventual caller, so one failed upstream task cannot terminate Node.
    void this.finished.catch(() => undefined);
  }

  async start(): Promise<void> {
    this.startedAt = performance.now();
    const factory = this.options.factory ?? ((url, init) => {
      const NodeWebSocket = WebSocket as unknown as new (target: string, options: WebSocketInit) => WebSocket;
      return new NodeWebSocket(url, init);
    });
    const socket = factory(this.options.url, {
      headers: {
        authorization: `Bearer ${this.options.apiKey}`,
        "user-agent": "Narrason/0.1",
      },
    });
    this.socket = socket;
    socket.binaryType = "arraybuffer";

    this.connectTimeout = setTimeout(
      () => this.fail(new RequestError("千问 WebSocket 连接或任务启动超时。", 504, "provider_error")),
      QwenWebSocketSynthesis.CONNECT_TIMEOUT_MS,
    );

    socket.addEventListener("open", () => {
      socket.send(JSON.stringify({
        header: { action: "run-task", task_id: this.taskId, streaming: "duplex" },
        payload: {
          task_group: "audio",
          task: "tts",
          function: "SpeechSynthesizer",
          model: this.options.model,
          parameters: {
            text_type: "PlainText",
            voice: this.options.voice,
            format: this.options.format,
            sample_rate: this.options.sampleRate,
            ...(this.options.format === "opus" ? { bit_rate: this.options.bitRateKbps } : {}),
            volume: this.options.volume,
            rate: this.options.rate,
            pitch: this.options.pitch,
            instruction: this.options.instruction,
            // Matches DashScope SpeechSynthesizer.call for single-input plain
            // text (including rich-language tags); we do not generate SSML.
            enable_ssml: this.options.singleInput === true,
          },
          input: {},
        },
      }));
    }, { once: true });

    socket.addEventListener("message", (event) => this.handleMessage(event));
    socket.addEventListener("error", () => this.fail(new RequestError("千问 WebSocket 连接失败。", 502, "provider_error")));
    socket.addEventListener("close", () => {
      if (!this.settled) this.fail(new RequestError("千问 WebSocket 在合成完成前关闭。", 502, "provider_error"));
    });

    await this.started;
  }

  sendText(text: string): void {
    if (!this.socket || this.socket.readyState !== WebSocket.OPEN) throw new RequestError("千问 WebSocket 尚未就绪。", 502, "provider_error");
    if (this.options.singleInput && (this.textSubmissions > 0 || Array.from(text).length > 20_000)) {
      throw new RequestError("单向流式仅允许一次提交，完整口播稿不能超过 20,000 字符。", 400, "invalid_request_error");
    }
    this.textSubmissions += 1;
    this.socket.send(JSON.stringify({
      header: { action: "continue-task", task_id: this.taskId, streaming: "duplex" },
      payload: { input: { text } },
    }));
    this.noteActivity();
  }

  async finish(): Promise<QwenWebSocketResult> {
    if (!this.socket || this.socket.readyState !== WebSocket.OPEN) throw new RequestError("千问 WebSocket 尚未就绪。", 502, "provider_error");
    this.socket.send(JSON.stringify({
      header: { action: "finish-task", task_id: this.taskId, streaming: "duplex" },
      payload: { input: {} },
    }));
    this.noteActivity();
    await this.finished;
    if (!this.chunks.length) throw new RequestError("千问 WebSocket 没有返回音频。", 502, "provider_error");
    return {
      bytes: Buffer.concat(this.chunks),
      ...(this.tokenUsage ? { tokenUsage: this.tokenUsage } : {}),
      totalMs: elapsedMs(this.startedAt),
      audioTransferMs: this.firstAudioAt ? Math.max(0, Math.round(this.lastAudioAt - this.firstAudioAt)) : 0,
      firstAudioMs: this.firstAudioAt ? Math.max(0, Math.round(this.firstAudioAt - this.startedAt)) : 0,
    };
  }

  async abort(): Promise<void> {
    if (this.settled) return;
    if (!this.cancelRequested) {
      this.cancelRequested = true;
      this.clearTimeouts();
      if (this.taskStarted && this.socket?.readyState === WebSocket.OPEN) {
        try {
          this.socket.send(JSON.stringify({
            header: { action: "finish-task", task_id: this.taskId, streaming: "duplex" },
            payload: { input: { directive: "cancel" } },
          }));
          this.cancelTimeout = setTimeout(
            () => this.fail(new RequestError("千问 WebSocket 取消任务确认超时。", 504, "request_cancelled")),
            QwenWebSocketSynthesis.CANCEL_ACK_TIMEOUT_MS,
          );
        } catch {
          this.fail(new RequestError("语音生成已取消。", 499, "request_cancelled"));
        }
      } else {
        this.fail(new RequestError("语音生成已取消。", 499, "request_cancelled"));
      }
    }
    try { await this.finished; }
    catch { /* Cancellation has already been reported through the caller signal. */ }
  }

  private handleMessage(event: MessageEvent): void {
    if (typeof event.data !== "string") {
      const bytes = toBuffer(event.data);
      if (!bytes.length) return;
      const now = performance.now();
      if (!this.firstAudioAt) {
        this.firstAudioAt = now;
        this.options.onAudioStart?.();
      }
      this.lastAudioAt = now;
      this.noteActivity();
      this.chunks.push(bytes);
      this.options.onAudioChunk?.(bytes);
      return;
    }

    let payload: ServerEvent;
    try { payload = JSON.parse(event.data) as ServerEvent; }
    catch { return; }
    if (payload.header?.task_id && payload.header.task_id !== this.taskId) return;
    // Usage is a request-to-date snapshot; do not sum sentence and final events.
    // Usage is a request-to-date snapshot; do not sum sentence and final events.
    if (["result-generated", "task-finished"].includes(payload.header?.event ?? "")) {
      const usage = payload.payload?.usage;
      if (usage && [usage.input_tokens, usage.output_tokens].every((value) => typeof value === "number" && Number.isSafeInteger(value) && value >= 0)) {
        const inputTokens = usage.input_tokens as number;
        const outputTokens = usage.output_tokens as number;
        this.tokenUsage = { inputTokens, outputTokens, totalTokens: inputTokens + outputTokens };
      }
    }
    if (payload.header?.event === "task-started") {
      this.taskStarted = true;
      this.clearConnectTimeout();
      this.noteActivity();
      this.resolveStarted();
      return;
    }
    if (payload.header?.event === "task-finished") {
      this.settled = true;
      this.clearTimeouts();
      this.resolveFinished();
      this.socket?.close();
      return;
    }
    if (payload.header?.event === "task-failed") {
      const message = payload.header.error_message || payload.header.error_code || "千问 WebSocket 合成失败。";
      const quotaSignal = [payload.header.error_code, payload.header.error_message].filter(Boolean).join(" ");
      this.fail(/allocated\s+quota\s+exceeded|insufficient[_\s-]*quota|token[-\s]?plan[^\n]{0,160}quota[^\n]{0,80}(?:exhausted|用尽)/iu.test(quotaSignal)
        ? new RequestError(`Token Plan 套餐额度已用尽：${message.slice(0, 500)}`, 429, "allocated_quota_exceeded")
        : /AccessDenied\.Unpurchased|access\s+to\s+model\s+denied[^\n]{0,160}(?:unpurchase|eligible)/iu.test(quotaSignal)
          ? new RequestError(`Token Plan 无权使用当前模型：${message.slice(0, 500)}`, 403, "token_plan_unpurchased")
        : new RequestError(`千问 WebSocket 合成失败：${message.slice(0, 500)}`, 502, "provider_error"));
    }
  }

  private fail(error: Error): void {
    if (this.settled) return;
    this.settled = true;
    this.clearTimeouts();
    this.rejectStarted(error);
    this.rejectFinished(error);
    this.socket?.close();
  }

  private noteActivity(): void {
    this.clearConnectTimeout();
    if (this.inactivityTimeout) clearTimeout(this.inactivityTimeout);
    this.inactivityTimeout = setTimeout(
      () => this.fail(new RequestError("千问 WebSocket 长时间没有音频或协议活动。", 504, "provider_error")),
      QwenWebSocketSynthesis.INACTIVITY_TIMEOUT_MS,
    );
  }

  private clearConnectTimeout(): void {
    if (this.connectTimeout) clearTimeout(this.connectTimeout);
    this.connectTimeout = null;
  }

  private clearTimeouts(): void {
    this.clearConnectTimeout();
    if (this.inactivityTimeout) clearTimeout(this.inactivityTimeout);
    this.inactivityTimeout = null;
    if (this.cancelTimeout) clearTimeout(this.cancelTimeout);
    this.cancelTimeout = null;
  }
}

function toBuffer(value: unknown): Buffer {
  if (value instanceof ArrayBuffer) return Buffer.from(value);
  if (ArrayBuffer.isView(value)) return Buffer.from(value.buffer, value.byteOffset, value.byteLength);
  if (Buffer.isBuffer(value)) return value;
  return Buffer.alloc(0);
}

function elapsedMs(startedAt: number): number {
  return Math.max(0, Math.round(performance.now() - startedAt));
}
