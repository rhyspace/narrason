import { NarrationPipeline } from '../../../../server/pipeline.js';
import { configSchema } from '../../../../server/config.js';
import { RequestLogStore } from '../../../../server/request-log.js';
import { randomUUID, createHash } from 'node:crypto';
import { createInterface } from 'node:readline';

export async function run(input: any, emit: (event: any) => void, dependencies = {}) {
  const config = configSchema.parse(input.config);
  if (input.operation === 'validate') { emit({type:'validated'}); emit({type:'completed'}); return; }
  const pipeline = new NarrationPipeline(process.cwd(), { ...dependencies, stateDirectory: process.cwd(), ttsTransport: 'websocket' });
  const logs = input.track ? new RequestLogStore(process.cwd()) : null;
  const id = randomUUID(), started = performance.now();
  let textFirst: number | null = null, audioFirst: number | null = null, usage: any;
  let identity: any = {};
  if (logs) {
    await logs.init();
    await logs.create({id,requestedAt:new Date().toISOString(),startedAt:new Date().toISOString(),status:'running',endpoint:'app-internal',transport:'websocket',protocol:'app-local-v1',source:'Mac Local',terminalId:'narrason-macos-local',
      request:{model:config.engine.defaultModel,personaId:'auto',personaName:'自动',voiceIdentityId:'',voiceIdentityName:'',format:'pcm',sampleRate:config.output.realtimeSampleRate,speed:1,speedSource:'persona',oralizationRatio:1,instructionsChars:0,inputChars:input.text.length,inputSha256:createHash('sha256').update(input.text).digest('hex')},service:{billingMode:config.provider.billingMode,languageModel:config.provider.llmModel,thinkingEnabled:config.provider.llmThinking},stages:[]});
  }
  const cancel = async () => { if(logs) await logs.finalize(id,{status:'cancelled',completedAt:new Date().toISOString(),cancellation:{reason:'user_cancelled'}}); process.exit(0); };
  if(logs) process.once('SIGTERM',cancel);
  try {
  const result = await pipeline.synthesize({ input: input.text, voice: 'auto', model: ({'qwen-audio-3.1-tts-flash':'narrason-flash-3.1','qwen-audio-3.0-tts-flash':'narrason-flash','qwen-audio-3.0-tts-plus':'narrason-plus'} as Record<string, any>)[config.engine.defaultModel] ?? 'narrason-auto', response_format: 'pcm' }, config,
    { dashscopeApiKey: input.keys.payAsYouGo || '', tokenPlanApiKey: input.keys.tokenPlan || '' }, {
      sampleRate: config.output.realtimeSampleRate,
      onProgress: progress => { logs?.recordProgress(id,progress); emit({ type: 'progress', stage: progress.stage }); },
      onTextToken: () => { textFirst ??= performance.now()-started; },
      onTokenUsage: next => { usage = usage ? {promptTokens:usage.promptTokens+next.promptTokens,completionTokens:usage.completionTokens+next.completionTokens,totalTokens:usage.totalTokens+next.totalTokens} : next; },
      onTitle: title => emit({ type: 'title', title }),
      onScript: script => emit({ type: 'script', script }),
      onIdentity: next => {
        identity=next;
        if(logs) {
          const entry=logs.list(200).find(x=>x.id===id)!;
          const persona=config.personas.find(x=>x.id===next.persona)!;
          const voice=persona.voice.identities.find(x=>x.id===persona.voice.activeIdentityId)!;
          logs.update(id,{request:{...entry.request,personaId:persona.id,personaName:persona.name,voiceIdentityId:voice.id,voiceIdentityName:voice.name,speed:next.effective_speed,oralizationRatio:next.effective_compression}});
        }
        emit({ type: 'identity', ...next });
      },
      onAudioChunk: data => { audioFirst ??= performance.now()-started; emit({ type: 'audio', data: data.toString('base64'), sampleRate: config.output.realtimeSampleRate }); },
    });
  if(logs) {
    const entry=logs.list(200).find(x=>x.id===id)!;
    const persona=result.persona;
    const voice=persona.voice.identities.find(x=>x.id===persona.voice.activeIdentityId)!;
    logs.update(id,{request:{...entry.request,personaId:persona.id,personaName:persona.name,voiceIdentityId:voice.id,voiceIdentityName:voice.name,speed:identity.effective_speed,oralizationRatio:identity.effective_compression}});
    const tokenPlan=config.provider.billingMode!=='payg'&&result.providerModel.includes('plus');
    const host=tokenPlan?'token-plan.cn-beijing.maas.aliyuncs.com':'dashscope.aliyuncs.com';
    const duration=result.bytes.length/(config.output.realtimeSampleRate*2)*1000;
    await logs.finalize(id,{status:'succeeded',completedAt:new Date().toISOString(),result:{providerModel:result.providerModel,providerRoute:tokenPlan?'token-plan':'payg',upstream:{accessPoint:tokenPlan?'Token Plan':'按量付费',textEndpoint:`https://${host}/compatible-mode/v1/responses`,speechEndpoint:`wss://${host}/api-ws/v1/inference`,speechTransport:'websocket'},fallbackReason:result.fallbackReason,audioBytes:result.bytes.length,segments:result.segments,timings:result.timings,textStats:result.textStats,tokenUsage:usage,ttsTokenUsage:result.ttsTokenUsage,metrics:{actualCompressionRatio:result.textStats.oralizedChars/result.textStats.inputChars,textFirstTokenMs:textFirst,textTotalMs:result.timings.oralizeMs,textCharsPerSecond:result.textStats.oralizedChars/(result.timings.oralizeMs/1000),voiceFirstAudioMs:audioFirst??0,voiceTotalMs:result.timings.ttsMs,audioDurationMs:duration,rtf:result.timings.ttsMs/duration}}});
  }
  emit({ type: 'completed', persona: result.persona.id, speed: result.persona.voice.speed, compression: result.textStats.targetRatio });
  } catch(error) {
    if(logs) await logs.finalize(id,{status:'failed',completedAt:new Date().toISOString(),error:{code:'pipeline_error',message:'本地讲述失败；详细原因仅在本机即时显示。'}});
    throw error;
  } finally { if(logs) process.removeListener('SIGTERM',cancel); }
}

if (process.argv.includes('--run')) {
  const reader = createInterface({ input: process.stdin, crlfDelay: Infinity });
  for await (const line of reader) {
    let input: any;
    try {
      input = JSON.parse(line);
      await run(input, event => process.stdout.write(JSON.stringify(event) + '\n'));
    } catch (error) {
      let message = error instanceof Error ? error.message : '本地讲述失败';
      for (const key of Object.values(input?.keys ?? {})) if (typeof key === 'string' && key) message = message.split(key).join('[redacted]');
      message = message.replace(/sk-[A-Za-z0-9_-]+/g, '[redacted]');
      process.stdout.write(JSON.stringify({ type: 'error', message: message.slice(0, 600) }) + '\n');
      process.exitCode = 1;
    }
    break;
  }
}
