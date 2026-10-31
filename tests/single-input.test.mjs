import test from "node:test";
import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { ConfigStore, createDefaultConfig } from "../dist/engine/config.js";
import { NarrationPipeline } from "../dist/engine/pipeline.js";

const credentials = { dashscopeApiKey: "test", tokenPlanApiKey: "test-plan" };
const request = { model: "narrason-flash", input: "测试原文。", voice: "default", response_format: "pcm" };
function configFor(mode = "single-input") {
  const config = createDefaultConfig();
  config.provider.billingMode = "payg";
  config.provider.llmModel = "qwen-plus";
  if (mode) config.server.synthesisMode = mode;
  config.personas[0].voice.identities[0].flashVoiceId = "existing-flash";
  config.personas[0].voice.identities[0].plusVoiceId = "existing-plus";
  return config;
}

function harness({ text = "第一句。\n\n第二句。", beforeComplete = async () => {}, failFirst = false, failAfterAudio = false } = {}) {
  const sockets = [];
  const llmBodies = [];
  let completed = 0;
  class Socket extends EventTarget {
    readyState = 0;
    messages = [];
    constructor() {
      super();
      this.ordinal = sockets.length;
      sockets.push(this);
      queueMicrotask(() => { this.readyState = 1; this.dispatchEvent(new Event("open")); });
    }
    event(event, taskId, extra = {}) {
      this.dispatchEvent(new MessageEvent("message", { data: JSON.stringify({ header: { event, task_id: taskId, ...extra } }) }));
    }
    send(data) {
      const message = JSON.parse(data);
      this.messages.push(message);
      const { action, task_id: taskId } = message.header;
      if (action === "run-task") {
        this.llmCompletedAtStart = completed;
        queueMicrotask(() => this.event("task-started", taskId));
      } else if (action === "continue-task") {
        if (failFirst && this.ordinal === 0 && !failAfterAudio) {
          queueMicrotask(() => this.event("task-failed", taskId, { error_message: "Allocated quota exceeded" }));
        } else {
          this.dispatchEvent(new MessageEvent("message", { data: Uint8Array.from([1, 0]) }));
          this.dispatchEvent(new MessageEvent("message", { data: Uint8Array.from([2, 0]) }));
          if (failAfterAudio) queueMicrotask(() => this.event("task-failed", taskId, { error_message: "Allocated quota exceeded" }));
        }
      } else if (action === "finish-task") {
        queueMicrotask(() => this.event("task-finished", taskId));
      }
    }
    close() { this.readyState = 3; this.dispatchEvent(new Event("close")); }
  }
  const pipeline = new NarrationPipeline("/private/tmp", {
    webSocketFactory: () => new Socket(),
    fetchImpl: async (_url, init) => {
      llmBodies.push(JSON.parse(init.body));
      const encoder = new TextEncoder();
      const delta = (value) => encoder.encode(`data:${JSON.stringify({ type: "response.output_text.delta", delta: value })}\n\n`);
      return new Response(new ReadableStream({
        async start(controller) {
          controller.enqueue(delta("<narrason-title>测试标题</narrason-title>\n"));
          controller.enqueue(delta(text));
          await beforeComplete();
          completed += 1;
          controller.enqueue(encoder.encode('data:{"type":"response.completed"}\n\n'));
          controller.close();
        },
      }), { headers: { "content-type": "text/event-stream" } });
    },
  });
  return { pipeline, sockets, llmBodies };
}

test("single-input waits for the whole script, preserves paragraphs/tags and streams native PCM before completion", async () => {
  const scripts = [];
  const audio = [];
  const h = harness({ text: "[serious]第一句。\n\n[curious]第二句。", beforeComplete: async () => { assert.equal(h.sockets.length, 0); } });
  const result = await h.pipeline.synthesize(request, configFor(), credentials, {
    onScript: (text) => scripts.push(text),
    onAudioChunk: (bytes) => {
      assert.equal(h.sockets[0].messages.some((m) => m.header.action === "finish-task"), false);
      audio.push(Buffer.from(bytes));
    },
  });
  assert.equal(h.sockets.length, 1);
  assert.equal(h.sockets[0].llmCompletedAtStart, 1);
  assert.equal(h.sockets[0].messages[0].payload.parameters.enable_ssml, true);
  const submits = h.sockets[0].messages.filter((m) => m.header.action === "continue-task");
  assert.equal(submits.length, 1);
  assert.equal(submits[0].payload.input.text, scripts.join(""));
  assert.equal(scripts.join(""), "[serious]第一句。\n\n[curious]第二句。");
  assert.equal(h.sockets[0].messages[0].payload.parameters.voice, "existing-flash");
  assert.equal(result.displayTitle, "测试标题");
  assert.equal(result.timings.mergeMs, 0);
  assert.deepEqual(result.bytes, Buffer.concat(audio));
  assert.equal(audio.length, 2);
});

