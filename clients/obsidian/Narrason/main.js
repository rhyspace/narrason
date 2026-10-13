var __defProp = Object.defineProperty;
var __getOwnPropDesc = Object.getOwnPropertyDescriptor;
var __getOwnPropNames = Object.getOwnPropertyNames;
var __hasOwnProp = Object.prototype.hasOwnProperty;
var __defNormalProp = (obj, key, value) => key in obj ? __defProp(obj, key, { enumerable: true, configurable: true, writable: true, value }) : obj[key] = value;
var __export = (target, all) => {
  for (var name in all)
    __defProp(target, name, { get: all[name], enumerable: true });
};
var __copyProps = (to, from, except, desc) => {
  if (from && typeof from === "object" || typeof from === "function") {
    for (let key of __getOwnPropNames(from))
      if (!__hasOwnProp.call(to, key) && key !== except)
        __defProp(to, key, { get: () => from[key], enumerable: !(desc = __getOwnPropDesc(from, key)) || desc.enumerable });
  }
  return to;
};
var __toCommonJS = (mod) => __copyProps(__defProp({}, "__esModule", { value: true }), mod);
var __publicField = (obj, key, value) => __defNormalProp(obj, typeof key !== "symbol" ? key + "" : key, value);

// src/main.ts
var main_exports = {};
__export(main_exports, {
  buildSpeechRequest: () => buildSpeechRequest,
  default: () => NarrasonObsidianPlugin,
  normalizeServerAddress: () => normalizeServerAddress
});
module.exports = __toCommonJS(main_exports);
var import_obsidian = require("obsidian");

// ../../terminal-core/typescript/terminal-contract.generated.ts
var TERMINAL_CONTRACT = {
  "name": "NarrasonTerminalCore",
  "protocolVersion": "terminal-v1",
  "model": "narrason-auto",
  "autoPersona": {
    "id": "auto",
    "name": "\u81EA\u52A8"
  },
  "defaultSelection": {
    "persona": "auto",
    "compression": "auto",
    "speed": "auto"
  },
  "streamPath": "/v1/audio/speech/ws",
  "configurationPath": "/api/config",
  "healthPath": "/health",
  "pauseTimeoutMs": 3e5,
  "cancellationReasons": [
    "user_cancelled",
    "pause_timeout",
    "superseded",
    "client_disconnected"
  ],
  "audio": {
    "format": "pcm",
    "sampleType": "int16-le",
    "channels": 1,
    "bytesPerSample": 2
  },
  "defaultRequest": {
    "personaName": "\u674E\u6613",
    "compression": 0.6,
    "speed": 1.1
  },
  "compressionOptions": [
    {
      "value": 0.2,
      "label": "0.2"
    },
    {
      "value": 0.4,
      "label": "0.4"
    },
    {
      "value": 0.6,
      "label": "0.6"
    },
    {
      "value": 0.8,
      "label": "0.8"
    },
    {
      "value": 1,
      "label": "1.0"
    },
    {
      "value": 1.2,
      "label": "1.2"
    }
  ],
  "speedOptions": [
    {
      "value": 0.8,
      "label": "0.8"
    },
    {
      "value": 1,
      "label": "1"
    },
    {
      "value": 1.1,
      "label": "1.1"
    },
    {
      "value": 1.2,
      "label": "1.2"
    },
    {
      "value": 1.3,
      "label": "1.3"
    },
    {
      "value": 1.5,
      "label": "1.5"
    },
    {
      "value": 2,
      "label": "2.0"
    }
  ],
  "terminals": {
    "macOS": "macos-menubar",
    "iOS": "ios-app",
    "obsidian": "obsidian-plugin"
  },
  "personaAvatar": {
    "field": "avatar",
    "encoding": "data-uri",
    "formats": [
      "jpeg",
      "png",
      "webp"
    ],
    "maxCharacters": 2e6,
    "fallback": "persona-initial",
    "historyResolution": "record.voice -> configuration.personas.id",
    "maxDimension": 1024,
    "jpegQuality": 0.95
  },
  "playbackIdentity": {
    "event": "metadata",
    "fields": [
      "persona",
      "effective_compression",
      "effective_speed"
    ],
    "timing": "after persona resolution, before the first binary audio frame",
    "pendingArtwork": "app-icon",
    "resolution": "persona -> configuration.personas.id"
  },
  "history": {
    "schemaVersion": 1,
    "timeZone": "Asia/Shanghai",
    "dateFormat": "yyyy-MM-dd_HH-mm-ss",
    "packageNaming": "date_time_uuid"
  }
};
var COMPRESSION_OPTIONS = TERMINAL_CONTRACT.compressionOptions;
var SPEED_OPTIONS = TERMINAL_CONTRACT.speedOptions;

