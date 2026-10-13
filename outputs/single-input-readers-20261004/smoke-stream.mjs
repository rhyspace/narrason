import WebSocket from 'ws';
import { writeFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
const results = [];
for (const voice of ['wolfi-test', 'zhuoke-test']) {
  const started = performance.now();
  const result = await new Promise((resolve, reject) => {
    const socket = new WebSocket('ws://127.0.0.1:17831/v1/audio/speech/ws');
    const frames = []; let firstAudioMs = null; let resolvedPersona;
    const timeout = setTimeout(() => { socket.close(); reject(new Error('Timed out')); }, 60000);
    socket.on('open', () => socket.send(JSON.stringify({ model: 'narrason-flash', voice, response_format: 'pcm', input: '清晨，阳光照进房间。我们打开窗户，让新鲜空气流进来。\n\n接下来，把书放在桌上，慢慢读完这一页。一个简单的开始，也可以让今天变得从容。' })));
    socket.on('message', (data, binary) => {
      if (binary) { firstAudioMs ??= Math.round(performance.now() - started); frames.push(Buffer.from(data)); return; }
      const message = JSON.parse(data.toString());
      if (message.type === 'identity') resolvedPersona = message.persona;
      if (message.type === 'error') { clearTimeout(timeout); socket.close(); reject(new Error(JSON.stringify(message))); }
      if (message.type === 'completed') {
        clearTimeout(timeout); socket.close();
        assert.ok(frames.length > 1); assert.ok(firstAudioMs !== null);
        resolve({ voice, resolvedPersona, firstAudioMs, completedMs: Math.round(performance.now() - started), frames: frames.length, bytes: Buffer.concat(frames), completed: message });
      }
    });
    socket.on('error', error => { clearTimeout(timeout); reject(error); });
  });
  const { bytes, ...metadata } = result;
  await writeFile(`outputs/single-input-readers-20261004/${voice}.pcm`, bytes);
  results.push({ ...metadata, bytes: bytes.length });
  console.log(JSON.stringify({ voice, firstAudioMs: result.firstAudioMs, completedMs: result.completedMs, frames: result.frames, bytes: bytes.length }));
}
await writeFile('outputs/single-input-readers-20261004/stream-smoke.json', JSON.stringify(results, null, 2));
