import { App, FuzzySuggestModal, MarkdownView, Notice, Plugin, PluginSettingTab, requestUrl, Setting, setIcon } from "obsidian";
import {
  TerminalHistoryCapture,
  type TerminalHistoryEntry,
  buildSpeechRequest,
  AUTO_PERSONA_ID,
  AUTO_PERSONA_NAME,
  choiceLabel,
  COMPRESSION_OPTIONS,
  DEFAULT_COMPRESSION_RATIO,
  DEFAULT_SELECTED_COMPRESSION,
  DEFAULT_SELECTED_SPEED,
  DEFAULT_SPEED,
  defaultPersonaID,
  PCM16StreamModel,
  SPEED_OPTIONS,
  streamURL,
  TERMINAL_CONTRACT,
  TerminalRunInformation,
  type TerminalProgress,
  type TerminalStreamMessage,
} from "../../../terminal-core/typescript/terminal-core";

export { buildSpeechRequest };

const DEFAULT_SERVER_ADDRESS = "http://127.0.0.1:17831";

interface NarrasonPluginSettings {
  serverAddress: string;
}

interface NarrasonPersona {
  id: string;
  name: string;
  language?: { targetRatio?: number };
  voice?: { speed?: number };
}

interface NarrasonConfig {
  activePersonaId: string;
  personas: NarrasonPersona[];
}

interface NarrasonConfigResponse {
  config?: NarrasonConfig;
  activePersonaId?: string;
  personas?: NarrasonPersona[];
}

type PlayerStatus = "idle" | "connecting" | "generating" | "playing" | "paused" | "done" | "error";

interface PlayerState {
  status: PlayerStatus;
  message: string;
  currentTime: number;
  duration: number;
}

const DEFAULT_SETTINGS: NarrasonPluginSettings = { serverAddress: DEFAULT_SERVER_ADDRESS };

export function normalizeServerAddress(value: string): string {
  const trimmed = value.trim();
  if (!trimmed) return DEFAULT_SERVER_ADDRESS;
  return trimmed.replace(/\/+$/u, "");
}

class PcmStreamPlayer {
  private readonly context: AudioContext;
  private readonly processor: ScriptProcessorNode;
  private readonly chunks: Float32Array[] = [];
  private readonly progressTimer: number;
  private readonly pcm: PCM16StreamModel;
  private cursorSamples = 0;
  private chunkIndex = 0;
  private chunkOffset = 0;
  private complete = false;
  private ended = false;

  constructor(
    private readonly sampleRate: number,
    private readonly onProgress: (currentTime: number, duration: number) => void,
    private readonly onEnded: () => void,
  ) {
    this.pcm = new PCM16StreamModel(sampleRate);
    this.context = new AudioContext({ sampleRate });
    this.processor = this.context.createScriptProcessor(4096, 0, 1);
    this.processor.onaudioprocess = (event) => this.render(event.outputBuffer.getChannelData(0));
    this.processor.connect(this.context.destination);
    this.progressTimer = window.setInterval(() => this.reportProgress(), 200);
  }

  async start(): Promise<void> {
    await this.context.resume();
  }

  append(bytes: ArrayBuffer): void {
    const samples = this.pcm.append(bytes);
    if (!samples.length) return;
    this.chunks.push(samples);
    this.reportProgress();
  }

  markComplete(): void {
    this.complete = true;
    this.pcm.finish();
    this.finishIfNeeded();
  }

  async pause(): Promise<void> {
    await this.context.suspend();
    this.reportProgress();
  }

  async resume(): Promise<void> {
    await this.context.resume();
  }

  seekTo(seconds: number): void {
    const target = Math.round(Math.max(0, Math.min(this.duration, seconds)) * this.sampleRate);
    this.cursorSamples = target;
    this.chunkIndex = 0;
    this.chunkOffset = target;
    while (this.chunkIndex < this.chunks.length && this.chunkOffset >= this.chunks[this.chunkIndex].length) {
      this.chunkOffset -= this.chunks[this.chunkIndex].length;
      this.chunkIndex += 1;
    }
    this.ended = false;
    this.reportProgress();
  }

  seekBy(seconds: number): void {
    this.seekTo(this.currentTime + seconds);
  }

  stop(): void {
    window.clearInterval(this.progressTimer);
    this.processor.disconnect();
    this.processor.onaudioprocess = null;
    void this.context.close();
  }

  get currentTime(): number {
    return this.cursorSamples / this.sampleRate;
  }

  get duration(): number {
    return this.pcm.duration;
  }

  private render(output: Float32Array): void {
    output.fill(0);
    let outputOffset = 0;
    while (outputOffset < output.length && this.chunkIndex < this.chunks.length) {
      const chunk = this.chunks[this.chunkIndex];
      const available = chunk.length - this.chunkOffset;
      const count = Math.min(available, output.length - outputOffset);
      output.set(chunk.subarray(this.chunkOffset, this.chunkOffset + count), outputOffset);
      outputOffset += count;
      this.chunkOffset += count;
      this.cursorSamples += count;
      if (this.chunkOffset >= chunk.length) {
        this.chunkIndex += 1;
        this.chunkOffset = 0;
      }
    }
    this.finishIfNeeded();
  }

  private finishIfNeeded(): void {
    if (!this.complete || this.cursorSamples < this.pcm.samples || this.ended) return;
    this.ended = true;
    queueMicrotask(this.onEnded);
  }

