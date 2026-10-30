import { NarrationPipeline } from '../../../../server/pipeline.js';
import { configSchema } from '../../../../server/config.js';
import { createInterface } from 'node:readline';

export async function run(input: any, emit: (event: any) => void, dependencies = {}) {
  const config = configSchema.parse(input.config);
  const pipeline = new NarrationPipeline(process.cwd(), { ...dependencies, stateDirectory: process.cwd(), ttsTransport: 'websocket' });
  const result = await pipeline.synthesize({ input: input.text, voice: 'auto', model: 'narrason-auto', response_format: 'pcm' }, config,
    { dashscopeApiKey: input.keys.payAsYouGo || '', tokenPlanApiKey: input.keys.tokenPlan || '' }, {
      sampleRate: config.output.realtimeSampleRate,
      onProgress: progress => emit({ type: 'progress', stage: progress.stage }),
      onTitle: title => emit({ type: 'title', title }),
      onScript: script => emit({ type: 'script', script }),
      onIdentity: identity => emit({ type: 'identity', ...identity }),
      onAudioChunk: data => emit({ type: 'audio', data: data.toString('base64'), sampleRate: config.output.realtimeSampleRate }),
    });
  emit({ type: 'completed', persona: result.persona.id, speed: result.persona.voice.speed, compression: result.textStats.targetRatio });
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
