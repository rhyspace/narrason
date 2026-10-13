import { cp, mkdir, rename, writeFile, readFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { resolve, join } from 'node:path';
import { execFileSync } from 'node:child_process';
import assert from 'node:assert/strict';
const base = 'http://127.0.0.1:17831';
const home = join(homedir(), '.narrason');
const runtime = join(home, 'server');
const output = resolve('outputs/single-input-readers-20261004');
const backup = join(home, 'migration-backups', 'single-input-' + Date.now());
const health = await (await fetch(base + '/health')).json();
assert.equal(health.queue.active, 0); assert.equal(health.queue.queued, 0);
const before = await (await fetch(base + '/api/config')).json();
await mkdir(backup, { recursive: true, mode: 0o700 });
await cp(join(runtime, 'dist'), join(backup, 'dist'), { recursive: true });
await cp(join(home, 'config.json'), join(backup, 'config.json'));
await writeFile(join(output, 'config-before.json'), JSON.stringify(before.config, null, 2), { mode: 0o600 });
await cp(resolve('dist/NarrasonServer/dist/node/index.js'), join(runtime, 'dist/node/index.js.next'));
await rename(join(runtime, 'dist/node/index.js.next'), join(runtime, 'dist/node/index.js'));
await cp(resolve('dist/NarrasonServer/dist/client'), join(runtime, 'dist/client'), { recursive: true });
const target = `gui/${process.getuid()}/com.openai.rarrason.prototype`;
execFileSync('/bin/launchctl', ['kickstart', '-k', target]);
let restored = false;
for (let i = 0; i < 24; i++) {
  try { const r = await fetch(base + '/health'); if (r.ok && (await r.json()).status === 'ok') { restored = true; break; } } catch {}
  await new Promise(done => setTimeout(done, 500));
}
if (!restored) {
  await cp(join(backup, 'dist'), join(runtime, 'dist'), { recursive: true });
  execFileSync('/bin/launchctl', ['kickstart', '-k', target]);
  throw new Error('Service health failed; restored previous runtime.');
}
const current = await (await fetch(base + '/api/config')).json();
assert.deepEqual(current.config, before.config);
const next = structuredClone(current.config);
const created = [];
for (const [sourceId, id, name] of [['wolfi', 'wolfi-test', '风中狼测试'], ['zhuoke', 'zhuoke-test', '卓克测试']]) {
  assert.ok(!next.personas.some(p => p.id === id), 'Test reader already exists; do not overwrite');
  const source = next.personas.find(p => p.id === sourceId); assert.ok(source);
  const reader = structuredClone(source);
  reader.id = id; reader.name = name; reader.tags = [];
  reader.language.richLanguageTags = '';
  reader.performance.synthesisMode = 'single-input';
  reader.createdAt = reader.updatedAt = new Date().toISOString();
  next.personas.push(reader); created.push({ id, name, sourceId });
}
const response = await fetch(base + '/api/config', { method: 'PUT', headers: { 'content-type': 'application/json', 'if-match': current.configRevision }, body: JSON.stringify(next) });
if (!response.ok) throw new Error('Reader save failed: ' + response.status + ' ' + await response.text());
const saved = await response.json();
assert.deepEqual(saved.config.personas.slice(0, current.config.personas.length), current.config.personas);
const { personas: oldReaders, ...oldGlobals } = current.config;
const { personas: savedReaders, ...savedGlobals } = saved.config;
assert.deepEqual(savedGlobals, oldGlobals);
for (const { id, sourceId } of created) {
  const reader = savedReaders.find(p => p.id === id), source = oldReaders.find(p => p.id === sourceId);
  assert.equal(reader.performance.synthesisMode, 'single-input');
  assert.deepEqual(reader.tags, []); assert.equal(reader.language.richLanguageTags, '');
  assert.equal(reader.voice.activeIdentityId, source.voice.activeIdentityId);
  reader.voice.identities.forEach((voice, i) => {
    assert.equal(voice.flashVoiceId, source.voice.identities[i].flashVoiceId);
    assert.equal(voice.plusVoiceId, source.voice.identities[i].plusVoiceId);
    if (voice.masterFile) assert.ok(voice.masterFile.startsWith(`Avatars/${id}/`));
  });
}
await writeFile(join(output, 'creation-receipt.json'), JSON.stringify({ created, activePersonaId: saved.config.activePersonaId, revision: saved.configRevision, originalReadersUnchanged: true, globalSettingsUnchanged: true, backup }, null, 2));
console.log(JSON.stringify({ created, unchanged: oldReaders.map(p=>p.name), defaultReader: saved.config.activePersonaId, backup }));
