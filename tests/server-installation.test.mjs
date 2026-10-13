import test from "node:test";
import assert from "node:assert/strict";
import { mkdir, mkdtemp, readFile, rm, stat, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { ConfigStore } from "../dist/node/config.js";
import { createNarrasonRuntime } from "../dist/node/http.js";
import { installFiles, registration } from "../scripts/install-macos-server.mjs";

test("installed service retains config, secrets, voices and logs after source and installer removal", async () => {
  const directory = await mkdtemp(join(tmpdir(), "narrason-install-"));
  try {
    const source = join(directory, "Source");
    const payload = join(directory, "Installer");
    const home = join(directory, "Other user", ".narrason");
    const store = new ConfigStore(source);
    await store.init();
    await store.saveApiKey("payg", "private-fixture-key");
    const config = store.config;
    config.personas[0].name = "迁移保留的人物";
    await store.saveConfig(config);
    await writeFile(join(store.stateDir, "voice-masters.wav"), "original audio");
    await writeFile(join(store.stateDir, "request-log.json"), '{"version":1,"records":[]}');
    const originalConfig = await readFile(store.configPath);
    for (const name of ["bin/node", "dist/node/index.js", "dist/client/index.html", ".narrason-server-installation"]) {
      await mkdir(join(payload, name, ".."), { recursive: true });
      await writeFile(join(payload, name), "fixture");
    }
    await installFiles({ payload, home, migrateFrom: source });
    await rm(source, { recursive: true });
    await rm(payload, { recursive: true });
    const { runtime } = await createNarrasonRuntime(join(home, "server"), home);
    assert.equal(runtime.store.config.personas[0].name, "迁移保留的人物");
    assert.equal(runtime.store.secrets.dashscopeApiKey, "private-fixture-key");
    assert.deepEqual(await readFile(runtime.store.configPath), originalConfig);
    assert.equal(await readFile(join(home, "voice-masters.wav"), "utf8"), "original audio");
    assert.equal((await stat(home)).mode & 0o777, 0o700);
    assert.equal((await stat(join(home, ".env"))).mode & 0o777, 0o600);
    assert.equal(runtime.store.envPath, join(home, ".env"));
    assert.match(registration(home, true), /<key>NARRASON_HOME<\/key>/);
    assert.ok(registration(home).includes(join(home, "server/bin/node")));
    assert.ok(!registration(home).includes(source));
    await assert.rejects(() => installFiles({ payload, home }), /已存在/);
  } finally { await rm(directory, { recursive: true, force: true }); }
});

test("incomplete legacy source cannot be migrated into silent defaults", async () => {
  const directory = await mkdtemp(join(tmpdir(), "narrason-install-fail-"));
  try {
    const payload = join(directory, "Installer");
    for (const name of ["bin/node", "dist/node/index.js", "dist/client/index.html", ".narrason-server-installation"]) {
      await mkdir(join(payload, name, ".."), { recursive: true });
      await writeFile(join(payload, name), "fixture");
    }
    const home = join(directory, ".narrason");
    await assert.rejects(() => installFiles({ payload, home, migrateFrom: join(directory, "Missing") }), /ENOENT/);
    await assert.rejects(() => stat(home), /ENOENT/);
    const xml = registration(join(directory, "A&B"));
    assert.match(xml, /A&amp;B/);
    assert.doesNotMatch(xml, /<true\/>/);
  } finally { await rm(directory, { recursive: true, force: true }); }
});

test("explicit service home resolves relative avatar resources beside its credentials", async () => {
  const directory = await mkdtemp(join(tmpdir(), "narrason-home-"));
  try {
    const home = join(directory, ".narrason");
    const runtime = join(home, "server");
    await mkdir(home, { recursive: true });
    await writeFile(join(home, ".env"), 'NARRASON_PERSONA_ASSETS_DIR="shared/Avatars"\n');
    const store = new ConfigStore(runtime, home);
    await store.init();
    const config = store.config;
    const bytes = Buffer.from("fixture avatar");
    config.personas[0].avatar = `data:image/png;base64,${bytes.toString("base64")}`;
    await store.saveConfig(config);
    const reference = store.config.personas[0].avatarFile;
    assert.deepEqual(await readFile(join(home, "shared", reference)), bytes);
    const reopened = new ConfigStore(runtime, home);
    await reopened.init();
    assert.equal(reopened.config.personas[0].avatar, config.personas[0].avatar);
  } finally { await rm(directory, { recursive: true, force: true }); }
});
