import assert from "node:assert/strict";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { ConfigStore } from "../dist/node/config.js";
import { createNarrasonRuntime, createNarrasonServer } from "../dist/node/http.js";

async function fixture(run) {
  const root = await mkdtemp(join(tmpdir(), "narrason-voice-deletion-"));
  const originalFetch = globalThis.fetch;
  let server;
  try {
    const { runtime } = await createNarrasonRuntime(root);
    await runtime.store.saveApiKey("payg", "test-key");
    const config = runtime.store.config;
    const person = config.personas[0];
    person.voice.identities[0].flashVoiceId = "kept-flash";
    person.voice.identities[0].plusVoiceId = "kept-plus";
    person.voice.identities.push({ ...structuredClone(person.voice.identities[0]), id: "extra", name: "第二组", flashVoiceId: "removed-flash", plusVoiceId: "removed-plus", masterFile: ".narrason/archive.wav" });
    await runtime.store.saveConfig(config);
    await writeFile(join(runtime.store.stateDir, "archive.wav"), "local-master");
    const calls = [];
    let provider = () => Response.json({ output: {} });
    globalThis.fetch = async (url, init) => {
      if (String(url).includes("/customization")) {
        assert.equal(String(url), "https://dashscope.aliyuncs.com/api/v1/services/audio/tts/customization");
        assert.equal(init.headers.authorization, "Bearer test-key");
        const body = JSON.parse(init.body);
        assert.equal(body.model, "voice-enrollment");
        assert.equal(body.input.action, "delete_voice");
        calls.push(body.input.voice_id);
        return provider(body.input.voice_id);
      }
      return originalFetch(url, init);
    };
    server = createNarrasonServer(runtime);
    await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
    const base = `http://127.0.0.1:${server.address().port}`;
    const request = (path, body, headers) => originalFetch(base + path, {
      method: body === undefined ? "GET" : "POST", headers: { "content-type": "application/json", ...headers },
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
    });
    const save = (body, revision) => originalFetch(base + "/api/config", {
      method: "PUT", headers: { "content-type": "application/json", "x-narrason-cloud-voice-deletion": "1", ...(revision ? { "if-match": revision } : {}) }, body: JSON.stringify(body),
    });
    await run({ root, runtime, calls, save, request, setProvider: (next) => { provider = next; } });
  } finally {
    globalThis.fetch = originalFetch;
    if (server) await new Promise((resolve) => server.close(resolve));
    await rm(root, { recursive: true, force: true });
  }
}

test("sound deletion removes both model voices after save and preserves the local master", async () => {
  await fixture(async ({ runtime, calls, save }) => {
    const draft = runtime.store.config;
    draft.personas[0].voice.identities.splice(1, 1);
    const response = await save(draft, runtime.store.revision);
    assert.equal(response.status, 200);
    const result = await response.json();
    assert.equal(result.cloudVoiceDeletion.pendingCount, 0);
    assert.deepEqual(calls, ["removed-flash", "removed-plus"]);
    assert.equal(result.config.personas[0].voice.identities.length, 1);
    assert.equal(await readFile(join(runtime.store.stateDir, "archive.wav"), "utf8"), "local-master");
  });
});

test("an old client with a local-only deletion confirmation cannot trigger cloud deletion", async () => {
  await fixture(async ({ runtime, calls, request }) => {
    const draft = runtime.store.config; draft.personas[0].voice.identities.pop();
    // Import shares the config-removal contract and must also reject an outdated client.
    const response = await request("/api/import", draft);
    assert.equal(response.status, 409);
    assert.match((await response.json()).error, /新版 App/u);
    assert.equal(runtime.store.config.personas[0].voice.identities.length, 2);
    assert.deepEqual(calls, []);
  });
});