// ../../terminal-core/typescript/terminal-core.ts
function personaSummary(persona, activePersonaId) {
  var _a, _b, _c, _d, _e, _f;
  return {
    id: persona.id,
    name: persona.name,
    avatar: persona.avatar,
    isDefault: persona.id === activePersonaId,
    tags: (_a = persona.tags) != null ? _a : [],
    compression: (_b = persona.language) == null ? void 0 : _b.targetRatio,
    speed: (_c = persona.voice) == null ? void 0 : _c.speed,
    voiceName: (_f = (_e = (_d = persona.voice) == null ? void 0 : _d.identities) == null ? void 0 : _e.find((identity) => {
      var _a2;
      return identity.id === ((_a2 = persona.voice) == null ? void 0 : _a2.activeIdentityId);
    })) == null ? void 0 : _f.name
  };
}
var DEFAULT_COMPRESSION_RATIO = TERMINAL_CONTRACT.defaultRequest.compression;
var DEFAULT_SPEED = TERMINAL_CONTRACT.defaultRequest.speed;
var AUTO_PERSONA_ID = TERMINAL_CONTRACT.autoPersona.id;
var AUTO_PERSONA_NAME = TERMINAL_CONTRACT.autoPersona.name;
var DEFAULT_PERSONA_ID = TERMINAL_CONTRACT.defaultSelection.persona;
var DEFAULT_SELECTED_COMPRESSION = TERMINAL_CONTRACT.defaultSelection.compression === "auto" ? null : Number(TERMINAL_CONTRACT.defaultSelection.compression);
var DEFAULT_SELECTED_SPEED = TERMINAL_CONTRACT.defaultSelection.speed === "auto" ? null : Number(TERMINAL_CONTRACT.defaultSelection.speed);
function buildSpeechRequest(input, personaId, speed, ratio) {
  return {
    model: TERMINAL_CONTRACT.model,
    input,
    voice: personaId,
    response_format: TERMINAL_CONTRACT.audio.format,
    ...speed === null ? {} : { speed },
    ...ratio === null ? {} : { oralization_ratio: ratio },
    terminal_id: TERMINAL_CONTRACT.terminals.obsidian
  };
}
function streamURL(serviceAddress) {
  const url = new URL(serviceAddress);
  url.protocol = url.protocol === "https:" || url.protocol === "wss:" ? "wss:" : "ws:";
  url.pathname = TERMINAL_CONTRACT.streamPath;
  url.search = "";
  url.hash = "";
  return url.toString();
}
var PCM16StreamModel = class {
  constructor(sampleRate) {
    this.sampleRate = sampleRate;
    __publicField(this, "pendingByte", null);
    __publicField(this, "totalSamples", 0);
    if (!Number.isFinite(sampleRate) || sampleRate <= 0) throw new Error("PCM \u91C7\u6837\u7387\u65E0\u6548\u3002");
  }
  append(bytes) {
    const incoming = new Uint8Array(bytes);
    const combined = new Uint8Array(incoming.byteLength + (this.pendingByte === null ? 0 : 1));
    let offset = 0;
    if (this.pendingByte !== null) {
      combined[0] = this.pendingByte;
      this.pendingByte = null;
      offset = 1;
    }
    combined.set(incoming, offset);
    const usableLength = combined.byteLength - combined.byteLength % TERMINAL_CONTRACT.audio.bytesPerSample;
    if (usableLength < combined.byteLength) this.pendingByte = combined[combined.byteLength - 1];
    const view = new DataView(combined.buffer, combined.byteOffset, usableLength);
    const samples = new Float32Array(usableLength / TERMINAL_CONTRACT.audio.bytesPerSample);
    for (let index = 0; index < samples.length; index += 1) samples[index] = view.getInt16(index * 2, true) / 32768;
    this.totalSamples += samples.length;
    return samples;
  }
  finish() {
    this.pendingByte = null;
  }
  get duration() {
    return this.totalSamples / this.sampleRate;
  }
  get samples() {
    return this.totalSamples;
  }
};
var TerminalRunInformation = class {
  constructor() {
    __publicField(this, "inputChars");
    __publicField(this, "displayTitle");
    __publicField(this, "progress");
    __publicField(this, "statistics");
  }
  begin(inputChars) {
    this.inputChars = inputChars;
    this.progress = void 0;
    this.statistics = void 0;
    this.displayTitle = void 0;
  }
  complete(message) {
    var _a, _b, _c;
    this.statistics = (_c = (_a = message.text_stats) != null ? _a : message.textStats) != null ? _c : (_b = this.progress) == null ? void 0 : _b.textStats;
    this.displayTitle = message.display_title;
  }
  characterCounts() {
    var _a, _b;
    const stats = (_b = this.statistics) != null ? _b : (_a = this.progress) == null ? void 0 : _a.textStats;
    if (stats == null ? void 0 : stats.inputChars) return `${stats.inputChars} \u2192 ${stats.oralizedChars} \u5B57`;
    if (this.inputChars) return `${this.inputChars} \u2192 \u2014 \u5B57`;
    return "\u2014 \u2192 \u2014 \u5B57";
  }
};
var TerminalHistoryCapture = class {
  constructor() {
    __publicField(this, "sampleRate", 0);
    __publicField(this, "script", "");
    __publicField(this, "title", "");
    __publicField(this, "chunks", []);
  }
  append(data) {
    this.chunks.push(new Uint8Array(data.slice(0)));
  }
  finish() {
    const count = this.chunks.reduce((sum, chunk) => sum + chunk.length, 0);
    if (this.sampleRate <= 0 || count === 0 || count % 2 !== 0) throw new Error("\u5386\u53F2\u97F3\u9891\u4E0D\u5B8C\u6574");
    const pcm = new Uint8Array(count);
    let offset = 0;
    for (const chunk of this.chunks) {
      pcm.set(chunk, offset);
      offset += chunk.length;
    }
    this.chunks = [];
    return pcm.buffer;
  }
};
function historyPackageName(entry) {
  if (!/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(entry.id)) throw new Error("\u975E\u6CD5\u5386\u53F2 ID");
  const date = new Date(entry.createdAt);
  if (!Number.isFinite(date.getTime())) throw new Error("\u975E\u6CD5\u5386\u53F2\u65E5\u671F");
  const formatter = new Intl.DateTimeFormat("en-GB", {
    timeZone: TERMINAL_CONTRACT.history.timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hourCycle: "h23"
  });
  const parts = Object.fromEntries(formatter.formatToParts(date).map((part) => [part.type, part.value]));
  return `${parts.year}-${parts.month}-${parts.day}_${parts.hour}-${parts.minute}-${parts.second}_${entry.id.toLowerCase()}`;
}

