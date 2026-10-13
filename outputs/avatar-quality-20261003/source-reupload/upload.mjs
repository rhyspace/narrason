import { readFile, writeFile } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import assert from 'node:assert/strict';
const root = new URL('./', import.meta.url);
const manifest = JSON.parse(await readFile(new URL('manifest.json', root), 'utf8'));
const address = 'http://127.0.0.1:17831/api/config';
async function readConfig() {
  const response = await fetch(address);
  assert.equal(response.status, 200);
  return response.json();
}
const before = await readConfig();
assert(manifest.every(row => before.config.personas.some(p => p.id === row.id)));
assert.equal(before.cloudVoiceDeletion.pendingCount, 0, 'Unrelated pending voice cleanup must be resolved separately.');
await writeFile(new URL('before-upload.json', root), JSON.stringify(before, null, 2), { mode: 0o600 });
const config = structuredClone(before.config);
for (const row of manifest) {
  const person = config.personas.find(p => p.id === row.id);
  const bytes = await readFile(new URL(row.file.split('/').at(-1), root));
  assert.equal(createHash('sha256').update(bytes).digest('hex'), row.sha256);
  person.avatar = `data:${row.mime};base64,${bytes.toString('base64')}`;
}
const response = await fetch(address, {
  method: 'PUT',
  headers: { 'content-type': 'application/json', 'if-match': before.configRevision, 'x-narrason-cloud-voice-deletion': '1' },
  body: JSON.stringify(config),
});
const result = await response.json();
assert.equal(response.status, 200, JSON.stringify(result));
const after = await readConfig();
for (const row of manifest) {
  const person = after.config.personas.find(p => p.id === row.id);
  assert.equal(createHash('sha256').update(Buffer.from(person.avatar.split(',')[1], 'base64')).digest('hex'), row.sha256);
}
const withoutArtwork = c => ({ ...c, personas: c.personas.map(({ avatar, avatarFile, ...person }) => person) });
assert.deepEqual(withoutArtwork(after.config), withoutArtwork(before.config));
for (const person of before.config.personas.filter(p => !manifest.some(row => row.id === p.id))) {
  assert.deepEqual(after.config.personas.find(p => p.id === person.id), person);
}
assert.equal(after.cloudVoiceDeletion.pendingCount, 0);
await writeFile(new URL('after-upload.json', root), JSON.stringify(after, null, 2), { mode: 0o600 });
console.log(JSON.stringify({ uploaded: manifest.map(({ id, dimensions, bytes }) => ({ id, dimensions, bytes })), preservedOtherSettings: true, configRevision: after.configRevision }, null, 2));
