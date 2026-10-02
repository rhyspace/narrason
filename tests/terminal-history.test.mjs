import assert from 'node:assert/strict';
import { test } from 'node:test';
import { build } from '../clients/obsidian/Narrason/node_modules/esbuild/lib/main.js';

async function load(entry, plugins = []) {
  const result = await build({ entryPoints: [entry], bundle: true, write: false, platform: 'node', format: 'esm', plugins });
  return import('data:text/javascript;base64,' + Buffer.from(result.outputFiles[0].text).toString('base64'));
}
const core = await load('clients/terminal-core/typescript/terminal-core.ts');
const pluginModule = await load('clients/obsidian/Narrason/src/main.ts', [{ name: 'obsidian-host', setup(build) {
  build.onResolve({ filter: /^obsidian$/ }, () => ({ path: 'obsidian', namespace: 'mock' }));
  build.onLoad({ filter: /.*/, namespace: 'mock' }, () => ({ contents: `
    export class App {} export class MarkdownView {} export class Plugin {} export class PluginSettingTab {}
    export class FuzzySuggestModal { setPlaceholder() {} open() { globalThis.historyPicker = this; } }
    export class Notice { constructor(message) { throw new Error(message); } }
    export class Setting {} export function requestUrl() { throw new Error('Unexpected network request'); } export function setIcon() {}
  ` }));
} }]);

test('PCM capture preserves uneven frame boundaries and rejects incomplete samples', () => {
  const capture = new core.TerminalHistoryCapture();
  capture.sampleRate = 24000;
  capture.append(new Uint8Array([0, 1, 2]).buffer);
  capture.append(new Uint8Array([3]).buffer);
  assert.deepEqual(new Uint8Array(capture.finish()), new Uint8Array([0, 1, 2, 3]));
  const incomplete = new core.TerminalHistoryCapture(); incomplete.sampleRate = 24000;
  incomplete.append(new Uint8Array([1]).buffer);
  assert.throws(() => incomplete.finish());
});

test('Obsidian history survives plugin recreation and replays without network', async () => {
  const files = new Map(), folders = new Set();
  const adapter = {
    exists: async path => folders.has(path) || files.has(path),
    mkdir: async path => folders.add(path),
    write: async (path, data) => files.set(path, data),
    writeBinary: async (path, data) => files.set(path, data.slice(0)),
    read: async path => { if (!files.has(path)) throw new Error('Missing'); return files.get(path); },
    readBinary: async path => { if (!files.has(path)) throw new Error('Missing'); return files.get(path); },
    list: async path => ({ files: [], folders: [...folders].filter(p => p.startsWith(path + '/')) }),
  };
  const create = () => {
    const plugin = new pluginModule.default();
    plugin.app = { vault: { adapter, configDir: '.obsidian' }, workspace: { getActiveViewOfType: () => ({}) } };
    plugin.manifest = { id: 'narrason' };
    return plugin;
  };
  const entry = { formatVersion: 1, id: '550e8400-e29b-41d4-a716-446655440000', createdAt: '2026-09-07T00:00:00Z', title: 'Test', script: 'Saved speech', sampleRate: 24000, voice: 'voice', speed: 1.1, compression: 0.6, inputChars: 10 };
  const pcm = new Uint8Array([1, 2, 3, 4]).buffer;
  await create().saveHistory(entry, pcm);
  const reopened = create();
  await reopened.openHistory();
  assert.deepEqual(globalThis.historyPicker.getItems(), [entry]);
  assert.equal(files.get(`.obsidian/plugins/narrason/history/${core.historyPackageName(entry)}/script.txt`), entry.script);
  globalThis.window = { setInterval: () => 1, clearInterval() {} };
  globalThis.AudioContext = class { destination = {}; createScriptProcessor() { return { connect() {}, disconnect() {} }; } async resume() {} async close() {} };
  globalThis.WebSocket = class { constructor() { throw new Error('Replay must be offline'); } };
  reopened.ensurePlayerToolbar = () => {};
  reopened.updateState = state => { reopened.state = state; };
  await reopened.replayHistory(entry);
  assert.equal(reopened.state.status, 'playing');
  assert.equal(reopened.pcmPlayer.duration, 2 / 24000);
  reopened.stopAndClose();
});