  private reportProgress(): void {
    this.onProgress(this.currentTime, this.duration);
  }
}

export default class NarrasonObsidianPlugin extends Plugin {
  settings: NarrasonPluginSettings = DEFAULT_SETTINGS;
  private actions = new WeakMap<MarkdownView, HTMLElement>();
  private activeView: MarkdownView | null = null;
  private toolbarEl: HTMLElement | null = null;
  private toolbarActionEl: HTMLElement | null = null;
  private toolbarPauseEl: HTMLElement | null = null;
  private toolbarTimeEl: HTMLElement | null = null;
  private toolbarCharacterCountsEl: HTMLElement | null = null;
  private toolbarCharacterIconEl: HTMLElement | null = null;
  private toolbarTimeIconEl: HTMLElement | null = null;
  private toolbarProgressEl: HTMLElement | null = null;
  private toolbarMenuEl: HTMLElement | null = null;
  private toolbarVoiceSelectEl: HTMLSelectElement | null = null;
  private toolbarVoiceDisplayEl: HTMLElement | null = null;
  private toolbarSpeedSelectEl: HTMLSelectElement | null = null;
  private toolbarSpeedDisplayEl: HTMLElement | null = null;
  private toolbarRatioSelectEl: HTMLSelectElement | null = null;
  private toolbarRatioDisplayEl: HTMLElement | null = null;
  private toolbarExpanded = false;
  private toolbarMenuOpen = false;
  private actionLongPressTimer: number | null = null;
  private suppressNextActionClick = false;
  private requestRunId = 0;
  private narrationSocket: WebSocket | null = null;
  private pauseTimeout: number | null = null;
  private pcmPlayer: PcmStreamPlayer | null = null;
  private personas: NarrasonPersona[] = [];
  private activePersonaId = "";
  private selectedPersonaId: string = AUTO_PERSONA_ID;
  private requestSpeed: number | null = DEFAULT_SELECTED_SPEED;
  private requestRatio: number | null = DEFAULT_SELECTED_COMPRESSION;
  private state: PlayerState = { status: "idle", message: "准备朗读", currentTime: 0, duration: 0 };
  private readonly runInformation = new TerminalRunInformation();

  async onload() {
    this.settings = { ...DEFAULT_SETTINGS, ...(await this.loadData() as Partial<NarrasonPluginSettings> | null) };
    this.settings.serverAddress = normalizeServerAddress(this.settings.serverAddress);
    this.addSettingTab(new NarrasonSettingTab(this.app, this));
    this.addCommand({ id: "narration-history", name: "历史记录：播放已保存的讲述", callback: () => { void this.openHistory(); } });
    this.addRibbonIcon("history", "Narrason 历史记录", () => { void this.openHistory(); });
    this.addCommand({
      id: "narrate-current-note",
      name: "朗读当前笔记",
      checkCallback: (checking) => {
        const view = this.app.workspace.getActiveViewOfType(MarkdownView);
        if (!view) return false;
        if (!checking) void this.handlePrimaryAction(view);
        return true;
      }
    });
    this.registerEvent(this.app.workspace.on("active-leaf-change", () => this.installHeaderActions()));
    this.registerEvent(this.app.workspace.on("layout-change", () => this.installHeaderActions()));
    this.registerEvent(this.app.workspace.on("file-open", () => this.installHeaderActions()));
    this.registerDomEvent(document, "pointerdown", (event) => this.closeMenuOnOutsidePointer(event));
    this.registerDomEvent(window, "resize", () => this.positionToolbarMenu());
    this.installHeaderActions();
    void this.refreshServiceConfig(false);
  }

  onunload() {
    this.stopAndClose();
    this.toolbarEl?.remove();
    for (const leaf of this.app.workspace.getLeavesOfType("markdown")) {
      if (leaf.view instanceof MarkdownView) this.actions.get(leaf.view)?.remove();
    }
  }

  async saveSettings() {
    this.settings.serverAddress = normalizeServerAddress(this.settings.serverAddress);
    await this.saveData(this.settings);
  }

  async testConnection(): Promise<{ ok: boolean; message: string }> {
    try {
      const base = normalizeServerAddress(this.settings.serverAddress);
      const health = await requestUrl({ url: `${base}/health`, method: "GET", throw: false });
      if (health.status < 200 || health.status >= 300) return { ok: false, message: `服务返回 ${health.status}` };
      const refreshed = await this.refreshServiceConfig(true);
      return refreshed ? { ok: true, message: `已连接，发现 ${this.personas.length} 个讲述人格` } : { ok: false, message: "服务可访问，但配置读取失败" };
    } catch (error) {
      return { ok: false, message: humanError(error) };
    }
  }