test("existing readers keep duplex sentence commits and SSML disabled", async () => {
  // An ordinary reader follows the global duplex default.
  const config = configFor(null); delete config.personas[0].performance.synthesisMode;
  const legacy = harness();
  await legacy.pipeline.synthesize(request, config, credentials);
  assert.equal(legacy.sockets[0].messages[0].payload.parameters.enable_ssml, false);
  assert.equal(legacy.sockets[0].messages.filter((m) => m.header.action === "continue-task").length, 2);
});

test("single-input preserves complete-pipeline paid fallback before audio only", async () => {
  const config = configFor(); config.provider.billingMode = "auto";
  config.engine.defaultModel = "qwen-audio-3.0-tts-plus";
  const h = harness({ failFirst: true });
  const result = await h.pipeline.synthesize({ ...request, model: "narrason-auto" }, config, credentials);
  assert.equal(h.llmBodies.length, 2);
  assert.equal(h.sockets.length, 2);
  assert.match(result.fallbackReason, /quota/u);
  assert.match(h.sockets[0].messages[0].payload.model, /plus$/u);
  assert.match(h.sockets[1].messages[0].payload.model, /flash$/u);
  for (const socket of h.sockets) assert.equal(socket.messages.filter((m) => m.header.action === "continue-task").length, 1);
  const partial = harness({ failFirst: true, failAfterAudio: true });
  await assert.rejects(() => partial.pipeline.synthesize({ ...request, model: "narrason-auto" }, config, credentials));
  assert.equal(partial.llmBodies.length, 1);
});

test("oversized single-input script fails before opening a TTS task", async () => {
  const h = harness({ text: "文".repeat(20_001) });
  await assert.rejects(() => h.pipeline.synthesize(request, configFor(), credentials), /20,000/u);
  assert.equal(h.sockets.length, 0);
});

test("cancelling oralization never opens a single-input TTS task", async () => {
  const abort = new AbortController();
  const h = harness({ beforeComplete: async () => abort.abort() });
  await assert.rejects(() => h.pipeline.synthesize(request, configFor(), credentials, { signal: abort.signal }));
  assert.equal(h.sockets.length, 0);
});

test("session-v1 append input uses the opted-in single submission without changing protocol", async () => {
  const h = harness();
  async function* inputs() { yield "第一部分。"; yield "第二部分。"; }
  await h.pipeline.synthesizeStream({ model: request.model, voice: request.voice, response_format: "pcm" }, inputs(), configFor(), credentials);
  assert.match(JSON.stringify(h.llmBodies[0]), /第一部分/u);
  assert.match(JSON.stringify(h.llmBodies[0]), /第二部分/u);
  assert.equal(h.sockets[0].messages.filter((m) => m.header.action === "continue-task").length, 1);
});

test("save/reload keeps the per-reader mode and leaves other readers unchanged", async () => {
  const root = await mkdtemp(join(tmpdir(), "narrason-single-config-"));
  try {
    const store = new ConfigStore(root); await store.init();
    const original = store.config;
    const next = structuredClone(original);
    const copy = structuredClone(next.personas[0]); copy.id = "test"; copy.name = "测试讲述者"; copy.aliases = [];
    copy.performance.synthesisMode = "single-input"; next.personas.push(copy);
    await store.saveConfig(next);
    const reopened = new ConfigStore(root); await reopened.init();
    assert.deepEqual(reopened.config.personas[0], original.personas[0]);
    assert.equal(reopened.config.personas[1].performance.synthesisMode, "single-input");
    assert.equal(reopened.config.activePersonaId, original.activePersonaId);
  } finally { await rm(root, { recursive: true, force: true }); }
});

test("rich-language rules are opt-in, legacy-compatible and keep the title envelope separate", async () => {
  const { controlTags, effectTags } = await import("../dist/engine/qwen-rich-language-rules.js");
  assert.equal(controlTags.length, 23);
  assert.equal(effectTags.length, 7);
  for (const [mode, enabled, tendency, expected] of [
    ["single-input", undefined, "尽可能多但合适", true],
    ["single-input", true, "", true],
    ["single-input", false, "保留我的倾向", false],
    ["single-input", undefined, "", false],
    ["duplex", true, "保留我的倾向", true],
  ]) {
    const config = configFor(mode);
    config.personas[0].language.richLanguageTags = tendency;
    if (enabled !== undefined) config.personas[0].language.richLanguageTagsEnabled = enabled;
    const original = JSON.stringify(config);
    const h = harness();
    await h.pipeline.synthesize(request, config, credentials);
    const prompt = JSON.stringify(h.llmBodies[0]);
    assert.equal(prompt.includes("控制标签："), expected);
    if (expected) {
      for (const tag of [...controlTags, ...effectTags]) assert.ok(prompt.includes(`[${tag}]`));
      assert.ok(prompt.includes("正文只允许上述官方富语言标签"));
      assert.ok(prompt.includes("不能用于实现精确时长"));
      assert.ok(prompt.includes("人物自定义倾向"));
    } else assert.ok(prompt.includes("不要输出任何其他标签或说明"));
    assert.equal(JSON.stringify(config), original);
  }
});
