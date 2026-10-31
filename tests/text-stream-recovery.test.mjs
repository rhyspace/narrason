import test from 'node:test';
import assert from 'node:assert/strict';
import { createDefaultConfig } from '../dist/engine/config.js';
import { NarrationPipeline } from '../dist/engine/pipeline.js';

const source = '太阳的能量来自核聚变。这是一篇科学文章。';
const credentials = { dashscopeApiKey: 'test', tokenPlanApiKey: '' };
const request = { model: 'narrason-flash', input: source, voice: 'auto', response_format: 'pcm' };
const delta = (text) => `data:${JSON.stringify({ type: 'response.output_text.delta', delta: text })}\n\n`;
const complete = 'data:{"type":"response.completed"}\n\n';
const script = '<narrason-title>太阳</narrason-title>太阳是一颗恒星。';
function stream(text) { return new Response(text, { headers: { 'content-type': 'text/event-stream' } }); }
function fixture(responseForCached, responseForStandalone = () => stream(delta(script) + complete)) {
  const config = createDefaultConfig();
  config.provider.billingMode = 'payg';
  config.provider.llmModel = 'qwen-test';
  config.personas[0].tags = ['科学'];
  config.personas[0].voice.identities[0].flashVoiceId = 'existing-voice';
  config.personas[0].language.temperature = 0.6;
  const bodies = [], sockets = [], audio = [];
  class Socket extends EventTarget {
    readyState = 0;
    messages = [];
    constructor() { super(); sockets.push(this); queueMicrotask(() => { this.readyState = 1; this.dispatchEvent(new Event('open')); }); }
    send(value) {
      const m = JSON.parse(value); this.messages.push(m);
      const event = (name) => this.dispatchEvent(new MessageEvent('message', { data: JSON.stringify({ header: { event: name, task_id: m.header.task_id } }) }));
      if (m.header.action === 'run-task') queueMicrotask(() => event('task-started'));
      if (m.header.action === 'continue-task') this.dispatchEvent(new MessageEvent('message', { data: Uint8Array.of(0, 1) }));
      if (m.header.action === 'finish-task') queueMicrotask(() => event('task-finished'));
    }
    close() { this.readyState = 3; this.dispatchEvent(new Event('close')); }
  }
  const pipeline = new NarrationPipeline('/private/tmp', {
    webSocketFactory: () => new Socket(),
    fetchImpl: async (_url, init) => {
      const body = JSON.parse(init.body); bodies.push(body);
      if (typeof body.input === 'string') return Response.json({ id: 'resp_classification', output: [{ content: [{ type: 'output_text', text: '{"tag":"科学"}' }] }] });
      if (body.previous_response_id) return responseForCached(init);
      return responseForStandalone(init);
    },
  });
  return { config, bodies, sockets, audio, run: (extra = {}) => pipeline.synthesize(request, config, credentials, { onAudioChunk: (b) => audio.push(b), ...extra }) };
}

test('cached SSE EOF before any text retries the same persona and route once with the source', async () => {
  const h = fixture(() => stream('data:{"type":"response.created"}\n\n'));
  const result = await h.run();
  assert.equal(result.bytes.length, 2);
  assert.equal(h.bodies.length, 3);
  assert.equal(h.bodies[1].previous_response_id, 'resp_classification');
  assert.equal(h.bodies[2].previous_response_id, undefined);
  assert.ok(!JSON.stringify(h.bodies[1].input).includes(source));
  assert.ok(JSON.stringify(h.bodies[2].input).includes(source));
  assert.equal(h.bodies[2].temperature, h.bodies[1].temperature);
  assert.equal(h.bodies[2].instructions, h.bodies[1].instructions);
  assert.deepEqual(h.bodies[2].input[0], h.bodies[1].input[0]);
  assert.equal(h.sockets.length, 1);
  assert.equal(h.audio.length, 1);
});


test('a truncated standalone retry fails without a second retry', async () => {
  const h = fixture(() => stream(''), () => stream(''));
  await assert.rejects(h.run(), /流式输出在完成前中断/u);
  assert.equal(h.bodies.length, 3);
  assert.equal(h.audio.length, 0);
});

test('a healthy cached stream retains previous_response_id and starts audio before completion', async () => {
  const h = fixture(() => stream(delta(script) + complete));
  await h.run();
  assert.equal(h.bodies.length, 2);
  assert.equal(h.audio.length, 1);
});

for (const stage of ['headers', 'body']) {
  test(`cached continuation with no text times out during ${stage} and recovers`, async (t) => {
    t.mock.timers.enable({ apis: ['setTimeout'] });
    const h = fixture((init) => {
      setImmediate(() => t.mock.timers.tick(12_000));
      if (stage === 'headers') return new Promise((_resolve, reject) => init.signal.addEventListener('abort', () => reject(new Error('aborted')), { once: true }));
      return new Response(new ReadableStream({ start(c) { init.signal.addEventListener('abort', () => c.error(new Error('aborted')), { once: true }); } }), { headers: { 'content-type': 'text/event-stream' } });
    });
    try { await h.run(); assert.equal(h.bodies.length, 3); assert.equal(h.audio.length, 1); }
    finally { t.mock.timers.reset(); }
  });
}

test('incomplete SSE after text/audio fails without regenerating or duplicating audio', async () => {
  const h = fixture(() => stream(delta(script)));
  await assert.rejects(h.run(), /流式输出在完成前中断/u);
  assert.equal(h.bodies.length, 2);
  assert.equal(h.audio.length, 1);
});

test('explicit upstream errors do not trigger continuation recovery', async () => {
  const h = fixture(() => stream('data:{"type":"response.failed","message":"upstream rejected"}\n\n'));
  await assert.rejects(h.run(), /upstream rejected/u);
  assert.equal(h.bodies.length, 2);
  assert.equal(h.audio.length, 0);
});

test('caller cancellation never starts a standalone retry', async () => {
  const controller = new AbortController();
  const h = fixture(() => { controller.abort(); return stream(''); });
  await assert.rejects(h.run({ signal: controller.signal }));
  assert.equal(h.bodies.length, 2);
  assert.equal(h.audio.length, 0);
});