  private installHeaderActions() {
    for (const leaf of this.app.workspace.getLeavesOfType("markdown")) {
      if (!(leaf.view instanceof MarkdownView)) continue;
      const existing = this.actions.get(leaf.view);
      if (existing?.isConnected) continue;
      const view = leaf.view;
      // Older plugin builds left their header action behind on reload.
      view.containerEl.querySelectorAll(".narrason-player-action-plugin, .narrason-player-toolbar").forEach((element) => element.remove());
      const action = view.addAction("audio-lines", "用 Narrason 朗读", () => {
        if (this.suppressNextActionClick) {
          this.suppressNextActionClick = false;
          return;
        }
        void this.handlePrimaryAction(view);
      });
      action.addClass("narrason-player-action");
      action.addClass("narrason-player-action-plugin");
      action.empty();
      const mark = action.createSpan({ cls: "narrason-player-mark", attr: { "aria-hidden": "true" } });
      const markURL = this.narrasonMarkURL();
      const templateURL = this.narrasonMenuBarTemplateURL();
      if (markURL && templateURL) {
        mark.style.setProperty("--narrason-mark-url", `url("${markURL}")`);
        mark.style.setProperty("--narrason-template-url", `url("${templateURL}")`);
      } else {
        mark.remove();
        setIcon(action, "audio-lines");
      }
      action.ariaLabel = "单击开始或结束朗读，右键设置本次讲述";
      action.removeAttribute("title");
      action.oncontextmenu = (event) => {
        event.preventDefault();
        event.stopPropagation();
        void this.openToolbarSettings(view);
      };
      action.addEventListener("touchstart", () => {
        if (this.actionLongPressTimer !== null) window.clearTimeout(this.actionLongPressTimer);
        this.actionLongPressTimer = window.setTimeout(() => {
          this.suppressNextActionClick = true;
          void this.openToolbarSettings(view);
          window.setTimeout(() => { this.suppressNextActionClick = false; }, 700);
        }, 550);
      }, { passive: true });
      const clearLongPress = () => {
        if (this.actionLongPressTimer !== null) window.clearTimeout(this.actionLongPressTimer);
        this.actionLongPressTimer = null;
      };
      action.addEventListener("touchend", clearLongPress);
      action.addEventListener("touchmove", clearLongPress);
      action.addEventListener("touchcancel", clearLongPress);
      this.actions.set(view, action);
    }
  }

  private async handlePrimaryAction(view: MarkdownView) {
    const hasActiveNarration = this.narrationSocket !== null
      || this.state.status === "connecting"
      || this.state.status === "generating"
      || this.state.status === "playing"
      || this.state.status === "paused";
    if (hasActiveNarration) {
      const isCurrentNote = this.activeView === view;
      this.stopAndClose();
      if (isCurrentNote) return;
    }
    await this.startNarration(view);
  }

  private async startNarration(view: MarkdownView) {
    const input = view.editor.getValue().trim();
    if (!input) {
      new Notice("当前笔记没有可朗读的正文。");
      return;
    }
    const runId = ++this.requestRunId;
    this.runInformation.begin(input.length);
    this.activeView = view;
    this.toolbarExpanded = true;
    this.ensurePlayerToolbar();
    this.updateState({ status: "connecting", message: "连接 Narrason", currentTime: 0, duration: 0 });
    try {
      if (!this.personas.length && !(await this.refreshServiceConfig(true))) throw new Error("无法读取 Narrason 的讲述人格配置。");
      if (runId !== this.requestRunId) return;
      const persona = this.selectedPersonaId === AUTO_PERSONA_ID
        ? { id: AUTO_PERSONA_ID, name: AUTO_PERSONA_NAME }
        : this.personas.find((item) => item.id === this.selectedPersonaId) ?? this.personas.find((item) => item.id === defaultPersonaID(this.personas, this.activePersonaId));
      if (!persona) throw new Error("Narrason 尚未配置可用的讲述人格。");
      const speed = this.requestSpeed;
      const ratio = this.requestRatio;
      this.resetRequestOverrides();
      this.updateState({ status: "generating", message: `正在生成 · ${persona.name}`, currentTime: 0, duration: 0 });
      await this.requestNarration(input, persona.id, speed, ratio, runId);
    } catch (error) {
      if (runId !== this.requestRunId) return;
      const message = humanError(error);
      this.updateState({ status: "error", message, currentTime: 0, duration: 0 });
      new Notice(`Narrason：${message}`);
    }
  }

  private togglePause() {
    if (!this.pcmPlayer) return;
    if (this.state.status === "paused") {
      this.clearPauseTimeout();
      void this.pcmPlayer.resume();
      this.updateState({ ...this.state, status: "playing", message: "正在播放" });
    } else {
      void this.pcmPlayer.pause();
      this.updateState({ ...this.state, status: "paused", message: "已暂停" });
      this.schedulePauseTimeout();
    }
  }

  private stopAndClose() {
    this.requestRunId += 1;
    this.clearPauseTimeout();
    this.narrationSocket?.close(1000, "user_cancelled");
    this.narrationSocket = null;
    this.releaseAudio();
    this.toolbarExpanded = false;
    this.toolbarMenuOpen = false;
    this.state = { status: "idle", message: "准备朗读", currentTime: 0, duration: 0 };
    this.toolbarEl?.remove();
    this.toolbarEl = null;
    this.toolbarActionEl?.removeClass("is-playing");
    this.toolbarActionEl?.removeClass("is-working");
    this.toolbarActionEl?.removeClass("is-narrating");
    this.toolbarActionEl = null;
  }