test("persona deletion deduplicates IDs and protects every remaining sound's shared references", async () => {
  await fixture(async ({ runtime, calls, save }) => {
    const config = runtime.store.config;
    const other = structuredClone(config.personas[0]);
    other.id = "survivor"; other.name = "保留的讲述者"; other.aliases = []; other.tags = [];
    other.voice.identities = [other.voice.identities[0]];
    other.voice.identities[0].flashVoiceId = "removed-flash";
    other.voice.identities[0].flashVoices = [{ voiceId: "removed-flash" }];
    config.personas.push(other);
    config.personas[0].voice.identities[1].plusVoiceId = "kept-plus";
    await runtime.store.saveConfig(config);
    const latest = runtime.store.config;
    latest.personas.shift(); latest.activePersonaId = "survivor";
    const response = await save(latest);
    assert.equal(response.status, 200);
    assert.deepEqual(calls, ["kept-flash", "removed-plus"]);
    assert.equal(runtime.store.config.personas[0].id, "survivor");
  });
});

test("partial failure survives restart and retries only the failed voice; stale resurrection is rejected", async () => {
  await fixture(async ({ root, runtime, calls, save, setProvider }) => {
    setProvider((id) => id === "removed-plus" ? Response.json({ code: "ServiceUnavailable", message: "temporary" }, { status: 503 }) : Response.json({ output: {} }));
    const original = runtime.store.config;
    const draft = structuredClone(original); draft.personas[0].voice.identities.pop();
    const result = await (await save(draft)).json();
    assert.equal(result.config.personas[0].voice.identities.length, 1);
    assert.equal(result.cloudVoiceDeletion.pendingCount, 1);
    assert.equal(result.cloudVoiceDeletion.pending[0].voiceId, "removed-plus");
    assert.match(result.cloudVoiceDeletion.message, /尚未删除/u);
    const restarted = new ConfigStore(root); await restarted.init();
    assert.equal(restarted.voiceDeletions.summary().pendingCount, 1);
    setProvider(() => Response.json({ code: "VoiceNotFound", message: "Voice not found" }, { status: 404 }));
    assert.equal((await restarted.retryVoiceDeletions()).pendingCount, 0);
    assert.deepEqual(calls, ["removed-flash", "removed-plus", "removed-plus"]);
    await assert.rejects(() => restarted.saveConfig(original), /已删除或正在删除/u);
  });
});

test("missing model/endpoint is a failure, and invalid last-person/sound deletion never reaches cloud", async () => {
  await fixture(async ({ runtime, calls, save, setProvider }) => {
    const config = runtime.store.config;
    const noPeople = structuredClone(config); noPeople.personas = [];
    assert.notEqual((await save(noPeople)).status, 200);
    const noSounds = structuredClone(config); noSounds.personas[0].voice.identities = [];
    assert.notEqual((await save(noSounds)).status, 200);
    assert.deepEqual(calls, []);
    setProvider(() => Response.json({ code: "InvalidParameter", message: "Model does not exist" }, { status: 404 }));
    config.personas[0].voice.identities.pop();
    const result = await (await save(config)).json();
    assert.equal(result.cloudVoiceDeletion.pendingCount, 2);
    assert.match(result.cloudVoiceDeletion.pending[0].error, /Model does not exist/u);
  });
});

test("staging before a failed config commit keeps IDs durable and never deletes currently referenced voices", async () => {
  await fixture(async ({ root, runtime, calls }) => {
    const draft = runtime.store.config; draft.personas[0].voice.identities.pop();
    runtime.store.writeConfig = async () => { throw new Error("disk failure"); };
    await assert.rejects(() => runtime.store.saveConfig(draft), /disk failure/u);
    const restarted = new ConfigStore(root); await restarted.init();
    assert.equal(restarted.voiceDeletions.summary().pendingCount, 2);
    assert.equal((await restarted.retryVoiceDeletions()).pendingCount, 0);
    assert.deepEqual(calls, []);
    assert.equal(restarted.config.personas[0].voice.identities.length, 2);
  });
});

