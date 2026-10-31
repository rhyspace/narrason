import test from 'node:test';
import assert from 'node:assert/strict';
import { build } from 'esbuild';
import { mkdtemp, rm, readFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { createDefaultConfig } from '../dist/engine/config.js';

for (const alias of [true, false]) test(`bundled engine ${alias ? 'alias' : 'tag classification'} routes, rewrites and streams PCM without a listener`, async () => {
  const dir = await mkdtemp(join(tmpdir(), 'narrason-app-engine-'));
  const originalDirectory = process.cwd();
  try {
    const bundle = await build({metafile:true,entryPoints:['clients/macos/NarrasonLocal/Engine/main.ts'],outfile:join(dir,'engine.mjs'),bundle:true,platform:'node',format:'esm',banner:{js:'import { createRequire } from "node:module"; const require=createRequire(import.meta.url);'}});
    assert.equal(Object.keys(bundle.metafile.inputs).some(path=>/^(server|clients\/obsidian)\//.test(path)),false);
    const { run } = await import(pathToFileURL(join(dir,'engine.mjs')));
    const config = createDefaultConfig();
    config.provider.billingMode = 'payg';
    config.provider.llmModel = 'qwen-test';
    config.personas[0].tags = ['science'];
    config.personas[0].voice.identities[0].flash31VoiceId = 'fixture31';
    config.personas[0].voice.identities[0].flashVoiceId = 'fixture';
    const firstPersonRule = '以第一人称来朗读，你就是讲述人；使用路由人物的第一名字。';
    config.oralization.rules.push({id:'first-person',subject:'人称和开场白',handling:firstPersonRule});
    config.oralization.prompt += '\n8. 人称和开场白\n处理：'+firstPersonRule;
    const sent = [], events = [], textRequests = [];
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
    process.chdir(dir);
    await run({track:true,configRevision:'fixture-v1',text:alias ? `【${config.personas[0].name}】测试正文。` : "测试正文。",config,keys:{payAsYouGo:'dummy'}}, e=>events.push(e),{
      webSocketFactory:()=>new Socket(),
      fetchImpl:async(_url, init)=> { const body=JSON.parse(init.body); textRequests.push(body); return !body.stream ? new Response(JSON.stringify({id:'classifier-fixture',output:[{content:[{type:'output_text',text:'{\"tag\":\"science\"}'}]}]}),{headers:{'content-type':'application/json'}}) : new Response('data: '+JSON.stringify({type:'response.output_text.delta',delta:'<narrason-title>测试</narrason-title>口播第一句。口播第二句。'})+'\n\ndata: '+JSON.stringify({type:'response.completed'})+'\n\n',{headers:{'content-type':'text/event-stream'}}); },
    });
    const rewrite = textRequests.find(body=>body.stream).input.find(item=>item.role==='developer').content;
    assert.ok(rewrite.includes(firstPersonRule));
    assert.ok(rewrite.includes(`主显示名字是“${config.personas[0].name}”`));
    assert.ok(rewrite.includes('Narrason 只是软件平台与编辑器名称'));
    assert.ok(events.some(e=>e.type==='identity'&&e.persona===config.personas[0].id));
    assert.ok(events.some(e=>e.type==='script'&&e.script.includes('口播')));
    assert.ok(events.findIndex(e=>e.type==='audio')<events.findIndex(e=>e.type==='completed'));
    assert.equal(Buffer.from(events.find(e=>e.type==='audio').data,'base64').length,4);
    assert.equal(sent.find(x=>x.header.action==='run-task').payload.parameters.format,'pcm');
    assert.ok(sent.some(x=>x.header.action==='continue-task'));
    assert.equal(sent.find(x=>x.header.action==='run-task').payload.model,config.engine.defaultModel);
    const raw=await readFile(join(dir,'request-log.json'),'utf8');
    assert.equal(raw.includes('测试正文'),false);
    assert.equal(raw.includes('dummy'),false);
    const logs=JSON.parse(raw);
    assert.equal(logs[0].status,'succeeded');
    assert.equal(logs[0].service.localConfiguration.revision,'fixture-v1');
    assert.equal(logs[0].service.localConfiguration.rulesCount,config.oralization.rules.length);
    assert.equal(logs[0].service.localConfiguration.ruleIDs.at(-1),'first-person');
    assert.equal(logs[0].service.localConfiguration.promptSha256.length,64);
    assert.equal(logs[0].request.personaId,config.personas[0].id);
    assert.equal(logs[0].result.audioBytes,8);
    // A second request in the same engine module receives fresh rules; no restart/cache reset.
    const replacement = '新规则：正文按第一人称讲述；如需自我介绍使用当前讲述者名字。';
    const changed = structuredClone(config);
    changed.oralization.prompt = replacement;
    let nextPrompt = '';
    await run({text:'下一次新的讲述。',config:changed,keys:{payAsYouGo:'dummy'}},()=>{}, {
      webSocketFactory:()=>new Socket(),
      fetchImpl:async(_url, init)=> {
        const body=JSON.parse(init.body);
        if(!body.stream) return new Response(JSON.stringify({id:'classifier-next',output:[{content:[{type:'output_text',text:'{"tag":"science"}'}]}]}),{headers:{'content-type':'application/json'}});
        nextPrompt=body.input.find(item=>item.role==='developer').content;
        return new Response('data: '+JSON.stringify({type:'response.output_text.delta',delta:'新口播。'})+'\n\ndata: '+JSON.stringify({type:'response.completed'})+'\n\n',{headers:{'content-type':'text/event-stream'}});
      },
    });
    assert.ok(nextPrompt.includes(replacement));
    assert.equal(nextPrompt.includes(firstPersonRule),false);
    const validated=[];
    await run({operation:'validate',config},e=>validated.push(e),{fetchImpl:()=>{throw Error('validation must not call provider');}});
    assert.equal(validated[0].type,'validated');
    await assert.rejects(()=>run({operation:'validate',config:{...config,output:{...config.output,realtimeSampleRate:12345}}},()=>{}));
  } finally { process.chdir(originalDirectory); await rm(dir,{recursive:true,force:true}); }
});


test('App audition uses the requested voice/model directly without oralization or a service', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'narrason-preview-'));
  try {
    await build({entryPoints:['clients/macos/NarrasonLocal/Engine/main.ts'],outfile:join(dir,'engine.mjs'),bundle:true,platform:'node',format:'esm',banner:{js:'import { createRequire } from "node:module"; const require=createRequire(import.meta.url);'}});
    const {run} = await import(pathToFileURL(join(dir,'engine.mjs')));
    const config = createDefaultConfig();
    config.provider.billingMode = 'payg';
    const reader = config.personas[0], sound = reader.voice.identities[0];
    sound.flashVoiceId = 'requested-preview-voice';
    const events = [], requests = [];
    await run({operation:'voice-preview',config,readerID:reader.id,soundID:sound.id,
      model:'qwen-audio-3.0-tts-flash',text:'试听声音。',keys:{payAsYouGo:'fixture-key'}},e=>events.push(e),{
      fetchImpl:async(url,init)=> {
        requests.push(url);
        if (requests.length===1) {
          assert.ok(url.endsWith('/audio/tts/SpeechSynthesizer'));
          const body=JSON.parse(init.body);
          assert.equal(body.input.voice,'requested-preview-voice');
          assert.equal(body.input.text,'试听声音。');
          assert.equal(body.input.format,'mp3');
          assert.equal(body.model,'qwen-audio-3.0-tts-flash');
          return Response.json({output:{audio:{url:'https://audio.example/preview.mp3'}}});
        }
        assert.equal(url,'https://audio.example/preview.mp3');
        return new Response(Uint8Array.from([73,68,51]));
      }
    });
    assert.equal(requests.length,2);
    assert.deepEqual(Buffer.from(events[0].data,'base64'),Buffer.from([73,68,51]));
    assert.equal(events.at(-1).type,'completed');
    assert.equal(JSON.stringify(events).includes('fixture-key'),false);
    await assert.rejects(()=>run({operation:'voice-preview',config,model:'bad',text:'x'},()=>{}));
  } finally { await rm(dir,{recursive:true,force:true}); }
});