  private schedulePauseTimeout() {
    this.clearPauseTimeout();
    // A completed PCM archive is local playback; only an in-flight stream needs
    // a timeout so it does not keep server synthesis running indefinitely.
    if (!this.narrationSocket) return;
    this.pauseTimeout = window.setTimeout(() => {
      if (this.state.status !== "paused" || !this.narrationSocket) return;
      this.requestRunId += 1;
      this.narrationSocket.close(1000, "pause_timeout");
      this.narrationSocket = null;
      this.releaseAudio();
      this.updateState({ status: "idle", message: "暂停超时，已停止", currentTime: 0, duration: 0 });
    }, TERMINAL_CONTRACT.pauseTimeoutMs);
  }

  private clearPauseTimeout() {
    if (this.pauseTimeout !== null) window.clearTimeout(this.pauseTimeout);
    this.pauseTimeout = null;
  }

  private releaseAudio() {
    this.pcmPlayer?.stop();
    this.pcmPlayer = null;
  }

  private get historyDirectory(): string { return `${this.app.vault.configDir}/plugins/${this.manifest.id}/history`; }

  private async saveHistory(entry: TerminalHistoryEntry, pcm: ArrayBuffer): Promise<void> {
    const adapter = this.app.vault.adapter;
    const directory = this.historyDirectory;
    if (!await adapter.exists(directory)) await adapter.mkdir(directory);
    const base = `${directory}/${entry.id}`;
    await adapter.mkdir(base);
    // Metadata is the commit marker: incomplete audio never appears in the list.
    await adapter.writeBinary(`${base}/audio.pcm`, pcm);
    await adapter.write(`${base}/script.txt`, entry.script);
    await adapter.write(`${base}/record.json`, JSON.stringify(entry));
  }

  private async openHistory(): Promise<void> {
    try {
      const adapter = this.app.vault.adapter;
      const entries: TerminalHistoryEntry[] = [];
      if (await adapter.exists(this.historyDirectory)) {
        for (const folder of (await adapter.list(this.historyDirectory)).folders) {
          try {
            const entry = JSON.parse(await adapter.read(`${folder}/record.json`)) as TerminalHistoryEntry;
            if (/^[a-zA-Z0-9-]+$/.test(entry.id) && entry.sampleRate > 0 && typeof entry.script === "string" && typeof entry.title === "string") entries.push(entry);
          } catch { /* Ignore corrupt metadata without hiding other recordings. */ }
        }
      }
      entries.sort((a, b) => b.createdAt.localeCompare(a.createdAt));
      new HistoryModal(this.app, entries, entry => { void this.replayHistory(entry); }).open();
    } catch (error) { new Notice(`历史读取失败：${humanError(error)}`); }
  }

  private async replayHistory(entry: TerminalHistoryEntry): Promise<void> {
    const view = this.app.workspace.getActiveViewOfType(MarkdownView);
    if (!view) { new Notice("请先打开一篇笔记以显示播放器"); return; }
    this.stopAndClose();
    const runId = this.requestRunId;
    try {
      const pcm = await this.app.vault.adapter.readBinary(`${this.historyDirectory}/${entry.id.toLowerCase()}/audio.pcm`);
      if (runId !== this.requestRunId) return;
      if (!pcm.byteLength || pcm.byteLength % 2) throw new Error("历史音频不完整");
      this.activeView = view;
      this.toolbarExpanded = true;
      this.runInformation.begin(entry.inputChars);
      this.runInformation.complete({ text_stats: entry.statistics, display_title: entry.title });
      this.pcmPlayer = new PcmStreamPlayer(entry.sampleRate,
        (currentTime, duration) => {
          if (runId === this.requestRunId) this.updateState({ ...this.state, currentTime, duration });
        },
        () => {
          if (runId === this.requestRunId) this.updateState({ ...this.state, status: "done", message: "播放完成" });
        });
      this.pcmPlayer.append(pcm);
      this.pcmPlayer.markComplete();
      this.ensurePlayerToolbar();
      this.updateState({ status: "playing", message: entry.title, currentTime: 0, duration: this.pcmPlayer.duration });
      await this.pcmPlayer.start();
    } catch (error) {
      if (runId === this.requestRunId) { this.stopAndClose(); new Notice(`历史播放失败：${humanError(error)}`); }
    }
  }

