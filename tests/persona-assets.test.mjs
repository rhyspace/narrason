import assert from "node:assert/strict";
import { mkdir, mkdtemp, readFile, readdir, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { ConfigStore, createDefaultConfig } from "../dist/node/config.js";

test("legacy assets migrate by persona ID, keep bytes and hydrate every client after restart", async () => {
  const root = await mkdtemp(join(tmpdir(), "narrason-persona-assets-"));
  try {
    const assets = join(root, "shared", "Avatars");
    await writeFile(join(root, ".env"), `NARRASON_PERSONA_ASSETS_DIR=${JSON.stringify(assets)}\n`);
    await mkdir(join(root, ".narrason", "voice-masters"), { recursive: true });
    const legacy = createDefaultConfig();
    legacy.personas[0].avatar = "data:image/png;base64,YXZhdGFy";
    legacy.personas[0].voice.identities[0].masterFile = ".narrason/voice-masters/old.wav";
    legacy.personas[0].voice.identities[0].flashVoiceId = "flash-original";
    legacy.personas[0].voice.identities[0].plusVoiceId = "plus-original";
    const original = JSON.stringify(legacy);
    await writeFile(join(root, ".narrason", "config.json"), original);
    await writeFile(join(root, ".narrason", "voice-masters", "old.wav"), "unchanged-audio");
    const store = new ConfigStore(root); await store.init();
    const person = store.config.personas[0];
    assert.match(person.avatarFile, /^Avatars\/default\/avatar\/[a-f0-9]{64}\.png$/);
    assert.match(person.voice.identities[0].masterFile, /^Avatars\/default\/voices\/voice_1\/masters\/[a-f0-9]{64}\.wav$/);
    assert.equal((await store.masterAudio("default", "voice_1")).bytes.toString(), "unchanged-audio");
    assert.equal(await readFile(join(root, ".narrason", "voice-masters", "old.wav"), "utf8"), "unchanged-audio");
    const disk = JSON.parse(await readFile(store.configPath, "utf8"));
    assert.equal(disk.personas[0].avatar, undefined);
    assert.equal(disk.personas[0].avatarFile, person.avatarFile);
    const manifest = JSON.parse(await readFile(join(assets, "default", "persona.json"), "utf8"));
    assert.equal(manifest.voice.identities[0].flashVoiceId, "flash-original");
    assert.equal(manifest.voice.identities[0].plusVoiceId, "plus-original");
    const backups = await readdir(join(store.stateDir, "migration-backups", "persona-assets"));
    assert.equal(await readFile(join(store.stateDir, "migration-backups", "persona-assets", backups[0]), "utf8"), original);
    const restarted = new ConfigStore(root); await restarted.init();
    assert.equal(restarted.config.personas[0].avatar, legacy.personas[0].avatar);
    assert.equal(restarted.revision, store.revision);

    const renamed = restarted.config;
    renamed.personas[0].id = "renamed"; renamed.activePersonaId = "renamed";
    await restarted.saveConfig(renamed);
    assert.match(restarted.config.personas[0].avatarFile, /^Avatars\/renamed\//);
    assert.match(restarted.config.personas[0].voice.identities[0].masterFile, /^Avatars\/renamed\/voices\/voice_1\//);
    assert.equal((await restarted.masterAudio("renamed", "voice_1")).bytes.toString(), "unchanged-audio");
    const clear = restarted.config; clear.personas[0].avatar = "";
    await restarted.saveConfig(clear);
    assert.equal(restarted.config.personas[0].avatarFile, undefined);
  } finally { await rm(root, { recursive: true, force: true }); }
});

test("missing canonical artwork never replaces the saved configuration with defaults", async () => {
  const root = await mkdtemp(join(tmpdir(), "narrason-assets-missing-"));
  try {
    const store = new ConfigStore(root); await store.init();
    const config = store.config;
    config.personas[0].avatar = "data:image/png;base64,YQ==";
    await store.saveConfig(config);
    const original = await readFile(store.configPath);
    await rm(join(store.stateDir, "Avatars"), { recursive: true });
    await assert.rejects(() => new ConfigStore(root).init(), /ENOENT/);
    assert.deepEqual(await readFile(store.configPath), original);
    config.personas[0].voice.identities[0].masterFile = ".narrason/../../.env";
    await assert.rejects(() => store.saveConfig(config), /非法/);
  } finally { await rm(root, { recursive: true, force: true }); }
});
