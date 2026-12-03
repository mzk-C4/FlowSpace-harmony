import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { runInNewContext } from 'node:vm';

const adapter = readFileSync(new URL('../../compat/android/assets/android-compat.js', import.meta.url), 'utf8');

function startBridge(settings = {}) {
  const requests = [];
  const cancellations = [];
  const backups = [];
  const notifications = [];
  const window = {
    FlowSpaceDevice: {
      request: (...args) => requests.push(args),
      cancel: id => cancellations.push(id),
      ...settings
    },
    importBackup: file => backups.push(file),
    toast: message => notifications.push(message)
  };
  runInNewContext(adapter, {
    window, document: { addEventListener() {} }, Uint8Array, Response, ReadableStream, DOMException, Blob, atob, btoa
  });
  return { api: window.FlowSpacePlatform, requests, cancellations, backups, notifications };
}

test('Android transport sends the request and preserves fragmented UTF-8 and SSE headers', async () => {
  const bridge = startBridge();
  const target = '/api/mindmaps/generate';
  const body = '{"instruction":"数据结构"}';
  const pending = bridge.api.fetchGateway(target, { method: 'POST', body });
  const [id, method, path, data] = bridge.requests[0];
  assert.deepEqual([method, path, data], ['POST', target, body]);

  bridge.api.receiveGateway([id, 'headers', 200, 'text/event-stream']);
  const response = await pending;
  const text = 'data: {"title":"数据结构"}\n\n';
  const bytes = Buffer.from(text, 'utf8');
  const boundary = bytes.indexOf(Buffer.from('数')) + 1;
  bridge.api.receiveGateway([id, 'chunk', 0, bytes.subarray(0, boundary).toString('base64')]);
  bridge.api.receiveGateway([id, 'chunk', 0, bytes.subarray(boundary).toString('base64')]);
  bridge.api.receiveGateway([id, 'done', 0, '']);
  assert.equal(response.headers.get('content-type'), 'text/event-stream');
  assert.equal(await response.text(), text);
});

test('Android transport preserves the gateway HTTP error response', async () => {
  const bridge = startBridge();
  const pending = bridge.api.fetchGateway('/api/health');
  const [id] = bridge.requests[0];
  const message = '模型尚未配置';
  bridge.api.receiveGateway([id, 'headers', 503, 'application/json']);
  bridge.api.receiveGateway([id, 'chunk', 0, Buffer.from(JSON.stringify({ message })).toString('base64')]);
  bridge.api.receiveGateway([id, 'done', 0, '']);
  const response = await pending;
  assert.equal(response.status, 503);
  assert.equal((await response.json()).message, message);
});

test('Android cancellation rejects the active stream and discards late gateway chunks', async () => {
  const bridge = startBridge();
  const signal = new AbortController();
  const pending = bridge.api.fetchGateway('/api/mindmaps/generate', { method: 'POST', signal: signal.signal });
  const [id] = bridge.requests[0];
  bridge.api.receiveGateway([id, 'headers', 200, 'text/event-stream']);
  const reader = (await pending).body.getReader();
  const next = reader.read();
  signal.abort();
  await assert.rejects(next, { name: 'AbortError' });
  assert.deepEqual(bridge.cancellations, [id]);
  bridge.api.receiveGateway([id, 'chunk', 0, 'YWJj']);
  bridge.api.receiveGateway([id, 'done', 0, '']);
});

test('Android export streams the complete file in bounded chunks before the file picker opens', async () => {
  const raw = Uint8Array.from({ length: 73050 }, (_, index) => index % 256);
  const chunks = [];
  let started;
  let picked = false;
  const bridge = startBridge({
    beginExport: (...metadata) => { started = metadata; return true; },
    appendExport: value => { chunks.push(Buffer.from(value, 'base64')); return true; },
    finishExport: () => { picked = true; return true; },
    cancelExport: () => { assert.fail('Unexpected export cancellation'); }
  });
  await bridge.api.saveFile(new Blob([raw], { type: 'image/png' }), '导图.png');
  assert.deepEqual(started, ['导图.png', 'image/png', raw.length]);
  assert.ok(picked);
  assert.deepEqual(chunks.map(chunk => chunk.length), [32768, 32768, 7514]);
  assert.deepEqual(Buffer.concat(chunks), Buffer.from(raw));
});

test('Android import delivers one complete backup and discards a partial failed transfer', async () => {
  const bridge = startBridge();
  const bytes = Buffer.from('{"title":"信号与系统"}');
  bridge.api.receiveBackup(['start', '']);
  bridge.api.receiveBackup(['chunk', bytes.subarray(0, 13).toString('base64')]);
  bridge.api.receiveBackup(['error', '无法读取选中的文件。']);
  bridge.api.receiveBackup(['done', '']);
  assert.equal(bridge.backups.length, 0);
  assert.deepEqual(bridge.notifications, ['无法读取选中的文件。']);

  bridge.api.receiveBackup(['start', '']);
  bridge.api.receiveBackup(['chunk', bytes.subarray(0, 13).toString('base64')]);
  bridge.api.receiveBackup(['chunk', bytes.subarray(13).toString('base64')]);
  bridge.api.receiveBackup(['done', '']);
  assert.equal(bridge.backups.length, 1);
  assert.equal(await bridge.backups[0].text(), bytes.toString('utf8'));
});