test("config mutation lock rejects a stale save after deletion, and recloning alone does not delete voices", async () => {
  await fixture(async ({ runtime, calls, save, setProvider }) => {
    const initial = runtime.store.config;
    await runtime.store.saveClonedVoiceId("default", "extra", "qwen-audio-3.0-tts-flash", "new-flash");
    assert.deepEqual(calls, []);
    const revision = runtime.store.revision;
    const draft = runtime.store.config; draft.personas[0].voice.identities.pop();
    let unblock;
    const blocked = new Promise((resolve) => { unblock = resolve; });
    let entered;
    const started = new Promise((resolve) => { entered = resolve; });
    setProvider(async () => { entered(); await blocked; return Response.json({ output: {} }); });
    const deletion = save(draft, revision);
    await started;
    const competing = save(initial, revision);
    unblock();
    assert.equal((await deletion).status, 200);
    const stale = await competing;
    assert.equal(stale.status, 409);
    assert.match((await stale.json()).error, /配置已发生变化/u);
    assert.equal(runtime.store.config.personas[0].voice.identities.length, 1);
    assert.deepEqual(calls, ["new-flash", "removed-plus", "removed-flash"]);
  });
});


test("regeneration retains versions; selection does not delete; individual deletion protects shared versions", async () => {
  await fixture(async ({ runtime, calls, save }) => {
    for (const model of ["qwen-audio-3.1-tts-flash", "qwen-audio-3.0-tts-flash", "qwen-audio-3.0-tts-plus"]) {
      await runtime.store.saveClonedVoiceId("default", "voice_1", model, `${model}-first`);
      await runtime.store.saveClonedVoiceId("default", "voice_1", model, `${model}-latest`);
    }
    let draft = runtime.store.config;
    let sound = draft.personas[0].voice.identities[0];
    assert.equal(sound.flash31Voices.length, 2);
    assert.equal(sound.flashVoices.length, 3);
    assert.equal(sound.plusVoices.length, 3);
    assert.equal(sound.flash31VoiceId, "qwen-audio-3.1-tts-flash-latest");
    sound.flash31VoiceId = sound.flash31Voices[0].voiceId;
    assert.equal((await save(draft)).status, 200);
    assert.deepEqual(calls, []);
    draft = runtime.store.config; sound = draft.personas[0].voice.identities[0];
    const deleted = sound.flash31Voices.shift().voiceId;
    sound.flash31VoiceId = sound.flash31Voices[0].voiceId;
    assert.equal((await save(draft)).status, 200);
    assert.deepEqual(calls, [deleted]);
    draft = runtime.store.config; sound = draft.personas[0].voice.identities[0];
    draft.personas[0].voice.identities[1].flash31Voices = structuredClone(sound.flash31Voices);
    sound.flash31Voices = []; sound.flash31VoiceId = "";
    assert.equal((await save(draft)).status, 200);
    assert.deepEqual(calls, [deleted]);
    assert.equal(runtime.store.config.personas[0].voice.identities[0].flash31Voices.length, 0);
  });
});

test("clone preview uses selected generation from requested sound rather than active sound", async () => {
  const { NarrationPipeline } = await import("../dist/node/pipeline.js");
  await fixture(async ({ runtime }) => {
    const config = runtime.store.config;
    const pipeline = new NarrationPipeline("/private/tmp");
    let voice;
    pipeline.synthesizeSegment = async (args) => { voice = args.voiceId; return { bytes: Buffer.from("mock") }; };
    await pipeline.previewClonedVoice({ personaId: "default", identityId: "extra", model: "qwen-audio-3.0-tts-flash", text: "测试", config, credentials: runtime.store.secrets });
    assert.equal(voice, "removed-flash");
    await runtime.store.saveClonedVoiceId("default", "extra", "qwen-audio-3.1-tts-flash", "selected-31");
    await pipeline.previewClonedVoice({ personaId: "default", identityId: "extra", model: "qwen-audio-3.1-tts-flash", text: "测试", config: runtime.store.config, credentials: runtime.store.secrets });
    assert.equal(voice, "selected-31");
  });
});