// src/main.ts
var DEFAULT_SERVER_ADDRESS = "http://127.0.0.1:17831";
var DEFAULT_SETTINGS = { serverAddress: DEFAULT_SERVER_ADDRESS };
function normalizeServerAddress(value) {
  const trimmed = value.trim();
  if (!trimmed) return DEFAULT_SERVER_ADDRESS;
  return trimmed.replace(/\/+$/u, "");
}
var PcmStreamPlayer = class {
  constructor(sampleRate, onProgress, onEnded) {
    this.sampleRate = sampleRate;
    this.onProgress = onProgress;
    this.onEnded = onEnded;
    __publicField(this, "context");
    __publicField(this, "processor");
    __publicField(this, "chunks", []);
    __publicField(this, "progressTimer");
    __publicField(this, "pcm");
    __publicField(this, "cursorSamples", 0);
    __publicField(this, "chunkIndex", 0);
    __publicField(this, "chunkOffset", 0);
    __publicField(this, "complete", false);
    __publicField(this, "ended", false);
    this.pcm = new PCM16StreamModel(sampleRate);
    this.context = new AudioContext({ sampleRate });
    this.processor = this.context.createScriptProcessor(4096, 0, 1);
    this.processor.onaudioprocess = (event) => this.render(event.outputBuffer.getChannelData(0));
    this.processor.connect(this.context.destination);
    this.progressTimer = window.setInterval(() => this.reportProgress(), 200);
  }
  async start() {
    await this.context.resume();
  }
  append(bytes) {
    const samples = this.pcm.append(bytes);
    if (!samples.length) return;
    this.chunks.push(samples);
    this.reportProgress();
  }
  markComplete() {
    this.complete = true;
    this.pcm.finish();
    this.finishIfNeeded();
  }
  async pause() {
    await this.context.suspend();
    this.reportProgress();
  }
  async resume() {
    await this.context.resume();
  }
  seekTo(seconds) {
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
  seekBy(seconds) {
    this.seekTo(this.currentTime + seconds);
  }
  stop() {
    window.clearInterval(this.progressTimer);
    this.processor.disconnect();
    this.processor.onaudioprocess = null;
    void this.context.close();
  }
  get currentTime() {
    return this.cursorSamples / this.sampleRate;
  }
  get duration() {
    return this.pcm.duration;
  }
  render(output) {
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
  finishIfNeeded() {
    if (!this.complete || this.cursorSamples < this.pcm.samples || this.ended) return;
    this.ended = true;
    queueMicrotask(this.onEnded);
  }
  reportProgress() {
    this.onProgress(this.currentTime, this.duration);
  }
};
var NarrasonObsidianPlugin = class extends import_obsidian.Plugin {
  constructor() {
    super(...arguments);
    __publicField(this, "settings", DEFAULT_SETTINGS);
    __publicField(this, "actions", /* @__PURE__ */ new WeakMap());
    __publicField(this, "activeView", null);
    __publicField(this, "toolbarEl", null);
    __publicField(this, "toolbarActionEl", null);
    __publicField(this, "toolbarPauseEl", null);
    __publicField(this, "toolbarTimeEl", null);
    __publicField(this, "toolbarCharacterCountsEl", null);
    __publicField(this, "toolbarCharacterIconEl", null);
    __publicField(this, "toolbarTimeIconEl", null);
    __publicField(this, "toolbarProgressEl", null);
    __publicField(this, "toolbarExpanded", false);
    __publicField(this, "suppressNextActionClick", false);
    __publicField(this, "requestRunId", 0);
    __publicField(this, "narrationSocket", null);
    __publicField(this, "pauseTimeout", null);
    __publicField(this, "pcmPlayer", null);
    __publicField(this, "personas", []);
    __publicField(this, "activePersonaId", "");
    __publicField(this, "state", { status: "idle", message: "\u51C6\u5907\u6717\u8BFB", currentTime: 0, duration: 0 });
    __publicField(this, "runInformation", new TerminalRunInformation());
  }
  async onload() {
    this.settings = { ...DEFAULT_SETTINGS, ...await this.loadData() };
    this.settings.serverAddress = normalizeServerAddress(this.settings.serverAddress);
    this.addSettingTab(new NarrasonSettingTab(this.app, this));
    this.addCommand({ id: "narration-history", name: "\u5386\u53F2\u8BB0\u5F55\uFF1A\u64AD\u653E\u5DF2\u4FDD\u5B58\u7684\u8BB2\u8FF0", callback: () => {
      void this.openHistory();
    } });
    this.addRibbonIcon("history", "Narrason \u5386\u53F2\u8BB0\u5F55", () => {
      void this.openHistory();
    });
    this.addCommand({
      id: "narrate-current-note",
      name: "\u6717\u8BFB\u5F53\u524D\u7B14\u8BB0",
      checkCallback: (checking) => {
        const view = this.app.workspace.getActiveViewOfType(import_obsidian.MarkdownView);
        if (!view) return false;
        if (!checking) void this.handlePrimaryAction(view);
        return true;
      }
    });
    this.registerEvent(this.app.workspace.on("active-leaf-change", () => this.installHeaderActions()));
    this.registerEvent(this.app.workspace.on("layout-change", () => this.installHeaderActions()));
    this.registerEvent(this.app.workspace.on("file-open", () => this.installHeaderActions()));
    this.installHeaderActions();
    void this.refreshServiceConfig(false);
  }
  onunload() {
    var _a, _b;
    this.stopAndClose();
    (_a = this.toolbarEl) == null ? void 0 : _a.remove();
    for (const leaf of this.app.workspace.getLeavesOfType("markdown")) {
      if (leaf.view instanceof import_obsidian.MarkdownView) (_b = this.actions.get(leaf.view)) == null ? void 0 : _b.remove();
    }
  }
  async saveSettings() {
    this.settings.serverAddress = normalizeServerAddress(this.settings.serverAddress);
    await this.saveData(this.settings);
  }
  async testConnection() {
    try {
      const base = normalizeServerAddress(this.settings.serverAddress);
      const health = await (0, import_obsidian.requestUrl)({ url: `${base}/health`, method: "GET", throw: false });
      if (health.status < 200 || health.status >= 300) return { ok: false, message: `\u670D\u52A1\u8FD4\u56DE ${health.status}` };
      const refreshed = await this.refreshServiceConfig(true);
      return refreshed ? { ok: true, message: `\u5DF2\u8FDE\u63A5\uFF0C\u53D1\u73B0 ${this.personas.length} \u4E2A\u8BB2\u8FF0\u4EBA\u683C` } : { ok: false, message: "\u670D\u52A1\u53EF\u8BBF\u95EE\uFF0C\u4F46\u914D\u7F6E\u8BFB\u53D6\u5931\u8D25" };
    } catch (error) {
      return { ok: false, message: humanError(error) };
    }
  }
  installHeaderActions() {
    for (const leaf of this.app.workspace.getLeavesOfType("markdown")) {
      if (!(leaf.view instanceof import_obsidian.MarkdownView)) continue;
      const existing = this.actions.get(leaf.view);
      if (existing == null ? void 0 : existing.isConnected) continue;
      const view = leaf.view;
      view.containerEl.querySelectorAll(".narrason-player-action-plugin, .narrason-player-toolbar").forEach((element) => element.remove());
      const action = view.addAction("audio-lines", "\u7528 Narrason \u6717\u8BFB", () => {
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
        (0, import_obsidian.setIcon)(action, "audio-lines");
      }
      action.ariaLabel = "\u5355\u51FB\u5F00\u59CB\u6216\u7ED3\u675F\u6717\u8BFB";
      action.removeAttribute("title");
      this.actions.set(view, action);
    }
  }
  async handlePrimaryAction(view) {
    const hasActiveNarration = this.narrationSocket !== null || this.state.status === "connecting" || this.state.status === "generating" || this.state.status === "playing" || this.state.status === "paused";
    if (hasActiveNarration) {
      const isCurrentNote = this.activeView === view;
      this.stopAndClose();
      if (isCurrentNote) return;
    }
    await this.startNarration(view);
  }
  async startNarration(view) {
    const input = view.editor.getValue().trim();
    if (!input) {
      new import_obsidian.Notice("\u5F53\u524D\u7B14\u8BB0\u6CA1\u6709\u53EF\u6717\u8BFB\u7684\u6B63\u6587\u3002");
      return;
    }
    const runId = ++this.requestRunId;
    this.runInformation.begin(input.length);
    this.activeView = view;
    this.toolbarExpanded = true;
    this.ensurePlayerToolbar();
    this.updateState({ status: "connecting", message: "\u8FDE\u63A5 Narrason", currentTime: 0, duration: 0 });
    try {
      if (!this.personas.length && !await this.refreshServiceConfig(true)) throw new Error("\u65E0\u6CD5\u8BFB\u53D6 Narrason \u7684\u8BB2\u8FF0\u4EBA\u683C\u914D\u7F6E\u3002");
      if (runId !== this.requestRunId) return;
      this.updateState({ status: "generating", message: "\u6B63\u5728\u81EA\u52A8\u9009\u62E9\u4EBA\u7269", currentTime: 0, duration: 0 });
      await this.requestNarration(input, AUTO_PERSONA_ID, null, null, runId);
    } catch (error) {
      if (runId !== this.requestRunId) return;
      const message = humanError(error);
      this.updateState({ status: "error", message, currentTime: 0, duration: 0 });
      new import_obsidian.Notice(`Narrason\uFF1A${message}`);
    }
  }
  togglePause() {
    if (!this.pcmPlayer) return;
    if (this.state.status === "paused") {
      this.clearPauseTimeout();
      void this.pcmPlayer.resume();
      this.updateState({ ...this.state, status: "playing", message: "\u6B63\u5728\u64AD\u653E" });
    } else {
      void this.pcmPlayer.pause();
      this.updateState({ ...this.state, status: "paused", message: "\u5DF2\u6682\u505C" });
      this.schedulePauseTimeout();
    }
  }
  stopAndClose() {
    var _a, _b, _c, _d, _e;
    this.requestRunId += 1;
    this.clearPauseTimeout();
    (_a = this.narrationSocket) == null ? void 0 : _a.close(1e3, "user_cancelled");
    this.narrationSocket = null;
    this.releaseAudio();
    this.toolbarExpanded = false;
    this.state = { status: "idle", message: "\u51C6\u5907\u6717\u8BFB", currentTime: 0, duration: 0 };
    (_b = this.toolbarEl) == null ? void 0 : _b.remove();
    this.toolbarEl = null;
    (_c = this.toolbarActionEl) == null ? void 0 : _c.removeClass("is-playing");
    (_d = this.toolbarActionEl) == null ? void 0 : _d.removeClass("is-working");
    (_e = this.toolbarActionEl) == null ? void 0 : _e.removeClass("is-narrating");
    this.toolbarActionEl = null;
  }
  schedulePauseTimeout() {
    this.clearPauseTimeout();
    if (!this.narrationSocket) return;
    this.pauseTimeout = window.setTimeout(() => {
      if (this.state.status !== "paused" || !this.narrationSocket) return;
      this.requestRunId += 1;
      this.narrationSocket.close(1e3, "pause_timeout");
      this.narrationSocket = null;
      this.releaseAudio();
      this.updateState({ status: "idle", message: "\u6682\u505C\u8D85\u65F6\uFF0C\u5DF2\u505C\u6B62", currentTime: 0, duration: 0 });
    }, TERMINAL_CONTRACT.pauseTimeoutMs);
  }
  clearPauseTimeout() {
    if (this.pauseTimeout !== null) window.clearTimeout(this.pauseTimeout);
    this.pauseTimeout = null;
  }
  releaseAudio() {
    var _a;
    (_a = this.pcmPlayer) == null ? void 0 : _a.stop();
    this.pcmPlayer = null;
  }
  get historyDirectory() {
    return `${this.app.vault.configDir}/plugins/${this.manifest.id}/history`;
  }
  async saveHistory(entry, pcm) {
    const adapter = this.app.vault.adapter;
    const directory = this.historyDirectory;
    if (!await adapter.exists(directory)) await adapter.mkdir(directory);
    const base = `${directory}/${historyPackageName(entry)}`;
    await adapter.mkdir(base);
    await adapter.writeBinary(`${base}/audio.pcm`, pcm);
    await adapter.write(`${base}/script.txt`, entry.script);
    await adapter.write(`${base}/record.json`, JSON.stringify({ ...entry, formatVersion: TERMINAL_CONTRACT.history.schemaVersion }));
  }
  async openHistory() {
    try {
      const adapter = this.app.vault.adapter;
      const entries = [];
      if (await adapter.exists(this.historyDirectory)) {
        for (const folder of (await adapter.list(this.historyDirectory)).folders) {
          try {
            const entry = JSON.parse(await adapter.read(`${folder}/record.json`));
            if (/^[a-zA-Z0-9-]+$/.test(entry.id) && entry.sampleRate > 0 && typeof entry.script === "string" && typeof entry.title === "string") entries.push(entry);
          } catch (e) {
          }
        }
      }
      entries.sort((a, b) => b.createdAt.localeCompare(a.createdAt));
      new HistoryModal(this.app, entries, (entry) => {
        void this.replayHistory(entry);
      }).open();
    } catch (error) {
      new import_obsidian.Notice(`\u5386\u53F2\u8BFB\u53D6\u5931\u8D25\uFF1A${humanError(error)}`);
    }
  }
  async replayHistory(entry) {
    const view = this.app.workspace.getActiveViewOfType(import_obsidian.MarkdownView);
    if (!view) {
      new import_obsidian.Notice("\u8BF7\u5148\u6253\u5F00\u4E00\u7BC7\u7B14\u8BB0\u4EE5\u663E\u793A\u64AD\u653E\u5668");
      return;
    }
    this.stopAndClose();
    const runId = this.requestRunId;
    try {
      const adapter = this.app.vault.adapter;
      const canonical = `${this.historyDirectory}/${historyPackageName(entry)}`;
      const base = await adapter.exists(`${canonical}/record.json`) ? canonical : `${this.historyDirectory}/${entry.id.toLowerCase()}`;
      const pcm = await adapter.readBinary(`${base}/audio.pcm`);
      if (runId !== this.requestRunId) return;
      if (!pcm.byteLength || pcm.byteLength % 2) throw new Error("\u5386\u53F2\u97F3\u9891\u4E0D\u5B8C\u6574");
      this.activeView = view;
      this.toolbarExpanded = true;
      this.runInformation.begin(entry.inputChars);
      this.runInformation.complete({ text_stats: entry.statistics, display_title: entry.title });
      this.pcmPlayer = new PcmStreamPlayer(
        entry.sampleRate,
        (currentTime, duration) => {
          if (runId === this.requestRunId) this.updateState({ ...this.state, currentTime, duration });
        },
        () => {
          if (runId === this.requestRunId) this.updateState({ ...this.state, status: "done", message: "\u64AD\u653E\u5B8C\u6210" });
        }
      );
      this.pcmPlayer.append(pcm);
      this.pcmPlayer.markComplete();
      this.ensurePlayerToolbar();
      this.updateState({ status: "playing", message: entry.title, currentTime: 0, duration: this.pcmPlayer.duration });
      await this.pcmPlayer.start();
    } catch (error) {
      if (runId === this.requestRunId) {
        this.stopAndClose();
        new import_obsidian.Notice(`\u5386\u53F2\u64AD\u653E\u5931\u8D25\uFF1A${humanError(error)}`);
      }
    }
  }
  requestNarration(input, personaId, speed, ratio, runId) {
    const capture = new TerminalHistoryCapture();
    const url = streamURL(normalizeServerAddress(this.settings.serverAddress));
    return new Promise((resolve, reject) => {
      const socket = new WebSocket(url);
      let settled = false;
      let receivedAudio = false;
      const finish = (error) => {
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
        var _a, _b, _c, _d, _e, _f, _g, _h, _i, _j, _k, _l, _m, _n, _o, _p, _q, _r;
        if (runId !== this.requestRunId || settled) return;
        if (typeof event.data !== "string") {
          if (event.data instanceof ArrayBuffer && this.pcmPlayer && runId === this.requestRunId) {
            capture.append(event.data);
            this.pcmPlayer.append(event.data);
            if (!receivedAudio) {
              receivedAudio = true;
              this.updateState({ status: "playing", message: "\u6B63\u5728\u5B9E\u65F6\u64AD\u653E", currentTime: 0, duration: this.pcmPlayer.duration });
            }
          }
          return;
        }
        try {
          const message = JSON.parse(event.data);
          if (message.type === "accepted") {
            if (message.format !== TERMINAL_CONTRACT.audio.format || !Number.isFinite(message.sample_rate) || !message.sample_rate) throw new Error("Narrason \u6CA1\u6709\u63A5\u53D7 PCM \u5B9E\u65F6\u97F3\u9891\u3002");
            capture.sampleRate = message.sample_rate;
            this.releaseAudio();
            this.pcmPlayer = new PcmStreamPlayer(
              message.sample_rate,
              (currentTime, duration) => {
                if (runId !== this.requestRunId || this.state.status !== "playing" && this.state.status !== "paused") return;
                this.updateState({ ...this.state, currentTime, duration });
              },
              () => {
                var _a2, _b2;
                if (runId !== this.requestRunId) return;
                const duration = (_b2 = (_a2 = this.pcmPlayer) == null ? void 0 : _a2.duration) != null ? _b2 : this.state.duration;
                this.updateState({ status: "done", message: "\u64AD\u653E\u5B8C\u6210", currentTime: duration, duration });
              }
            );
            void this.pcmPlayer.start();
          }
          if (message.type === "progress" && this.narrationSocket === socket && !receivedAudio) {
            if (message.stage && Number.isFinite(message.current) && Number.isFinite(message.total) && Number.isFinite(message.elapsedMs)) {
              this.runInformation.progress = {
                stage: message.stage,
                current: (_a = message.current) != null ? _a : 0,
                total: (_b = message.total) != null ? _b : 0,
                elapsedMs: (_c = message.elapsedMs) != null ? _c : 0,
                textStats: (_d = message.textStats) != null ? _d : message.text_stats
              };
            }
            this.updateState({ ...this.state, status: "generating", message: progressMessage(message.stage, message.current, message.total) });
          }
          if (message.type === "script" && message.text) capture.script += message.text;
          if (message.display_title) capture.title = message.display_title;
          if (message.type === "error") finish(new Error((_f = (_e = message.error) == null ? void 0 : _e.message) != null ? _f : "Narrason \u751F\u6210\u5931\u8D25\u3002"));
          if (message.type === "completed") {
            this.runInformation.complete(message);
            try {
              const pcm = capture.finish();
              const entry = {
                id: crypto.randomUUID(),
                createdAt: (/* @__PURE__ */ new Date()).toISOString().replace(/\.\d{3}Z$/, "Z"),
                title: capture.title || capture.script.slice(0, 36) || "\u8BB2\u8FF0",
                script: capture.script,
                sampleRate: capture.sampleRate,
                voice: (_g = message.persona) != null ? _g : personaId,
                speed: (_l = (_k = (_h = message.effective_speed) != null ? _h : speed) != null ? _k : (_j = (_i = this.personas.find((item) => item.id === message.persona)) == null ? void 0 : _i.voice) == null ? void 0 : _j.speed) != null ? _l : DEFAULT_SPEED,
                compression: (_p = (_o = (_n = message.effective_compression) != null ? _n : (_m = message.text_stats) == null ? void 0 : _m.targetRatio) != null ? _o : ratio) != null ? _p : DEFAULT_COMPRESSION_RATIO,
                inputChars: input.length,
                statistics: (_q = message.text_stats) != null ? _q : message.textStats
              };
              void this.saveHistory(entry, pcm).catch((error) => new import_obsidian.Notice(`\u5DF2\u751F\u6210\uFF0C\u4F46\u5386\u53F2\u4FDD\u5B58\u5931\u8D25\uFF1A${humanError(error)}`));
            } catch (error) {
              new import_obsidian.Notice(`\u5DF2\u751F\u6210\uFF0C\u4F46\u5386\u53F2\u4FDD\u5B58\u5931\u8D25\uFF1A${humanError(error)}`);
            }
            (_r = this.pcmPlayer) == null ? void 0 : _r.markComplete();
            this.renderPlayerToolbar();
            finish();
          }
        } catch (error) {
          finish(error instanceof Error ? error : new Error("Narrason \u8FD4\u56DE\u4E86\u65E0\u6CD5\u89E3\u6790\u7684\u72B6\u6001\u6D88\u606F\u3002"));
        }
      };
      socket.onerror = () => finish(new Error("\u65E0\u6CD5\u8FDE\u63A5 Narrason \u670D\u52A1\u3002"));
      socket.onclose = () => {
        if (!settled) finish(new Error("Narrason \u8BF7\u6C42\u5DF2\u53D6\u6D88\u3002"));
      };
    });
  }
  async refreshServiceConfig(showError) {
    var _a;
    try {
      const response = await (0, import_obsidian.requestUrl)({ url: `${normalizeServerAddress(this.settings.serverAddress)}/api/config`, method: "GET", throw: false });
      if (response.status < 200 || response.status >= 300) throw new Error(`\u914D\u7F6E\u63A5\u53E3\u8FD4\u56DE ${response.status}`);
      const payload = response.json;
      const config = (_a = payload.config) != null ? _a : payload;
      if (!config || !Array.isArray(config.personas) || !config.personas.length) throw new Error("\u670D\u52A1\u6CA1\u6709\u8FD4\u56DE\u53EF\u7528\u7684\u8BB2\u8FF0\u4EBA\u683C\u3002");
      this.personas = config.personas;
      this.activePersonaId = config.activePersonaId;
      return true;
    } catch (error) {
      if (showError) new import_obsidian.Notice(`Narrason\uFF1A${humanError(error)}`);
      return false;
    }
  }
  narrasonMarkURL() {
    const directory = this.manifest.dir;
    return directory ? this.app.vault.adapter.getResourcePath(`${directory}/narrason-mark.png`) : null;
  }
  narrasonMenuBarTemplateURL() {
    const directory = this.manifest.dir;
    return directory ? this.app.vault.adapter.getResourcePath(`${directory}/NarrasonMenuBarTemplate.png`) : null;
  }
  ensurePlayerToolbar() {
    var _a, _b, _c;
    const view = (_a = this.activeView) != null ? _a : this.app.workspace.getActiveViewOfType(import_obsidian.MarkdownView);
    if (!view) return;
    this.installHeaderActions();
    const action = this.actions.get(view);
    if (!(action == null ? void 0 : action.parentElement)) return;
    if (((_b = this.toolbarEl) == null ? void 0 : _b.isConnected) && this.toolbarActionEl === action) return;
    (_c = this.toolbarEl) == null ? void 0 : _c.remove();
    this.toolbarActionEl = action;
    this.toolbarEl = createDiv({ cls: "narrason-player-toolbar" });
    action.parentElement.insertBefore(this.toolbarEl, action);
    const controls = this.toolbarEl.createDiv({ cls: "narrason-player-controls" });
    const metadata = controls.createDiv({ cls: "narrason-player-meta" });
    const characterMeta = createMetaItem(metadata, "list-check", "narrason-player-character-counts", "\u2014 \u2192 \u2014", "\u8F93\u5165\u4E0E\u53E3\u64AD\u5B57\u6570");
    this.toolbarCharacterIconEl = characterMeta.iconEl;
    this.toolbarCharacterCountsEl = characterMeta.valueEl;
    metadata.createSpan({ cls: "narrason-player-meta-divider", attr: { "aria-hidden": "true" } });
    const timeMeta = createMetaItem(metadata, "play", "narrason-player-time", "0:00 / 0:00", "\u64AD\u653E\u65F6\u95F4");
    this.toolbarTimeIconEl = timeMeta.iconEl;
    this.toolbarTimeEl = timeMeta.valueEl;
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
  }
  renderPlayerToolbar() {
    var _a, _b, _c;
    if (!this.toolbarEl || !this.toolbarPauseEl || !this.toolbarTimeEl || !this.toolbarCharacterCountsEl || !this.toolbarProgressEl) return;
    this.toolbarEl.toggleClass("is-visible", this.toolbarExpanded);
    this.toolbarEl.toggleClass("is-error", this.state.status === "error");
    (_a = this.toolbarActionEl) == null ? void 0 : _a.toggleClass("is-playing", this.state.status === "playing");
    (_b = this.toolbarActionEl) == null ? void 0 : _b.toggleClass("is-working", this.state.status === "connecting" || this.state.status === "generating");
    (_c = this.toolbarActionEl) == null ? void 0 : _c.toggleClass("is-narrating", this.state.status === "connecting" || this.state.status === "generating" || this.state.status === "playing");
    this.toolbarTimeEl.setText(`${formatPlaybackTime(this.state.currentTime)} / ${formatPlaybackTime(this.state.duration)}`);
    this.toolbarCharacterCountsEl.setText(this.runInformation.characterCounts());
    if (this.toolbarCharacterIconEl) (0, import_obsidian.setIcon)(this.toolbarCharacterIconEl, this.state.status === "connecting" || this.state.status === "generating" ? "list-plus" : "list-check");
    if (this.toolbarTimeIconEl) (0, import_obsidian.setIcon)(this.toolbarTimeIconEl, this.state.status === "paused" ? "pause" : "play");
    const paused = this.state.status === "paused";
    this.toolbarPauseEl.ariaLabel = paused ? "\u7EE7\u7EED\u64AD\u653E" : "\u6682\u505C\u64AD\u653E";
    const progress = this.state.duration > 0 ? Math.max(0, Math.min(1, this.state.currentTime / this.state.duration)) : 0;
    this.toolbarProgressEl.style.width = `${progress * 100}%`;
  }
  updateState(next) {
    this.state = next;
    this.ensurePlayerToolbar();
    this.renderPlayerToolbar();
  }
};
var NarrasonSettingTab = class extends import_obsidian.PluginSettingTab {
  constructor(app, narrason) {
    super(app, narrason);
    this.narrason = narrason;
    __publicField(this, "statusEl", null);
  }
  display() {
    const { containerEl } = this;
    containerEl.empty();
    const header = containerEl.createDiv({ cls: "narrason-settings-header" });
    header.createEl("h2", { text: "Narrason" });
    header.createDiv({ cls: "narrason-settings-subtitle", text: "\u628A\u5F53\u524D Markdown \u7B14\u8BB0\u4EA4\u7ED9\u4F60\u7684 Narrason \u670D\u52A1\u5B8C\u6210\u53E3\u8BED\u5316\u3001\u4EBA\u7269\u8868\u8FBE\u4E0E\u8BED\u97F3\u5408\u6210\u3002" });
    this.statusEl = header.createDiv({ cls: "narrason-settings-save-status", text: "\u8BBE\u7F6E\u4F1A\u81EA\u52A8\u4FDD\u5B58" });
    const section = createSettingsSection(containerEl, "\u670D\u52A1\u8FDE\u63A5", "\u63D2\u4EF6\u53EA\u4FDD\u5B58 Narrason \u7684\u8BBF\u95EE\u5730\u5740\u3002\u6A21\u578B\u3001\u89C4\u5219\u3001\u4EBA\u7269\u548C\u58F0\u97F3\u7EE7\u7EED\u7531 Narrason \u7EDF\u4E00\u7BA1\u7406\u3002");
    new import_obsidian.Setting(section).setName("\u8BBF\u95EE\u5730\u5740").setDesc("\u672C\u673A\u53EF\u4F7F\u7528\u9ED8\u8BA4\u5730\u5740\uFF1B\u5728\u5176\u4ED6\u8BBE\u5907\u4E0A\u8BF7\u586B\u5199 Tailnet \u5185\u7684 Tailscale Serve HTTPS \u5730\u5740\u3002").addText((text) => {
      text.setPlaceholder(DEFAULT_SERVER_ADDRESS).setValue(this.narrason.settings.serverAddress).onChange(async (value) => {
        this.narrason.settings.serverAddress = normalizeServerAddress(value);
        await this.narrason.saveSettings();
        this.setStatus("\u5DF2\u81EA\u52A8\u4FDD\u5B58", true);
      });
      text.inputEl.addClass("narrason-server-address-input");
    });
    new import_obsidian.Setting(section).setName("\u8FDE\u63A5\u6D4B\u8BD5").setDesc("\u68C0\u67E5\u670D\u52A1\u72B6\u6001\uFF0C\u5E76\u8BFB\u53D6\u53EF\u7528\u7684\u8BB2\u8FF0\u4EBA\u683C\u3002").addButton((button) => button.setButtonText("\u6D4B\u8BD5\u8FDE\u63A5").setCta().onClick(async () => {
      button.setDisabled(true).setButtonText("\u6B63\u5728\u8FDE\u63A5\u2026");
      this.setStatus("\u6B63\u5728\u68C0\u67E5 Narrason\u2026", false);
      const result = await this.narrason.testConnection();
      this.setStatus(result.message, result.ok);
      renderPersonas();
      button.setDisabled(false).setButtonText("\u6D4B\u8BD5\u8FDE\u63A5");
    }));
    const personaSection = createSettingsSection(containerEl, "\u8BB2\u8FF0\u4EBA\u7269", "\u81EA\u52A8\u6839\u636E\u6807\u7B7E\u5339\u914D\uFF1B\u672A\u5339\u914D\u65F6\u4F7F\u7528\u9ED8\u8BA4\u4EBA\u7269\u3002\u4EBA\u7269\u914D\u7F6E\u5728\u670D\u52A1\u7AEF\u7F51\u9875\u4FEE\u6539\u3002");
    const renderPersonas = () => {
      var _a, _b;
      personaSection.querySelectorAll(".narrason-persona-summary").forEach((element) => element.remove());
      if (!this.narrason.personas.length) {
        personaSection.createDiv({ cls: "narrason-persona-summary", text: "\u8FDE\u63A5\u670D\u52A1\u540E\u663E\u793A\u4EBA\u7269\u914D\u7F6E" });
        return;
      }
      for (const persona of this.narrason.personas) {
        const summary = personaSummary(persona, this.narrason.activePersonaId);
        const item = personaSection.createDiv({ cls: "narrason-persona-summary" });
        item.createDiv({ cls: "narrason-persona-name", text: summary.name + (summary.isDefault ? " \xB7 \u9ED8\u8BA4" : "") });
        item.createDiv({ text: `ID\uFF1A${summary.id} \xB7 \u6807\u7B7E\uFF1A${summary.tags.length ? summary.tags.join(" \xB7 ") : "\u6682\u65E0"}` });
        item.createDiv({ text: `\u538B\u7F29\uFF1A${(_a = summary.compression) != null ? _a : "\u2014"} \xB7 \u8BED\u901F\uFF1A${summary.speed == null ? "\u2014" : `${summary.speed}x`} \xB7 \u58F0\u97F3\uFF1A${(_b = summary.voiceName) != null ? _b : "\u672A\u6307\u5B9A"}` });
      }
    };
    renderPersonas();
  }
  setStatus(message, success) {
    var _a, _b;
    (_a = this.statusEl) == null ? void 0 : _a.setText(message);
    (_b = this.statusEl) == null ? void 0 : _b.toggleClass("is-saved", success);
  }
};
function createSettingsSection(parent, title, description) {
  const section = parent.createDiv({ cls: "narrason-settings-section" });
  const heading = section.createDiv({ cls: "narrason-settings-section-heading" });
  heading.createEl("h3", { text: title });
  heading.createDiv({ cls: "narrason-settings-section-description", text: description });
  return section;
}
function createMetaItem(parent, icon, valueClass, value, label) {
  const itemEl = parent.createSpan({ cls: "narrason-player-meta-item", attr: { title: label } });
  const iconEl = itemEl.createSpan({ cls: "narrason-player-meta-icon", attr: { "aria-hidden": "true" } });
  (0, import_obsidian.setIcon)(iconEl, icon);
  const valueEl = itemEl.createSpan({ cls: valueClass, text: value });
  return { iconEl, valueEl };
}
function humanError(error) {
  return error instanceof Error ? error.message : String(error);
}
function progressMessage(stage, current, total) {
  const position = Number.isFinite(current) && Number.isFinite(total) && total ? ` ${current}/${total}` : "";
  if (stage === "preparing") return "\u6574\u7406\u8F93\u5165";
  if (stage === "oralizing") return `\u6539\u5199${position}`;
  if (stage === "synthesizing") return `\u5408\u6210${position}`;
  if (stage === "downloading") return `\u63A5\u6536\u97F3\u9891${position}`;
  return "\u751F\u6210\u4E2D";
}
function formatPlaybackTime(seconds) {
  const whole = Math.max(0, Math.floor(seconds));
  return `${Math.floor(whole / 60)}:${String(whole % 60).padStart(2, "0")}`;
}
var HistoryModal = class extends import_obsidian.FuzzySuggestModal {
  constructor(app, entries, replay) {
    super(app);
    this.entries = entries;
    this.replay = replay;
    this.setPlaceholder(entries.length ? "\u641C\u7D22\u5386\u53F2\u8BB0\u5F55\uFF0C\u9009\u62E9\u540E\u672C\u5730\u64AD\u653E" : "\u6682\u65E0\u5386\u53F2\uFF0C\u751F\u6210\u5B8C\u6210\u540E\u81EA\u52A8\u4FDD\u5B58");
  }
  getItems() {
    return this.entries;
  }
  getItemText(entry) {
    return `${entry.title} \xB7 ${new Date(entry.createdAt).toLocaleString()}`;
  }
  onChooseItem(entry) {
    this.replay(entry);
  }
};