  private requestNarration(input: string, personaId: string, speed: number | null, ratio: number | null, runId: number): Promise<void> {
    const capture = new TerminalHistoryCapture();
    const url = streamURL(normalizeServerAddress(this.settings.serverAddress));
    return new Promise<void>((resolve, reject) => {
      const socket = new WebSocket(url);
      let settled = false;
      let receivedAudio = false;
      const finish = (error?: Error) => {
        if (settled) return;
        settled = true;
        if (this.narrationSocket === socket) this.narrationSocket = null;
        if (error) reject(error);
        else resolve();
      };
      this.narrationSocket = socket;
      socket.binaryType = "arraybuffer";
      socket.onopen = () => socket.send(JSON.stringify(buildSpeechRequest(input, personaId, speed, ratio)));
      socket.onmessage = (event) => {
        if (runId !== this.requestRunId || settled) return;
        if (typeof event.data !== "string") {
          if (event.data instanceof ArrayBuffer && this.pcmPlayer && runId === this.requestRunId) {
            capture.append(event.data);
            this.pcmPlayer.append(event.data);
            if (!receivedAudio) {
              receivedAudio = true;
              this.updateState({ status: "playing", message: "正在实时播放", currentTime: 0, duration: this.pcmPlayer.duration });
            }
          }
          return;
        }
        try {
          const message = JSON.parse(event.data) as TerminalStreamMessage;
          if (message.type === "accepted") {
            if (message.format !== TERMINAL_CONTRACT.audio.format || !Number.isFinite(message.sample_rate) || !message.sample_rate) throw new Error("Narrason 没有接受 PCM 实时音频。");
            capture.sampleRate = message.sample_rate;
            this.releaseAudio();
            this.pcmPlayer = new PcmStreamPlayer(
              message.sample_rate,
              (currentTime, duration) => {
                if (runId !== this.requestRunId || (this.state.status !== "playing" && this.state.status !== "paused")) return;
                this.updateState({ ...this.state, currentTime, duration });
              },
              () => {
                if (runId !== this.requestRunId) return;
                const duration = this.pcmPlayer?.duration ?? this.state.duration;
                this.updateState({ status: "done", message: "播放完成", currentTime: duration, duration });
              },
            );
            void this.pcmPlayer.start();
          }
          if (message.type === "progress" && this.narrationSocket === socket && !receivedAudio) {
            if (message.stage && Number.isFinite(message.current) && Number.isFinite(message.total) && Number.isFinite(message.elapsedMs)) {
              this.runInformation.progress = {
                stage: message.stage,
                current: message.current ?? 0,
                total: message.total ?? 0,
                elapsedMs: message.elapsedMs ?? 0,
                textStats: message.textStats ?? message.text_stats,
              } satisfies TerminalProgress;
            }
            this.updateState({ ...this.state, status: "generating", message: progressMessage(message.stage, message.current, message.total) });
          }
          if (message.type === "script" && message.text) capture.script += message.text;
          if (message.display_title) capture.title = message.display_title;
          if (message.type === "error") finish(new Error(message.error?.message ?? "Narrason 生成失败。"));
          if (message.type === "completed") {
            this.runInformation.complete(message);
            try {
              const pcm = capture.finish();
              const entry: TerminalHistoryEntry = {
                id: crypto.randomUUID(), createdAt: new Date().toISOString().replace(/\.\d{3}Z$/, "Z"),
                title: capture.title || capture.script.slice(0, 36) || "讲述", script: capture.script,
                sampleRate: capture.sampleRate, voice: message.persona ?? personaId,
                speed: message.effective_speed ?? speed ?? this.personas.find((item) => item.id === message.persona)?.voice?.speed ?? DEFAULT_SPEED,
                compression: message.effective_compression ?? message.text_stats?.targetRatio ?? ratio ?? DEFAULT_COMPRESSION_RATIO,
                inputChars: input.length, statistics: message.text_stats ?? message.textStats,
              };
              void this.saveHistory(entry, pcm).catch(error => new Notice(`已生成，但历史保存失败：${humanError(error)}`));
            } catch (error) { new Notice(`已生成，但历史保存失败：${humanError(error)}`); }
            this.pcmPlayer?.markComplete();
            this.renderPlayerToolbar();
            finish();
          }
        } catch (error) {
          finish(error instanceof Error ? error : new Error("Narrason 返回了无法解析的状态消息。"));
        }
      };
      socket.onerror = () => finish(new Error("无法连接 Narrason 服务。"));
      socket.onclose = () => {
        if (!settled) finish(new Error("Narrason 请求已取消。"));
      };
    });
  }

  private async openToolbarSettings(view: MarkdownView) {
    this.activeView = view;
    this.toolbarMenuOpen = true;
    this.ensurePlayerToolbar();
    await this.refreshServiceConfig(false);
    this.renderPersonaOptions();
    this.renderPlayerToolbar();
    this.positionToolbarMenu();
  }

  private closeMenuOnOutsidePointer(event: PointerEvent) {
    if (!this.toolbarMenuOpen) return;
    const target = event.target instanceof Node ? event.target : null;
    if (target && (this.toolbarEl?.contains(target) || this.toolbarActionEl?.contains(target))) return;
    this.toolbarMenuOpen = false;
    if (!this.toolbarExpanded) {
      this.toolbarEl?.remove();
      this.toolbarEl = null;
      return;
    }
    this.renderPlayerToolbar();
  }

  private async refreshServiceConfig(showError: boolean): Promise<boolean> {
    try {
      const response = await requestUrl({ url: `${normalizeServerAddress(this.settings.serverAddress)}/api/config`, method: "GET", throw: false });
      if (response.status < 200 || response.status >= 300) throw new Error(`配置接口返回 ${response.status}`);
      const payload = response.json as NarrasonConfigResponse;
      const config = payload.config ?? payload as NarrasonConfig;
      if (!config || !Array.isArray(config.personas) || !config.personas.length) throw new Error("服务没有返回可用的讲述人格。");
      this.personas = config.personas;
      this.activePersonaId = config.activePersonaId;
      if (this.selectedPersonaId !== AUTO_PERSONA_ID && !this.personas.some((item) => item.id === this.selectedPersonaId)) {
        this.resetRequestOverrides();
      }
      this.renderPersonaOptions();
      return true;
    } catch (error) {
      if (showError) new Notice(`Narrason：${humanError(error)}`);
      return false;
    }
  }

  private narrasonMarkURL(): string | null {
    const directory = this.manifest.dir;
    return directory ? this.app.vault.adapter.getResourcePath(`${directory}/narrason-mark.png`) : null;
  }

