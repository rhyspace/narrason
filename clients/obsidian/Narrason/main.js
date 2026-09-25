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
  }
};
var COMPRESSION_OPTIONS = TERMINAL_CONTRACT.compressionOptions;
var SPEED_OPTIONS = TERMINAL_CONTRACT.speedOptions;
function choiceLabel(value, options) {
  var _a, _b;
  return (_b = (_a = options.find((option) => Math.abs(option.value - value) < 1e-4)) == null ? void 0 : _a.label) != null ? _b : value.toFixed(1);
}

// ../../terminal-core/typescript/terminal-core.ts
var DEFAULT_COMPRESSION_RATIO = TERMINAL_CONTRACT.defaultRequest.compression;
var DEFAULT_SPEED = TERMINAL_CONTRACT.defaultRequest.speed;
var AUTO_PERSONA_ID = TERMINAL_CONTRACT.autoPersona.id;
var AUTO_PERSONA_NAME = TERMINAL_CONTRACT.autoPersona.name;
var DEFAULT_PERSONA_ID = TERMINAL_CONTRACT.defaultSelection.persona;
var DEFAULT_SELECTED_COMPRESSION = TERMINAL_CONTRACT.defaultSelection.compression === "auto" ? null : Number(TERMINAL_CONTRACT.defaultSelection.compression);
var DEFAULT_SELECTED_SPEED = TERMINAL_CONTRACT.defaultSelection.speed === "auto" ? null : Number(TERMINAL_CONTRACT.defaultSelection.speed);
function defaultPersonaID(personas, activePersonaId) {
  var _a, _b, _c;
  const preferred = personas.find((persona) => persona.name.trim() === TERMINAL_CONTRACT.defaultRequest.personaName);
  if (preferred) return preferred.id;
  const active = personas.find((persona) => persona.id === activePersonaId);
  return (_c = (_b = active == null ? void 0 : active.id) != null ? _b : (_a = personas[0]) == null ? void 0 : _a.id) != null ? _c : "";
}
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
    __publicField(this, "toolbarMenuEl", null);
    __publicField(this, "toolbarVoiceSelectEl", null);
    __publicField(this, "toolbarVoiceDisplayEl", null);
    __publicField(this, "toolbarSpeedSelectEl", null);
    __publicField(this, "toolbarSpeedDisplayEl", null);
    __publicField(this, "toolbarRatioSelectEl", null);
    __publicField(this, "toolbarRatioDisplayEl", null);
    __publicField(this, "toolbarExpanded", false);
    __publicField(this, "toolbarMenuOpen", false);
    __publicField(this, "actionLongPressTimer", null);
    __publicField(this, "suppressNextActionClick", false);
    __publicField(this, "requestRunId", 0);
    __publicField(this, "narrationSocket", null);
    __publicField(this, "pauseTimeout", null);
    __publicField(this, "pcmPlayer", null);
    __publicField(this, "personas", []);
    __publicField(this, "activePersonaId", "");
    __publicField(this, "selectedPersonaId", AUTO_PERSONA_ID);
    __publicField(this, "requestSpeed", DEFAULT_SELECTED_SPEED);
    __publicField(this, "requestRatio", DEFAULT_SELECTED_COMPRESSION);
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
    this.registerDomEvent(document, "pointerdown", (event) => this.closeMenuOnOutsidePointer(event));
    this.registerDomEvent(window, "resize", () => this.positionToolbarMenu());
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
      action.ariaLabel = "\u5355\u51FB\u5F00\u59CB\u6216\u7ED3\u675F\u6717\u8BFB\uFF0C\u53F3\u952E\u8BBE\u7F6E\u672C\u6B21\u8BB2\u8FF0";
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
          window.setTimeout(() => {
            this.suppressNextActionClick = false;
          }, 700);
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
    var _a;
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
      const persona = this.selectedPersonaId === AUTO_PERSONA_ID ? { id: AUTO_PERSONA_ID, name: AUTO_PERSONA_NAME } : (_a = this.personas.find((item) => item.id === this.selectedPersonaId)) != null ? _a : this.personas.find((item) => item.id === defaultPersonaID(this.personas, this.activePersonaId));
      if (!persona) throw new Error("Narrason \u5C1A\u672A\u914D\u7F6E\u53EF\u7528\u7684\u8BB2\u8FF0\u4EBA\u683C\u3002");
      const speed = this.requestSpeed;
      const ratio = this.requestRatio;
      this.resetRequestOverrides();
      this.updateState({ status: "generating", message: `\u6B63\u5728\u751F\u6210 \xB7 ${persona.name}`, currentTime: 0, duration: 0 });
      await this.requestNarration(input, persona.id, speed, ratio, runId);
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
    this.toolbarMenuOpen = false;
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
    const base = `${directory}/${entry.id}`;
    await adapter.mkdir(base);
    await adapter.writeBinary(`${base}/audio.pcm`, pcm);
    await adapter.write(`${base}/script.txt`, entry.script);
    await adapter.write(`${base}/record.json`, JSON.stringify(entry));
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
      const pcm = await this.app.vault.adapter.readBinary(`${this.historyDirectory}/${entry.id.toLowerCase()}/audio.pcm`);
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
  async openToolbarSettings(view) {
    this.activeView = view;
    this.toolbarMenuOpen = true;
    this.ensurePlayerToolbar();
    await this.refreshServiceConfig(false);
    this.renderPersonaOptions();
    this.renderPlayerToolbar();
    this.positionToolbarMenu();
  }
  closeMenuOnOutsidePointer(event) {
    var _a, _b, _c;
    if (!this.toolbarMenuOpen) return;
    const target = event.target instanceof Node ? event.target : null;
    if (target && (((_a = this.toolbarEl) == null ? void 0 : _a.contains(target)) || ((_b = this.toolbarActionEl) == null ? void 0 : _b.contains(target)))) return;
    this.toolbarMenuOpen = false;
    if (!this.toolbarExpanded) {
      (_c = this.toolbarEl) == null ? void 0 : _c.remove();
      this.toolbarEl = null;
      return;
    }
    this.renderPlayerToolbar();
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
      if (this.selectedPersonaId !== AUTO_PERSONA_ID && !this.personas.some((item) => item.id === this.selectedPersonaId)) {
        this.resetRequestOverrides();
      }
      this.renderPersonaOptions();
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
    this.toolbarMenuEl = this.toolbarEl.createDiv({ cls: "narrason-player-panel" });
    const options = this.toolbarMenuEl.createDiv({ cls: "narrason-player-options" });
    const menuControls = options.createDiv({ cls: "narrason-player-menu-controls" });
    const voice = createSelectControl(menuControls);
    this.toolbarVoiceDisplayEl = voice.displayEl;
    this.toolbarVoiceSelectEl = voice.selectEl;
    this.toolbarVoiceSelectEl.ariaLabel = "\u9009\u62E9\u8BB2\u8FF0\u4EBA\u683C";
    this.toolbarVoiceSelectEl.onchange = () => {
      var _a2, _b2;
      this.selectedPersonaId = (_b2 = (_a2 = this.toolbarVoiceSelectEl) == null ? void 0 : _a2.value) != null ? _b2 : this.selectedPersonaId;
      this.renderPlayerToolbar();
    };
    const speed = createSelectControl(menuControls);
    this.toolbarSpeedDisplayEl = speed.displayEl;
    this.toolbarSpeedSelectEl = speed.selectEl;
    addOptions(this.toolbarSpeedSelectEl, [["auto", AUTO_PERSONA_NAME], ...SPEED_OPTIONS.map((option) => [String(option.value), option.label])]);
    this.toolbarSpeedSelectEl.onchange = () => {
      var _a2, _b2;
      this.requestSpeed = ((_a2 = this.toolbarSpeedSelectEl) == null ? void 0 : _a2.value) === "auto" ? null : Number((_b2 = this.toolbarSpeedSelectEl) == null ? void 0 : _b2.value) || DEFAULT_SPEED;
      this.renderPlayerToolbar();
    };
    const ratio = createSelectControl(menuControls);
    this.toolbarRatioDisplayEl = ratio.displayEl;
    this.toolbarRatioSelectEl = ratio.selectEl;
    addOptions(this.toolbarRatioSelectEl, [["auto", AUTO_PERSONA_NAME], ...COMPRESSION_OPTIONS.map((option) => [String(option.value), option.label])]);
    this.toolbarRatioSelectEl.onchange = () => {
      var _a2, _b2;
      this.requestRatio = ((_a2 = this.toolbarRatioSelectEl) == null ? void 0 : _a2.value) === "auto" ? null : Number((_b2 = this.toolbarRatioSelectEl) == null ? void 0 : _b2.value) || DEFAULT_COMPRESSION_RATIO;
      this.renderPlayerToolbar();
    };
    this.renderPersonaOptions();
  }
  resetRequestOverrides() {
    this.selectedPersonaId = AUTO_PERSONA_ID;
    this.requestSpeed = DEFAULT_SELECTED_SPEED;
    this.requestRatio = DEFAULT_SELECTED_COMPRESSION;
  }
  renderPersonaOptions() {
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
      option.text = "\u672A\u8FDE\u63A5\u670D\u52A1";
      this.toolbarVoiceSelectEl.appendChild(option);
    }
    this.toolbarVoiceSelectEl.value = this.selectedPersonaId;
  }
  updateState(next) {
    this.state = next;
    this.ensurePlayerToolbar();
    this.renderPlayerToolbar();
  }
  renderPlayerToolbar() {
    var _a, _b, _c, _d, _e, _f, _g;
    if (!this.toolbarEl || !this.toolbarPauseEl || !this.toolbarTimeEl || !this.toolbarCharacterCountsEl || !this.toolbarProgressEl || !this.toolbarVoiceSelectEl || !this.toolbarSpeedSelectEl || !this.toolbarRatioSelectEl) return;
    this.toolbarEl.toggleClass("is-visible", this.toolbarExpanded);
    this.toolbarEl.toggleClass("is-menu-open", this.toolbarMenuOpen);
    this.toolbarEl.toggleClass("is-menu-only", this.toolbarMenuOpen && !this.toolbarExpanded);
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
    this.toolbarVoiceSelectEl.value = this.selectedPersonaId;
    this.toolbarSpeedSelectEl.value = this.requestSpeed === null ? "auto" : String(this.requestSpeed);
    this.toolbarRatioSelectEl.value = this.requestRatio === null ? "auto" : String(this.requestRatio);
    const persona = this.personas.find((item) => item.id === this.selectedPersonaId);
    const personaName = this.selectedPersonaId === AUTO_PERSONA_ID ? AUTO_PERSONA_NAME : (_d = persona == null ? void 0 : persona.name) != null ? _d : "\u672A\u8FDE\u63A5";
    const speed = this.requestSpeed === null ? AUTO_PERSONA_NAME : choiceLabel(this.requestSpeed, SPEED_OPTIONS);
    const ratio = this.requestRatio === null ? AUTO_PERSONA_NAME : choiceLabel(this.requestRatio, COMPRESSION_OPTIONS);
    (_e = this.toolbarVoiceDisplayEl) == null ? void 0 : _e.setText(personaName);
    this.toolbarVoiceSelectEl.title = this.selectedPersonaId === AUTO_PERSONA_ID ? "\u4EBA\u7269\uFF1A\u81EA\u52A8\u5339\u914D" : persona ? `\u4EBA\u7269\uFF1A${persona.name}\uFF08ID\uFF1A${persona.id}\uFF09` : "\u4EBA\u7269\uFF1A\u672A\u8FDE\u63A5\u670D\u52A1";
    (_f = this.toolbarSpeedDisplayEl) == null ? void 0 : _f.setText(this.requestSpeed === null ? speed : `${speed}x`);
    this.toolbarSpeedSelectEl.title = `\u8BED\u901F\uFF1A${this.requestSpeed === null ? speed : `${speed}x`}`;
    (_g = this.toolbarRatioDisplayEl) == null ? void 0 : _g.setText(this.requestRatio === null ? ratio : `${ratio}c`);
    this.toolbarRatioSelectEl.title = `\u6587\u5B57\u538B\u7F29\uFF1A${this.requestRatio === null ? ratio : `${ratio}c`}`;
    this.positionToolbarMenu();
  }
  positionToolbarMenu() {
    var _a, _b, _c;
    if (!this.toolbarExpanded && !this.toolbarMenuOpen || !this.toolbarMenuEl || !this.toolbarActionEl || !this.toolbarEl) return;
    const owner = (_a = this.toolbarActionEl.closest(".view-header")) != null ? _a : this.toolbarActionEl.parentElement;
    const ownerRect = owner == null ? void 0 : owner.getBoundingClientRect();
    const actionRect = this.toolbarActionEl.getBoundingClientRect();
    const toolbarRect = this.toolbarEl.getBoundingClientRect();
    const viewportWidth = document.documentElement.clientWidth || window.innerWidth;
    const minimumLeft = Math.max(8, ((_b = ownerRect == null ? void 0 : ownerRect.left) != null ? _b : 0) + 8);
    const maximumRight = Math.min(viewportWidth - 8, ((_c = ownerRect == null ? void 0 : ownerRect.right) != null ? _c : viewportWidth) - 8);
    const availableWidth = Math.max(0, maximumRight - minimumLeft);
    const panelWidth = Math.min(148, availableWidth);
    this.toolbarMenuEl.style.width = `${Math.round(panelWidth)}px`;
    const targetLeft = actionRect.right - panelWidth;
    const clampedLeft = Math.max(minimumLeft, Math.min(targetLeft, maximumRight - panelWidth));
    this.toolbarMenuEl.style.left = `${Math.round(clampedLeft - toolbarRect.left)}px`;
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
      button.setDisabled(false).setButtonText("\u6D4B\u8BD5\u8FDE\u63A5");
    }));
    section.createDiv({ cls: "narrason-settings-note", text: "\u6CA1\u6709 API Key\u3001\u6A21\u578B\u6216\u97F3\u8272\u914D\u7F6E\u9879\u3002\u70B9\u51FB\u7B14\u8BB0\u6807\u9898\u680F\u7684\u58F0\u6CE2\u56FE\u6807\u5373\u53EF\u6717\u8BFB\uFF1B\u53F3\u952E\u6216\u957F\u6309\u56FE\u6807\u53EF\u9009\u62E9\u672C\u6B21\u4F7F\u7528\u7684\u4EBA\u7269\u3001\u538B\u7F29\u6BD4\u4F8B\u548C\u8BED\u901F\u3002" });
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
function createSelectControl(parent) {
  const control = parent.createDiv({ cls: "narrason-player-select-control" });
  const displayEl = control.createDiv({ cls: "narrason-player-select-display" });
  const selectEl = control.createEl("select", { cls: "narrason-player-select-native" });
  return { displayEl, selectEl };
}
function addOptions(select, options) {
  for (const [value, label] of options) {
    const option = document.createElement("option");
    option.value = value;
    option.text = label;
    select.appendChild(option);
  }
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
