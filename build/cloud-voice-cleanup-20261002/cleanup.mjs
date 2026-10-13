import { readFile, readdir, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { parse } from 'dotenv';

const directory = new URL('./', import.meta.url);
const mode = process.argv[2] ?? 'audit';
if (!['audit', 'apply'].includes(mode)) throw new Error('Expected audit or apply');
const env = parse(await readFile('.env', 'utf8'));
const routes = [
  { name: 'payg', endpoint: 'https://dashscope.aliyuncs.com/api/v1/services/audio/tts/customization', key: env.DASHSCOPE_API_KEY },
  { name: 'token-plan', endpoint: 'https://token-plan.cn-beijing.maas.aliyuncs.com/api/v1/services/audio/tts/customization', key: env.TOKEN_PLAN_API_KEY },
].filter(route => route.key);

function voiceReferences(config) {
  const references = [];
  for (const persona of config.personas) {
    // Protect every retained identity, including inactive identities and legacy mirror fields.
    for (const sound of [...(persona.voice.identities ?? []), persona.voice]) {
      for (const field of ['flashVoiceId', 'plusVoiceId']) {
        if (sound[field]) references.push({ voice_id: sound[field], persona: persona.name, sound: sound.name ?? 'legacy mirror' });
      }
    }
  }
  return references;
}
async function currentReferences() {
  const response = await fetch('http://127.0.0.1:17831/api/config', { signal: AbortSignal.timeout(15000) });
  if (!response.ok) throw new Error(`Live config unavailable: ${response.status}`);
  const live = (await response.json()).config;
  const disk = JSON.parse(await readFile('.narrason/config.json', 'utf8'));
  return [...voiceReferences(live), ...voiceReferences(disk)];
}
async function request(route, input) {
  const response = await fetch(route.endpoint, {
    method: 'POST', headers: { authorization: `Bearer ${route.key}`, 'content-type': 'application/json' },
    body: JSON.stringify({ model: 'voice-enrollment', input }), signal: AbortSignal.timeout(45000),
  });
  const payload = await response.json();
  if (!response.ok || payload.code) throw new Error(`${route.name}: ${response.status} ${payload.code ?? ''} ${payload.message ?? ''}`);
  return payload;
}
async function list(route) {
  const voices = [], seen = new Set();
  for (let page = 0; page < 100; page++) {
    const payload = await request(route, { action: 'list_voice', page_index: page, page_size: 20 });
    if (!Array.isArray(payload.output?.voice_list)) throw new Error(`${route.name}: Missing voice_list`);
    const batch = payload.output.voice_list;
    for (const voice of batch) {
      if (seen.has(voice.voice_id)) throw new Error('Repeated page: listing is incomplete');
      seen.add(voice.voice_id);
      voices.push({ voice_id: voice.voice_id, status: voice.status, created: voice.gmt_create, route: route.name });
    }
    if (batch.length < 20) return voices;
  }
  throw new Error('Pagination safety limit reached');
}
async function collectEvidence(root, ids = new Set()) {
  for (const entry of await readdir(root, { withFileTypes: true }).catch(() => [])) {
    if (entry.isSymbolicLink()) continue;
    const path = join(root, entry.name);
    if (entry.isDirectory()) {
      if (entry.name !== 'cloud-voice-cleanup-20261002') await collectEvidence(path, ids);
    } else if (entry.name.endsWith('.json')) {
      const source = await readFile(path, 'utf8');
      for (const match of source.matchAll(/qwen-audio-3\.0-tts-(?:flash|plus)-[a-zA-Z0-9]+-[a-f0-9]{32}/g)) ids.add(match[0]);
    }
  }
  return ids;
}

if (mode === 'audit') {
  const references = await currentReferences();
  const retained = new Set(references.map(value => value.voice_id));
  const known = await collectEvidence('voices');
  await collectEvidence('avatars', known);
  const prefixOf = id => id.match(/^qwen-audio-3\.0-tts-(?:flash|plus)-([a-zA-Z0-9]+)-[a-f0-9]{32}$/)?.[1];
  const knownPrefixes = new Set([...known, ...retained].map(prefixOf).filter(Boolean));
  const belongsToNarrason = id => known.has(id) || knownPrefixes.has(prefixOf(id));
  const inventory = [], unsupportedRoutes = [];
  for (const route of routes) {
    try { inventory.push(...await list(route)); }
    catch (error) {
      if (route.name !== 'token-plan' || !error.message.includes('404 InvalidParameter Model not exist')) throw error;
      unsupportedRoutes.push({ route: route.name, error: error.message });
    }
  }
  const candidates = inventory.filter(voice => belongsToNarrason(voice.voice_id) && !retained.has(voice.voice_id))
    .map(voice => ({ ...voice, evidence: known.has(voice.voice_id) ? 'Archived Narrason voice ID' : 'Same enrollment prefix as verified Narrason voices' }));
  const report = { at: new Date().toISOString(), references, inventory, candidates, unsupportedRoutes,
    unrelated: inventory.filter(voice => !belongsToNarrason(voice.voice_id) && !retained.has(voice.voice_id)) };
  await writeFile(new URL('audit.json', directory), JSON.stringify(report, null, 2));
  console.log(JSON.stringify(report, null, 2));
} else {
  const audit = JSON.parse(await readFile(new URL('audit.json', directory), 'utf8'));
  if (Date.now() - Date.parse(audit.at) > 60 * 60 * 1000) throw new Error('Audit expired');
  const result = { at: new Date().toISOString(), deleted: [], skipped: [], failed: [], inventoryAfter: [], configuredAfter: [] };
  const candidates = new Map();
  for (const voice of audit.candidates) {
    const entries = candidates.get(voice.voice_id) ?? []; entries.push(voice); candidates.set(voice.voice_id, entries);
  }
  for (const [voiceID, entries] of candidates) {
    const protectedIDs = new Set([...audit.references, ...await currentReferences()].map(value => value.voice_id));
    if (protectedIDs.has(voiceID)) { result.skipped.push({ voice_id: voiceID, reason: 'Still configured' }); continue; }
    let deleted = false;
    for (const entry of entries) {
      const route = routes.find(route => route.name === entry.route);
      try {
        const payload = await request(route, { action: 'delete_voice', voice_id: voiceID });
        result.deleted.push({ voice_id: voiceID, route: route.name, request_id: payload.request_id });
        deleted = true;
        break;
      } catch (error) { result.failed.push({ voice_id: voiceID, route: route.name, error: error.message }); }
    }
    await writeFile(new URL('result.json', directory), JSON.stringify(result, null, 2));
    console.log(JSON.stringify({ voice_id: voiceID, deleted }));
  }
  for (const route of routes.filter(route => !audit.unsupportedRoutes.some(value => value.route === route.name))) result.inventoryAfter.push(...await list(route));
  const references = await currentReferences();
  for (const voiceID of new Set(references.map(value => value.voice_id))) {
    const entry = result.inventoryAfter.find(voice => voice.voice_id === voiceID);
    if (!entry) throw new Error(`Configured voice missing from provider: ${voiceID}`);
    const payload = await request(routes.find(route => route.name === entry.route), { action: 'query_voice', voice_id: voiceID });
    result.configuredAfter.push({ voice_id: voiceID, status: payload.output?.status, target_model: payload.output?.target_model });
  }
  result.remainingDeleted = result.inventoryAfter.filter(voice => result.deleted.some(deleted => deleted.voice_id === voice.voice_id));
  await writeFile(new URL('result.json', directory), JSON.stringify(result, null, 2));
  console.log(JSON.stringify(result, null, 2));
  if (result.remainingDeleted.length || result.configuredAfter.some(voice => voice.status !== 'OK')) process.exitCode = 1;
}