  private narrasonMenuBarTemplateURL(): string | null {
    const directory = this.manifest.dir;
    return directory ? this.app.vault.adapter.getResourcePath(`${directory}/NarrasonMenuBarTemplate.png`) : null;
  }

  private ensurePlayerToolbar() {
    const view = this.activeView ?? this.app.workspace.getActiveViewOfType(MarkdownView);
    if (!view) return;
    this.installHeaderActions();
    const action = this.actions.get(view);
    if (!action?.parentElement) return;
    if (this.toolbarEl?.isConnected && this.toolbarActionEl === action) return;
    this.toolbarEl?.remove();
    this.toolbarActionEl = action;
    this.toolbarEl = createDiv({ cls: "narrason-player-toolbar" });
    action.parentElement.insertBefore(this.toolbarEl, action);
    const controls = this.toolbarEl.createDiv({ cls: "narrason-player-controls" });
    const metadata = controls.createDiv({ cls: "narrason-player-meta" });
    const characterMeta = createMetaItem(metadata, "list-check", "narrason-player-character-counts", "— → —", "输入与口播字数");
    this.toolbarCharacterIconEl = characterMeta.iconEl;
    this.toolbarCharacterCountsEl = characterMeta.valueEl;
    metadata.createSpan({ cls: "narrason-player-meta-divider", attr: { "aria-hidden": "true" } });
    const timeMeta = createMetaItem(metadata, "play", "narrason-player-time", "0:00 / 0:00", "播放时间");
    this.toolbarTimeIconEl = timeMeta.iconEl;
    this.toolbarTimeEl = timeMeta.valueEl;
    // Keep the progress as the capsule background; native ranges and transport
    // rows do not fit Obsidian's note header, especially on mobile.
    this.toolbarProgressEl = controls.createDiv({ cls: "narrason-player-progress" });
    this.toolbarProgressEl.setAttribute("aria-hidden", "true");
    this.toolbarPauseEl = this.toolbarTimeEl.parentElement;
    if (this.toolbarPauseEl) {
      this.toolbarPauseEl.setAttribute("role", "button");
      this.toolbarPauseEl.tabIndex = 0;
      this.toolbarPauseEl.onclick = () => this.togglePause();
      this.toolbarPauseEl.onkeydown = (event) => {
        if (event.key === "Enter" || event.key === " ") {
          event.preventDefault();
          this.togglePause();
        }
      };
    }
    this.toolbarMenuEl = this.toolbarEl.createDiv({ cls: "narrason-player-panel" });
    const options = this.toolbarMenuEl.createDiv({ cls: "narrason-player-options" });
    const menuControls = options.createDiv({ cls: "narrason-player-menu-controls" });
    const voice = createSelectControl(menuControls);
    this.toolbarVoiceDisplayEl = voice.displayEl;
    this.toolbarVoiceSelectEl = voice.selectEl;
    this.toolbarVoiceSelectEl.ariaLabel = "选择讲述人格";
    this.toolbarVoiceSelectEl.onchange = () => {
      this.selectedPersonaId = this.toolbarVoiceSelectEl?.value ?? this.selectedPersonaId;
      this.renderPlayerToolbar();
    };
    const speed = createSelectControl(menuControls);
    this.toolbarSpeedDisplayEl = speed.displayEl;
    this.toolbarSpeedSelectEl = speed.selectEl;
    addOptions(this.toolbarSpeedSelectEl, [["auto", AUTO_PERSONA_NAME], ...SPEED_OPTIONS.map((option) => [String(option.value), option.label] as [string, string])]);
    this.toolbarSpeedSelectEl.onchange = () => {
      this.requestSpeed = this.toolbarSpeedSelectEl?.value === "auto" ? null : Number(this.toolbarSpeedSelectEl?.value) || DEFAULT_SPEED;
      this.renderPlayerToolbar();
    };
    const ratio = createSelectControl(menuControls);
    this.toolbarRatioDisplayEl = ratio.displayEl;
    this.toolbarRatioSelectEl = ratio.selectEl;
    addOptions(this.toolbarRatioSelectEl, [["auto", AUTO_PERSONA_NAME], ...COMPRESSION_OPTIONS.map((option) => [String(option.value), option.label] as [string, string])]);
    this.toolbarRatioSelectEl.onchange = () => {
      this.requestRatio = this.toolbarRatioSelectEl?.value === "auto" ? null : Number(this.toolbarRatioSelectEl?.value) || DEFAULT_COMPRESSION_RATIO;
      this.renderPlayerToolbar();
    };
    this.renderPersonaOptions();
  }

  private resetRequestOverrides() {
    this.selectedPersonaId = AUTO_PERSONA_ID;
    this.requestSpeed = DEFAULT_SELECTED_SPEED;
    this.requestRatio = DEFAULT_SELECTED_COMPRESSION;
  }

  private renderPersonaOptions() {
    if (!this.toolbarVoiceSelectEl) return;
    this.toolbarVoiceSelectEl.replaceChildren();
    const automatic = document.createElement("option");
    automatic.value = AUTO_PERSONA_ID;
    automatic.text = AUTO_PERSONA_NAME;
    this.toolbarVoiceSelectEl.appendChild(automatic);
    for (const persona of this.personas) {
      const option = document.createElement("option");
      option.value = persona.id;
      option.text = persona.name;
      this.toolbarVoiceSelectEl.appendChild(option);
    }
    if (!this.personas.length) {
      const option = document.createElement("option");
      option.value = "";
      option.text = "未连接服务";
      this.toolbarVoiceSelectEl.appendChild(option);
    }
    this.toolbarVoiceSelectEl.value = this.selectedPersonaId;
  }

