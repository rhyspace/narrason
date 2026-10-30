import test from 'node:test';
import assert from 'node:assert/strict';
import { build } from 'esbuild';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { createDefaultConfig } from '../dist/node/config.js';

for (const alias of [true, false]) test(`bundled engine ${alias ? 'alias' : 'tag classification'} routes, rewrites and streams PCM without a listener`, async () => {
  const dir = await mkdtemp(join(tmpdir(), 'narrason-app-engine-'));
  try {
    await build({entryPoints:['clients/macos/NarrasonLocal/Engine/main.ts'],outfile:join(dir,'engine.mjs'),bundle:true,platform:'node',format:'esm',banner:{js:'import { createRequire } from "node:module"; const require=createRequire(import.meta.url);'}});
    const { run } = await import(pathToFileURL(join(dir,'engine.mjs')));
    const config = createDefaultConfig();
    config.provider.billingMode = 'payg';
    config.provider.llmModel = 'qwen-test';
    config.personas[0].tags = ['science'];
    config.personas[0].voice.identities[0].flash31VoiceId = 'fixture31';
    config.personas[0].voice.identities[0].flashVoiceId = 'fixture';
    const sent = [], events = [];
    class Socket extends EventTarget {
      readyState = 0;
      constructor() { super(); queueMicrotask(() => { this.readyState=1; this.dispatchEvent(new Event('open')); }); }
      send(raw) {
        const message=JSON.parse(raw); sent.push(message);
        const task_id=message.header.task_id;
        if(message.header.action==='run-task') queueMicrotask(()=>this.dispatchEvent(new MessageEvent('message',{data:JSON.stringify({header:{event:'task-started',task_id}})})));
        if(message.header.action==='continue-task') this.dispatchEvent(new MessageEvent('message',{data:Uint8Array.from([0,0,1,0])}));
        if(message.header.action==='finish-task') queueMicrotask(()=>this.dispatchEvent(new MessageEvent('message',{data:JSON.stringify({header:{event:'task-finished',task_id}})})));
      }
      close() { this.readyState=3; this.dispatchEvent(new Event('close')); }
    }
    await run({text:alias ? `【${config.personas[0].name}】测试正文。` : "测试正文。",config,keys:{payAsYouGo:'dummy'}}, e=>events.push(e),{
      webSocketFactory:()=>new Socket(),
      fetchImpl:async(_url, init)=> !JSON.parse(init.body).stream ? new Response(JSON.stringify({id:'classifier-fixture',output:[{content:[{type:'output_text',text:'{\"tag\":\"science\"}'}]}]}),{headers:{'content-type':'application/json'}}) : new Response('data: '+JSON.stringify({type:'response.output_text.delta',delta:'<narrason-title>测试</narrason-title>口播第一句。口播第二句。'})+'\n\ndata: '+JSON.stringify({type:'response.completed'})+'\n\n',{headers:{'content-type':'text/event-stream'}}),
    });
    assert.ok(events.some(e=>e.type==='identity'&&e.persona===config.personas[0].id));
    assert.ok(events.some(e=>e.type==='script'&&e.script.includes('口播')));
    assert.ok(events.findIndex(e=>e.type==='audio')<events.findIndex(e=>e.type==='completed'));
    assert.equal(Buffer.from(events.find(e=>e.type==='audio').data,'base64').length,4);
    assert.equal(sent.find(x=>x.header.action==='run-task').payload.parameters.format,'pcm');
    assert.ok(sent.some(x=>x.header.action==='continue-task'));
  } finally { await rm(dir,{recursive:true,force:true}); }
});
