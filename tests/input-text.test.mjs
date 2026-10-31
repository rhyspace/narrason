import test from "node:test";
import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { recoverClipboardText } from "../dist/engine/input-text.js";
import { createDefaultConfig } from "../dist/engine/config.js";
import { NarrationPipeline } from "../dist/engine/pipeline.js";

const corrupt = (text) => new TextDecoder("windows-1252").decode(Buffer.from(text, "utf8"));

test("recovers the observed clipboard encoding without changing valid Unicode", () => {
  const original = "【Lumi】\u2028中文正文，金额 100 元。\n已经正常的中文 🙂";
  const broken = corrupt("【Lumi】") + "\u2028" + corrupt("中文正文，金额 100 元。") + "\n已经正常的中文 🙂";
  assert.equal(recoverClipboardText(broken), original);
  assert.equal(recoverClipboardText(recoverClipboardText(broken)), original);
  for (const valid of ["【Manni】中文正文。", "café déjà vu — £20 €30", "Ã© Â£", "const bytes = [0xe3, 0x80, 0x90];", "🙂\n<article>正常中文</article>"]) {
    assert.equal(recoverClipboardText(valid), valid);
  }
  assert.equal(recoverClipboardText("ã€\u0090Lumiã€‘"), "【Lumi】");
});

test("recovered aliases choose the earliest persona and skip classification before TTS", async () => {
  const root = await mkdtemp(join(tmpdir(), "narrason-clipboard-alias-"));
  try {
    const config = createDefaultConfig();
    config.provider.billingMode = "payg";
    config.provider.llmModel = "test-llm";
    config.personas[0].aliases = ["Manni"];
    config.personas[0].tags = ["技术"];
    config.personas[0].voice.identities[0].flashVoiceId = "manni-voice";
    const lumi = structuredClone(config.personas[0]);
    lumi.id = "maoxt";
    lumi.name = "Lumi";
    lumi.aliases = ["毛晓彤"];
    lumi.tags = [];
    lumi.voice.identities[0].flashVoiceId = "lumi-voice";
    config.personas.push(lumi);
    const rewrites = [];
    const voices = [];
    const pipeline = new NarrationPipeline(root, { ttsTransport: "http", fetchImpl: async (url, init) => {
      if (String(url).includes("/responses")) {
        const body = JSON.parse(init.body);
        assert.notEqual(body.temperature, 0, "alias match must not call the classifier");
        rewrites.push(body);
        return Response.json({ output: [{ type: "message", content: [{ type: "output_text", text: "正常的口播稿。" }] }] });
      }
      if (String(url).includes("SpeechSynthesizer")) {
        voices.push(JSON.parse(init.body).input.voice);
        return Response.json({ output: { audio: { url: "https://audio.test/alias.mp3" } } });
      }
      if (String(url) === "https://audio.test/alias.mp3") return new Response(Buffer.from("ID3audio"));
      throw new Error(`Unexpected URL: ${url}`);
    } });
    for (const [text, persona, voice, consumed] of [
      ["【Lumi】\u2028技术正文。后面【Manni】不会切换。", "maoxt", "lumi-voice", "Lumi"],
      ["【Manni】技术正文。后面【Lumi】不会切换。", "default", "manni-voice", "Manni"],
      ["【毛晓彤】技术正文。", "maoxt", "lumi-voice", "毛晓彤"],
    ]) {
      const result = await pipeline.synthesize({ model: "narrason-flash", input: corrupt(text), voice: "auto", response_format: "mp3" }, config, { dashscopeApiKey: "test", tokenPlanApiKey: "" });
      assert.equal(result.persona.id, persona);
      assert.equal(voices.at(-1), voice);
      const prompt = rewrites.at(-1).input.find((entry) => entry.role === "user").content;
      assert.match(prompt, /技术正文/u);
      assert.equal(prompt.includes(`【${consumed}】`), false);
      assert.equal(result.textStats.inputChars, text.length);
    }
    assert.equal(rewrites.length, 3, "display names and aliases each perform one oralization without classification");
  } finally { await rm(root, { recursive: true, force: true }); }
});