  private updateState(next: PlayerState) {
    this.state = next;
    this.ensurePlayerToolbar();
    this.renderPlayerToolbar();
  }

  private renderPlayerToolbar() {
    if (!this.toolbarEl || !this.toolbarPauseEl || !this.toolbarTimeEl || !this.toolbarCharacterCountsEl || !this.toolbarProgressEl || !this.toolbarVoiceSelectEl || !this.toolbarSpeedSelectEl || !this.toolbarRatioSelectEl) return;
    this.toolbarEl.toggleClass("is-visible", this.toolbarExpanded);
    this.toolbarEl.toggleClass("is-menu-open", this.toolbarMenuOpen);
    this.toolbarEl.toggleClass("is-menu-only", this.toolbarMenuOpen && !this.toolbarExpanded);
    this.toolbarEl.toggleClass("is-error", this.state.status === "error");
    this.toolbarActionEl?.toggleClass("is-playing", this.state.status === "playing");
    this.toolbarActionEl?.toggleClass("is-working", this.state.status === "connecting" || this.state.status === "generating");
    this.toolbarActionEl?.toggleClass("is-narrating", this.state.status === "connecting" || this.state.status === "generating" || this.state.status === "playing");
    this.toolbarTimeEl.setText(`${formatPlaybackTime(this.state.currentTime)} / ${formatPlaybackTime(this.state.duration)}`);
    this.toolbarCharacterCountsEl.setText(this.runInformation.characterCounts());
    if (this.toolbarCharacterIconEl) setIcon(this.toolbarCharacterIconEl, this.state.status === "connecting" || this.state.status === "generating" ? "list-plus" : "list-check");
    if (this.toolbarTimeIconEl) setIcon(this.toolbarTimeIconEl, this.state.status === "paused" ? "pause" : "play");
    const paused = this.state.status === "paused";
    this.toolbarPauseEl.ariaLabel = paused ? "继续播放" : "暂停播放";
    const progress = this.state.duration > 0 ? Math.max(0, Math.min(1, this.state.currentTime / this.state.duration)) : 0;
    this.toolbarProgressEl.style.width = `${progress * 100}%`;
    this.toolbarVoiceSelectEl.value = this.selectedPersonaId;
    this.toolbarSpeedSelectEl.value = this.requestSpeed === null ? "auto" : String(this.requestSpeed);
    this.toolbarRatioSelectEl.value = this.requestRatio === null ? "auto" : String(this.requestRatio);
    const persona = this.personas.find((item) => item.id === this.selectedPersonaId);
    const personaName = this.selectedPersonaId === AUTO_PERSONA_ID ? AUTO_PERSONA_NAME : persona?.name ?? "未连接";
    const speed = this.requestSpeed === null ? AUTO_PERSONA_NAME : choiceLabel(this.requestSpeed, SPEED_OPTIONS);
    const ratio = this.requestRatio === null ? AUTO_PERSONA_NAME : choiceLabel(this.requestRatio, COMPRESSION_OPTIONS);
    this.toolbarVoiceDisplayEl?.setText(personaName);
    this.toolbarVoiceSelectEl.title = this.selectedPersonaId === AUTO_PERSONA_ID ? "人物：自动匹配" : persona ? `人物：${persona.name}（ID：${persona.id}）` : "人物：未连接服务";
    this.toolbarSpeedDisplayEl?.setText(this.requestSpeed === null ? speed : `${speed}x`);
    this.toolbarSpeedSelectEl.title = `语速：${this.requestSpeed === null ? speed : `${speed}x`}`;
    this.toolbarRatioDisplayEl?.setText(this.requestRatio === null ? ratio : `${ratio}c`);
    this.toolbarRatioSelectEl.title = `文字压缩：${this.requestRatio === null ? ratio : `${ratio}c`}`;
    this.positionToolbarMenu();
  }

  private positionToolbarMenu() {
    if ((!this.toolbarExpanded && !this.toolbarMenuOpen) || !this.toolbarMenuEl || !this.toolbarActionEl || !this.toolbarEl) return;
    const owner = this.toolbarActionEl.closest(".view-header") ?? this.toolbarActionEl.parentElement;
    const ownerRect = owner?.getBoundingClientRect();
    const actionRect = this.toolbarActionEl.getBoundingClientRect();
    const toolbarRect = this.toolbarEl.getBoundingClientRect();
    const viewportWidth = document.documentElement.clientWidth || window.innerWidth;
    const minimumLeft = Math.max(8, (ownerRect?.left ?? 0) + 8);
    const maximumRight = Math.min(viewportWidth - 8, (ownerRect?.right ?? viewportWidth) - 8);
    const availableWidth = Math.max(0, maximumRight - minimumLeft);
    const panelWidth = Math.min(148, availableWidth);
    this.toolbarMenuEl.style.width = `${Math.round(panelWidth)}px`;
    const targetLeft = actionRect.right - panelWidth;
    const clampedLeft = Math.max(minimumLeft, Math.min(targetLeft, maximumRight - panelWidth));
    this.toolbarMenuEl.style.left = `${Math.round(clampedLeft - toolbarRect.left)}px`;
  }
}

class NarrasonSettingTab extends PluginSettingTab {
  private statusEl: HTMLElement | null = null;

  constructor(app: App, private readonly narrason: NarrasonObsidianPlugin) {
    super(app, narrason);
  }

  display(): void {
    const { containerEl } = this;
    containerEl.empty();
    const header = containerEl.createDiv({ cls: "narrason-settings-header" });
    header.createEl("h2", { text: "Narrason" });
    header.createDiv({ cls: "narrason-settings-subtitle", text: "把当前 Markdown 笔记交给你的 Narrason 服务完成口语化、人物表达与语音合成。" });
    this.statusEl = header.createDiv({ cls: "narrason-settings-save-status", text: "设置会自动保存" });
    const section = createSettingsSection(containerEl, "服务连接", "插件只保存 Narrason 的访问地址。模型、规则、人物和声音继续由 Narrason 统一管理。");
    new Setting(section)
      .setName("访问地址")
      .setDesc("本机可使用默认地址；在其他设备上请填写 Tailnet 内的 Tailscale Serve HTTPS 地址。")
      .addText((text) => {
        text.setPlaceholder(DEFAULT_SERVER_ADDRESS).setValue(this.narrason.settings.serverAddress).onChange(async (value) => {
          this.narrason.settings.serverAddress = normalizeServerAddress(value);
          await this.narrason.saveSettings();
          this.setStatus("已自动保存", true);
        });
        text.inputEl.addClass("narrason-server-address-input");
      });
    new Setting(section)
      .setName("连接测试")
      .setDesc("检查服务状态，并读取可用的讲述人格。")
      .addButton((button) => button.setButtonText("测试连接").setCta().onClick(async () => {
        button.setDisabled(true).setButtonText("正在连接…");
        this.setStatus("正在检查 Narrason…", false);
        const result = await this.narrason.testConnection();
        this.setStatus(result.message, result.ok);
        button.setDisabled(false).setButtonText("测试连接");
      }));
    section.createDiv({ cls: "narrason-settings-note", text: "没有 API Key、模型或音色配置项。点击笔记标题栏的声波图标即可朗读；右键或长按图标可选择本次使用的人物、压缩比例和语速。" });
  }

  private setStatus(message: string, success: boolean) {
    this.statusEl?.setText(message);
    this.statusEl?.toggleClass("is-saved", success);
  }
}

function createSettingsSection(parent: HTMLElement, title: string, description: string): HTMLElement {
  const section = parent.createDiv({ cls: "narrason-settings-section" });
  const heading = section.createDiv({ cls: "narrason-settings-section-heading" });
  heading.createEl("h3", { text: title });
  heading.createDiv({ cls: "narrason-settings-section-description", text: description });
  return section;
}

function createMetaItem(parent: HTMLElement, icon: string, valueClass: string, value: string, label: string): { iconEl: HTMLElement; valueEl: HTMLElement } {
  const itemEl = parent.createSpan({ cls: "narrason-player-meta-item", attr: { title: label } });
  const iconEl = itemEl.createSpan({ cls: "narrason-player-meta-icon", attr: { "aria-hidden": "true" } });
  setIcon(iconEl, icon);
  const valueEl = itemEl.createSpan({ cls: valueClass, text: value });
  return { iconEl, valueEl };
}

function createSelectControl(parent: HTMLElement): { displayEl: HTMLElement; selectEl: HTMLSelectElement } {
  const control = parent.createDiv({ cls: "narrason-player-select-control" });
  const displayEl = control.createDiv({ cls: "narrason-player-select-display" });
  const selectEl = control.createEl("select", { cls: "narrason-player-select-native" });
  return { displayEl, selectEl };
}

function addOptions(select: HTMLSelectElement, options: Array<[string, string]>) {
  for (const [value, label] of options) {
    const option = document.createElement("option");
    option.value = value;
    option.text = label;
    select.appendChild(option);
  }
}

function humanError(error: unknown): string {
  return error instanceof Error ? error.message : String(error);
}

function progressMessage(stage?: string, current?: number, total?: number): string {
  const position = Number.isFinite(current) && Number.isFinite(total) && total ? ` ${current}/${total}` : "";
  if (stage === "preparing") return "整理输入";
  if (stage === "oralizing") return `改写${position}`;
  if (stage === "synthesizing") return `合成${position}`;
  if (stage === "downloading") return `接收音频${position}`;
  return "生成中";
}

function formatPlaybackTime(seconds: number): string {
  const whole = Math.max(0, Math.floor(seconds));
  return `${Math.floor(whole / 60)}:${String(whole % 60).padStart(2, "0")}`;
}

class HistoryModal extends FuzzySuggestModal<TerminalHistoryEntry> {
  constructor(app: App, private entries: TerminalHistoryEntry[], private replay: (entry: TerminalHistoryEntry) => void) {
    super(app);
    this.setPlaceholder(entries.length ? "搜索历史记录，选择后本地播放" : "暂无历史，生成完成后自动保存");
  }
  getItems(): TerminalHistoryEntry[] { return this.entries; }
  getItemText(entry: TerminalHistoryEntry): string { return `${entry.title} · ${new Date(entry.createdAt).toLocaleString()}`; }
  onChooseItem(entry: TerminalHistoryEntry): void { this.replay(entry); }
}
