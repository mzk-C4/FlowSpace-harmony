// Executes the script embedded in the delivered preview, not a second editor implementation.
// DOM stubs cannot validate browser layout, pointer feel, PNG encoding or native file pickers.
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import test from 'node:test';
import assert from 'node:assert/strict';
import { validateDocument as validateContractDocument } from '../../backend/validation.mjs';

const html = readFileSync(new URL('./index.html', import.meta.url), 'utf8');
const script = html.match(/<script>([\s\S]*?)<\/script>/)?.[1];
assert.ok(script, 'The delivered single HTML file must contain its own script');

const tick = () => new Promise(resolve => setImmediate(resolve));

function runtime({ width = 390, height = 330, initialDocuments, osDark = false, gateway } = {}) {
  const elements = new Map(), saved = new Map(), urls = new Map(), downloads = [], listeners = new Map(), classes = new Set();
  const darkMedia = { matches: osDark, addEventListener(name, callback) { this.onChange = callback; } };
  const reduceMedia = { matches: false, addEventListener(name, callback) { this.onChange = callback; } };
  let networkCalls = 0;
  if (initialDocuments) saved.set('flowspace.preview.documents', JSON.stringify(initialDocuments));
  const element = () => ({
    value: '', textContent: '', innerHTML: '', hidden: false, open: false, disabled: false,
    style: {}, dataset: {}, attributes: {}, classList: { toggle() {} },
    setAttribute(name, value) { this.attributes[name] = value; },
    getAttribute(name) { return this.attributes[name] ?? ''; },
    addEventListener() {}, querySelectorAll() { return []; }, focus() {}, scrollIntoView() {},
    close() { this.open = false; }, showModal() { this.open = true; },
    click() {}, getBoundingClientRect() { return { width, height }; }, setPointerCapture() {}
  });
  const document = {
    querySelector(selector) {
      if (!elements.has(selector)) elements.set(selector, element());
      return elements.get(selector);
    },
    querySelectorAll() { return []; },
    addEventListener(name, callback) { listeners.set(name, callback); },
    documentElement: { dataset: {}, classList: { toggle(name, enabled) { if (enabled) classes.add(name); else classes.delete(name); } } },
    createElement(tag) {
      const node = element();
      if (tag === 'a') node.click = () => downloads.push({ name: node.download, blob: urls.get(node.href) });
      return node;
    }
  };
  class BlobURL extends URL {
    static createObjectURL(blob) { const url = `blob:test-${urls.size}`; urls.set(url, blob); return url; }
    static revokeObjectURL(url) { urls.delete(url); }
  }
  const context = vm.createContext({
    document, window: { location: gateway ? new URL('http://127.0.0.1:18797') : new URL('file:///preview/index.html'),
      scrollTo() {}, addEventListener() {} },
    localStorage: { getItem: key => saved.get(key) ?? null, setItem: (key, value) => saved.set(key, value) },
    matchMedia: query => query.includes('prefers-reduced-motion') ? reduceMedia : darkMedia,
    requestAnimationFrame: fn => fn(), setTimeout: () => 0, clearTimeout() {},
    console, URL: BlobURL, Blob, Date, Math, AbortController, TextDecoder,
    fetch: async (path, options) => {
      networkCalls++;
      if (!gateway) throw Error('Unexpected network request');
      if (path === '/api/health') return Response.json({ configured: true, model: 'fixture', message: '已配置' });
      assert.equal(path, '/api/mindmaps/generate');
      return gateway(JSON.parse(options.body), options.signal);
    }
  });
  vm.runInContext(script, context, { filename: 'preview/index.html#script' });
  return {
    run: source => vm.runInContext(source, context),
    get: selector => document.querySelector(selector),
    saved, downloads, networkCalls: () => networkCalls,
    dispatch: (name, event) => listeners.get(name)?.(event),
    theme: () => document.documentElement.dataset.theme,
    hasClass: name => classes.has(name),
    setOSDark(value) { darkMedia.matches = value; darkMedia.onChange?.(); }
  };
}

function streamCandidate(request, { complete = true } = {}) {
  const document = structuredClone(request.document);
  document.nodes.push({ id: 'fixture-' + document.revision, parentId: request.scopeNodeId || document.rootId, order: 0,
    text: '从指令提炼的节点', note: '', collapsed: false });
  const candidate = { requestId: request.requestId, baseRevision: request.baseRevision, document, summary: '已整理节点' };
  const frames = [{ type: 'progress', message: '正在整理节点…' }, { type: 'candidate', candidate }];
  if (complete) frames.push({ type: 'done' });
  const bytes = new TextEncoder().encode(frames.map(event => 'data: ' + JSON.stringify(event) + '\r\n\r\n').join(''));
  return new Response(new ReadableStream({
    start(controller) {
      for (let offset = 0; offset < bytes.length; offset += 7) controller.enqueue(bytes.slice(offset, offset + 7));
      controller.close();
    }
  }), { headers: { 'Content-Type': 'text/event-stream' } });
}

function nativeCatalog(relativePath, name) {
  const source = readFileSync(new URL(relativePath, import.meta.url), 'utf8');
  const array = source.match(new RegExp('export const ' + name + ':[^=]+= (\\[[\\s\\S]*?\\n\\]);'))?.[1];
  assert.ok(array, `Missing native catalog ${name}`);
  const ocw = source.match(/const OCW_LICENSE: string = ('[^']*');/);
  const data = vm.runInNewContext(array, ocw ? { OCW_LICENSE: vm.runInNewContext(ocw[1]) } : {});
  return JSON.parse(JSON.stringify(data));
}

// Execute the native service's actual pure backup methods. Only their ArkTS type
// annotations are removed; no separate copy of the envelope/restore algorithm is used.
function nativeBackupService() {
  const source = readFileSync(new URL('../../entry/src/main/ets/storage/ExportService.ets', import.meta.url), 'utf8');
  const start = source.indexOf('  serialize(doc:');
  const end = source.indexOf('\n  private async write(', start);
  assert.ok(start >= 0 && end > start, 'Native backup methods must be available for interoperability checks');
  const methods = source.slice(start, end).replaceAll(': MindMapDocument', '')
    .replaceAll(': BackupEnvelope', '').replaceAll(': string', '').replaceAll(' as BackupEnvelope', '');
  return vm.runInNewContext(`new (class { ${methods} })()`, {
    validateDocument: validateContractDocument,
    cloneDocument: doc => JSON.parse(JSON.stringify(doc)),
    newId: prefix => prefix + '_native_restored',
    backupBytes: text => Buffer.byteLength(text, 'utf8'),
    Date, JSON, Error
  });
}

test('offline preview starts without network and embeds the final native resource and video catalogs', () => {
  const app = runtime();
  assert.equal(app.networkCalls(), 0);
  assert.doesNotMatch(html, /<script[^>]+src=|<link[^>]+href=/i);
  assert.deepEqual(JSON.parse(app.run('JSON.stringify(resources)')),
    nativeCatalog('../../entry/src/main/ets/data/ResourceCatalog.ets', 'OPEN_RESOURCES'));
  assert.deepEqual(JSON.parse(app.run('JSON.stringify(videos)')),
    nativeCatalog('../../entry/src/main/ets/data/VideoCatalog.ets', 'VIDEO_RESOURCES'));
  assert.equal(app.run('resources.length'), 13);
  assert.equal(app.run('videos.length'), 8);
  assert.equal(app.get('#generate-submit').disabled, true);
  assert.equal(app.get('#local-workspace').hidden, false);
});

test('text input saves a completed streamed result with its source and deduplicates a repeated submit', async () => {
  const requests = [];
  const app = runtime({ gateway: request => { requests.push(request); return streamCandidate(request); } });
  const text = '线性代数\n向量空间\n矩阵变换';
  app.get('#prompt').value = text;
  await app.run('generateFromPrompt()');
  assert.equal(app.run('page'), 'diy');
  assert.equal(app.run('current.nodes.length'), 2);
  assert.equal(app.run('current.sourceText'), text);
  assert.equal(app.run('validate(current)'), true);
  assert.equal(app.run('current.messages[0].content'), text);
  assert.equal(app.run('current.messages[1].content'), '已整理节点');
  const persisted = JSON.parse(app.saved.get('flowspace.preview.documents'));
  assert.equal(persisted[0].title, '线性代数');
  assert.equal(persisted[0].schemaVersion, 1);
  const count = app.run('docs.length');
  app.get('#prompt').value = text;
  await app.run('generateFromPrompt()');
  assert.equal(requests.length, 1);
  assert.equal(app.run('docs.length'), count);
});

test('oversized input, truncated streams and cancellation preserve the draft and existing library', async () => {
  let calls = 0;
  const app = runtime({ gateway(request, signal) {
    if (++calls === 1) return streamCandidate(request, { complete: false });
    return new Promise((_, reject) => signal.addEventListener('abort', () => reject(signal.reason), { once: true }));
  } });
  const before = app.saved.get('flowspace.preview.documents');
  app.get('#prompt').value = '一'.repeat(20001);
  await app.run('generateFromPrompt()');
  assert.equal(calls, 0);
  assert.equal(app.get('#prompt').value.length, 20001);
  app.get('#prompt').value = '希望保留的原文';
  await app.run('generateFromPrompt()');
  assert.match(app.get('#gateway-home').textContent, /未收到完整导图/);
  const pending = app.run('generateFromPrompt()');
  app.run('cancelGeneration()');
  await pending;
  assert.match(app.get('#gateway-home').textContent, /已取消/);
  assert.equal(app.get('#prompt').value, '希望保留的原文');
  assert.equal(app.saved.get('flowspace.preview.documents'), before);
});

test('actual editor actions, undo and redo preserve the tree and increase revisions monotonically', () => {
  const app = runtime();
  const original = app.run('JSON.stringify(current.nodes)');
  app.run("applyEdit(()=>append(current,current.rootId,'手工添加'))");
  assert.equal(app.run('current.nodes.length'), 11);
  assert.equal(app.run('current.revision'), 1);
  app.run('undo()');
  assert.equal(app.run('JSON.stringify(current.nodes)'), original);
  assert.equal(app.run('current.revision'), 2);
  app.run('redo()');
  assert.equal(app.run('current.nodes.length'), 11);
  assert.equal(app.run('current.revision'), 3);
  app.run('selected=current.rootId;toggleCollapse()');
  assert.equal(app.run('layoutTree().length'), 1);
  app.run('toggleCollapse();changeLayout()');
  assert.equal(app.run('layoutTree().length'), 11);
  assert.equal(app.run('current.layout'), 'down');
  assert.equal(app.run('validate(current)'), true);
});

test('conversation candidates preview only, keep their target and cannot overwrite later edits', async () => {
  let scope;
  const app = runtime({ gateway: request => { scope = request.scopeNodeId; return streamCandidate(request); } });
  app.run('selected=current.nodes[1].id');
  app.get('#chat-input').value = '补充工程应用';
  await app.run('reviseFromChat()');
  assert.equal(scope, app.run('current.nodes[1].id'));
  assert.equal(app.run('current.nodes.length'), 10, 'Preview alone must not mutate the diagram');
  assert.equal(app.run('shownDocument().nodes.length'), 11);
  assert.match(app.get('#map-status').textContent, /未应用/);
  app.run('applyCandidate()');
  assert.equal(app.run('current.nodes.length'), 11);
  assert.equal(app.run('candidate'), null);
  app.run('undo()');
  assert.equal(app.run('current.nodes.length'), 10);
  app.get('#chat-input').value = '这条候选已经过期';
  const pending = app.run('reviseFromChat()');
  app.run("applyEdit(()=>append(current,current.rootId,'手工编辑'))");
  await pending;
  app.run('applyCandidate()');
  assert.equal(app.run('current.nodes.at(-1).text'), '手工编辑');
  assert.equal(app.run('shownDocument().nodes.at(-1).text'), '手工编辑');
  assert.match(app.get('#candidate-box').innerHTML, /候选已过期/);
});

test('actual JSON and Markdown exporters contain the full hierarchy, including collapsed nodes', async () => {
  const app = runtime();
  app.run('selected=current.rootId;toggleCollapse()');
  await app.run("exportDoc('json')");
  const jsonDownload = app.downloads.at(-1);
  assert.match(jsonDownload.name, /\.json$/);
  const backup = JSON.parse(await jsonDownload.blob.text());
  assert.equal(backup.format, 'flowspace-mindmap');
  assert.equal(backup.version, 1);
  assert.equal(backup.document.nodes.length, 10);
  assert.equal(backup.document.schemaVersion, 1);
  assert.ok(backup.document.nodes.some(node => node.text === '按下标访问'));
  const restoredByNative = nativeBackupService().parseBackup(await jsonDownload.blob.text());
  assert.equal(restoredByNative.nodes.length, 10);
  assert.notEqual(restoredByNative.documentId, backup.document.documentId);
  assert.equal(restoredByNative.revision, 0);
  await app.run("exportDoc('markdown')");
  const markdown = await app.downloads.at(-1).blob.text();
  assert.match(markdown, /^# 数据结构 · 线性结构/m);
  assert.match(markdown, /  - 按下标访问/);
  assert.match(markdown, /队列：先进先出/);
});

test('preview restores native wrapped backups, preserves legacy bare documents and rejects unknown envelope versions', async () => {
  const app = runtime(), native = nativeBackupService();
  const original = JSON.parse(app.run('JSON.stringify(current)'));
  original.nodes[1].text = '中'.repeat(500);
  original.revision = 17;
  const wrapped = native.serialize(original);
  await app.get('#import-file').onchange({ target: { value: 'native.json', files: [{ size: Buffer.byteLength(wrapped), text: async () => wrapped }] } });
  assert.equal(app.run('current.nodes[1].text.length'), 500);
  assert.equal(app.run('current.revision'), 0);
  assert.notEqual(app.run('current.documentId'), original.documentId);
  validateContractDocument(JSON.parse(app.run('JSON.stringify(current)')));
  const count = app.run('docs.length');
  const legacy = JSON.stringify(original);
  await app.get('#import-file').onchange({ target: { value: 'old.json', files: [{ size: Buffer.byteLength(legacy), text: async () => legacy }] } });
  assert.equal(app.run('docs.length'), count + 1);
  const invalid = JSON.stringify({ format: 'flowspace-mindmap', version: 2, document: original });
  await app.get('#import-file').onchange({ target: { value: 'future.json', files: [{ size: invalid.length, text: async () => invalid }] } });
  assert.equal(app.run('docs.length'), count + 1, 'Unknown envelope versions cannot be silently imported');
  assert.match(app.get('#toast').textContent, /不支持/);
});

test('manual node editing accepts 500 characters and exports a valid native document', async () => {
  const app = runtime();
  app.run("nodeDialog('edit')");
  assert.match(app.get('#dialog-content').innerHTML, /id="node-text" maxlength="500"/);
  app.get('#node-text').value = '中'.repeat(500);
  app.get('#node-note').value = '长节点说明';
  app.get('#node-form').onsubmit({ preventDefault() {} });
  assert.equal(app.run('selectedNode().text.length'), 500);
  assert.equal(app.run('current.title.length'), 200, 'The separate native document-title limit remains 200');
  validateContractDocument(JSON.parse(app.run('JSON.stringify(current)')));
  await app.run("exportDoc('json')");
  const restoredByNative = nativeBackupService().parseBackup(await app.downloads.at(-1).blob.text());
  assert.equal(restoredByNative.nodes.find(node => node.id === restoredByNative.rootId).text.length, 500);
  assert.throws(() => app.run("(()=>{const tooLong=clone(current);tooLong.nodes[0].text='中'.repeat(501);validate(tooLong)})()"), /节点格式/);
});

test('oversized JSON backups are stopped before download using the same native 8MB limit', async () => {
  const app = runtime();
  app.run("current=makeDoc('超大备注');for(let i=0;i<499;i++)append(current,current.rootId,'节点');current.nodes.forEach(node=>node.note='中'.repeat(10000))");
  await app.run("exportDoc('json')");
  assert.equal(app.downloads.length, 0);
  assert.match(app.get('#toast').textContent, /超过 8MB/);
  assert.throws(() => nativeBackupService().serialize(JSON.parse(app.run('JSON.stringify(current)'))), /超过 8MB/);
});

test('JSON restore validates before saving, allocates a fresh document ID and keeps original documents', async () => {
  const app = runtime();
  const backup = app.run('JSON.stringify(current)'), oldId = app.run('current.documentId');
  const oldCount = app.run('docs.length');
  await app.get('#import-file').onchange({ target: { value: 'backup.json', files: [{ size: backup.length, text: async () => backup }] } });
  assert.notEqual(app.run('current.documentId'), oldId);
  assert.equal(app.run('docs.length'), oldCount + 1);
  assert.equal(app.run('current.nodes.length'), 10);
  const stable = app.run('JSON.stringify(docs)');
  const invalid = JSON.parse(backup);
  invalid.nodes[1].parentId = invalid.nodes[1].id;
  const event = { target: { value: 'bad.json', files: [{ size: 400, text: async () => JSON.stringify(invalid) }] } };
  await app.get('#import-file').onchange(event);
  assert.equal(app.run('JSON.stringify(docs)'), stable);
  assert.equal(event.target.value, '');
  assert.match(app.get('#toast').textContent, /恢复失败/);
  assert.throws(() => app.run("(()=>{const bad=clone(current);bad.nodes[1].id='bad'+String.fromCharCode(34)+'id';validate(bad)})()"), /节点格式/);
});

test('empty user libraries remain empty after startup instead of restoring sample documents', () => {
  const app = runtime({ initialDocuments: [] });
  assert.equal(app.run('docs.length'), 0);
  assert.match(app.get('#recent-list').innerHTML, /还没有导图/);
  assert.deepEqual(JSON.parse(app.saved.get('flowspace.preview.documents')), []);
});

test('resource search filters actual entries and all public resource destinations use HTTPS', () => {
  const app = runtime();
  app.get('#resource-search').value = 'RT-Thread';
  app.run('renderResources()');
  assert.match(app.get('#resource-list').innerHTML, /RT-Thread/);
  assert.doesNotMatch(app.get('#resource-list').innerHTML, /飞桨/);
  app.get('#resource-search').value = '没有这个资源';
  app.run('renderResources()');
  assert.match(app.get('#resource-list').innerHTML, /没有匹配/);
  assert.equal(app.run("[...resources,...videos].every(r=>new URL(r.url).protocol==='https:')"), true);
});

test('fit-to-canvas keeps 500 nodes of 500 Chinese characters and eight levels inside mobile bounds', () => {
  for (const width of [320, 360, 390, 480]) {
    for (const layout of ['right', 'down']) {
      const app = runtime({ width, height: 330 });
      app.run("current=makeDoc('最大合法导图');current.nodes[0].text='中'.repeat(500);let parent=current.rootId;for(let i=0;i<6;i++)parent=append(current,parent,'中'.repeat(500));for(let i=0;i<493;i++)append(current,parent,'中'.repeat(500))");
      app.run(`current.layout='${layout}';renderEditor();fitMap()`);
      assert.equal(app.run('validate(current)'), true);
      validateContractDocument(JSON.parse(app.run('JSON.stringify(current)')));
      assert.equal(app.run('current.nodes.length'), 500);
      assert.equal(app.run('current.nodes.every(node=>node.text.length===500)'), true);
      const result = JSON.parse(app.run('JSON.stringify({zoom,pan,bounds})'));
      assert.ok(result.zoom > 0 && Number.isFinite(result.zoom));
      assert.ok(result.pan.x >= 0, `${width}px / ${layout}: left edge`);
      assert.ok(result.pan.y >= 0, `${width}px / ${layout}: top edge`);
      assert.ok(result.pan.x + result.bounds.w * result.zoom <= width, `${width}px / ${layout}: right edge`);
      assert.ok(result.pan.y + result.bounds.h * result.zoom <= 330, `${width}px / ${layout}: bottom edge`);
      assert.notEqual(app.get('#zoom-label').textContent, '0%');
      app.run('zoom=.000001;updateTransform();zoomBy(.1)');
      assert.equal(app.run('zoom'), 0.001);
      assert.equal(app.get('#zoom-label').textContent, '0.1%');
    }
  }
});

test('static mobile contracts include four tabs, keyboard-safe controls and no zoom prohibition', () => {
  assert.equal([...html.matchAll(/class="nav-item[^\"]*" data-page=/g)].length, 4);
  assert.match(html, /viewport-fit=cover/);
  assert.doesNotMatch(html, /user-scalable\s*=\s*no|maximum-scale\s*=\s*1/i);
  assert.match(html, /@media\s*\(max-width:\s*360px\)/);
  assert.match(html, /@media\s*\(pointer:\s*coarse\)\s*\{\s*input,\s*textarea,\s*select\s*\{\s*font-size:\s*max\(16px,\s*1em\)/);
  assert.match(html, /input,\s*textarea,\s*select\s*\{\s*border:[^}]*min-height:\s*44px/);
  assert.match(html, /max-height:\s*84dvh/);
  assert.match(html, /env\(safe-area-inset-bottom,\s*0px\)/);
  assert.match(html, /prefers-reduced-motion:\s*reduce/);
});

test('the example remains directly usable offline even after deleting all documents', async () => {
  const app = runtime({ initialDocuments: [] });
  app.run('openExample()');
  assert.equal(app.run('page'), 'diy');
  assert.equal(app.run('docs.length'), 1);
  assert.equal(app.run('current.nodes.length'), 10);
  assert.equal(app.run('current.title'), '信号与系统');
  app.run("applyEdit(()=>append(current,current.rootId,'本地编辑'))");
  assert.equal(app.run('current.nodes.length'), 11);
  app.run('undo()');
  assert.equal(app.run('current.nodes.length'), 10);
  await app.run("exportDoc('json')");
  assert.equal(JSON.parse(await app.downloads.at(-1).blob.text()).format, 'flowspace-mindmap');
  assert.equal(app.networkCalls(), 0);
});

test('the explicit example matches native data exactly and reopens edited or imported copies without duplication', async () => {
  const envelope = JSON.parse(readFileSync(new URL('../../entry/src/main/resources/rawfile/example-mindmap.json', import.meta.url), 'utf8').replace(/^\uFEFF/, ''));
  const app = runtime();
  const previous = app.run('JSON.stringify(docs)');
  app.run('openExample()');
  const opened = JSON.parse(app.run('JSON.stringify(current)'));
  assert.equal(opened.title, envelope.document.title);
  assert.equal(opened.rootId, envelope.document.rootId);
  assert.deepEqual(opened.nodes, envelope.document.nodes, 'IDs, text, note, parents, order and collapsed flags must match the rawfile');
  assert.equal(opened.sourceText, envelope.document.sourceText);
  assert.deepEqual(JSON.parse(app.run("JSON.stringify(docs.filter(d=>d.rootId!==NATIVE_EXAMPLE.rootId))")), JSON.parse(previous), 'Existing browser documents are retained unchanged');
  app.run("applyEdit(()=>{current.nodes[1].text='我的信号复习';current.title='重命名后的示例'})");
  const editedId = app.run('current.documentId'), count = app.run('docs.length');
  app.run('switchPage(\'home\');openExample()');
  assert.equal(app.run('current.documentId'), editedId);
  assert.equal(app.run('current.nodes[1].text'), '我的信号复习');
  assert.equal(app.run('docs.length'), count);
  await app.run("exportDoc('json')");
  const nativeRestored = nativeBackupService().parseBackup(await app.downloads.at(-1).blob.text());
  assert.equal(nativeRestored.nodes[1].text, '我的信号复习');
  const nativeText = nativeBackupService().serialize(envelope.document);
  await app.get('#import-file').onchange({ target: { value: 'native-example.json', files: [{ size: Buffer.byteLength(nativeText), text: async () => nativeText }] } });
  const importedId = app.run('current.documentId');
  app.run("applyEdit(()=>{current.nodes[1].note='导入后继续编辑';current.updatedAt='2099-01-01T00:00:00.000Z'})");
  // Give the imported copy a deterministic later saved timestamp for newest-copy selection.
  app.run("docs.find(d=>d.documentId===current.documentId).updatedAt='2099-01-01T00:00:00.000Z'");
  const afterImportCount = app.run('docs.length');
  app.run('openExample()');
  assert.equal(app.run('current.documentId'), importedId);
  assert.equal(app.run('current.nodes[1].note'), '导入后继续编辑');
  assert.equal(app.run('docs.length'), afterImportCount);
  assert.equal(app.networkCalls(), 0);
});

test('deleting the signal example keeps it absent through restart until the example button is pressed', () => {
  const app = runtime({ initialDocuments: [] });
  app.run('openExample();removeDoc(current.documentId)');
  app.get('#delete-doc').onclick();
  assert.equal(app.run('docs.length'), 0);
  const restarted = runtime({ initialDocuments: JSON.parse(app.saved.get('flowspace.preview.documents')) });
  assert.equal(restarted.run('docs.length'), 0);
  restarted.run('renderRecent();renderDocuments()');
  assert.equal(restarted.run('docs.length'), 0);
  restarted.run('openExample()');
  assert.equal(restarted.run('current.title'), '信号与系统');
  assert.equal(restarted.run('current.nodes.length'), 10);
  assert.equal(restarted.run('docs.length'), 1);
});

test('keyboard shortcuts run actual actions while preserving text editing and IME composition', async () => {
  const app = runtime({ gateway: streamCandidate });
  let prevented = 0;
  const event = data => ({ key: '', target: { tagName: 'DIV' }, preventDefault() { prevented++; }, ...data });
  app.get('#prompt').value = '键盘创建导图';
  app.dispatch('keydown', event({ key: 'Enter', ctrlKey: true, target: { tagName: 'TEXTAREA', id: 'prompt' } }));
  await tick();
  assert.equal(app.run('page'), 'diy');
  const count = app.run('current.nodes.length');
  app.run("applyEdit(()=>append(current,current.rootId,'键盘撤销示例'))");
  app.dispatch('keydown', event({ key: 'z', ctrlKey: true, target: { tagName: 'INPUT' } }));
  assert.equal(app.run('current.nodes.length'), count + 1, 'Text fields retain their own native undo behavior');
  app.dispatch('keydown', event({ key: 'z', metaKey: true }));
  assert.equal(app.run('current.nodes.length'), count);
  app.dispatch('keydown', event({ key: 'z', metaKey: true, shiftKey: true }));
  assert.equal(app.run('current.nodes.length'), count + 1);
  app.get('#chat-input').value = '键盘修改';
  app.dispatch('keydown', event({ key: 'Enter', isComposing: true, target: { tagName: 'INPUT', id: 'chat-input' } }));
  assert.equal(app.run('candidate'), null, 'Chinese IME confirmation must not send a message');
  app.dispatch('keydown', event({ key: 'Enter', target: { tagName: 'INPUT', id: 'chat-input' } }));
  await tick();
  assert.equal(app.run('current.messages.at(-1).content'), '键盘修改');
  assert.ok(app.run('candidate'));
  const revision = app.run('current.revision');
  app.run('openEditorMenu()');
  app.dispatch('keydown', event({ key: 'z', ctrlKey: true }));
  assert.equal(app.run('current.revision'), revision, 'An open modal owns keyboard input');
  assert.equal(prevented, 4);
});

test('theme selection, system dark changes and reduced motion update rendering and saved preferences', () => {
  const app = runtime({ osDark: true });
  assert.equal(app.theme(), 'dark');
  assert.match(app.get('#map-svg').innerHTML, /class="graph-node/);
  app.run("settings.themeMode='light';applyTheme()");
  assert.equal(app.theme(), 'light');
  app.run("page='diy';applyTheme()");
  assert.match(app.get('#map-svg').innerHTML, /class="graph-node/);
  app.run("settings.themeMode='system';applyTheme()");
  app.setOSDark(false);
  assert.equal(app.theme(), 'light');
  app.setOSDark(true);
  assert.equal(app.theme(), 'dark');
  app.run('toggleMotion()');
  assert.equal(app.hasClass('reduce-motion'), true);
  assert.equal(app.get('#reduce-motion').getAttribute('aria-checked'), 'true');
  assert.equal(JSON.parse(app.saved.get('flowspace.preview.settings')).reduceMotion, true);
  app.run('toggleMotion()');
  assert.equal(app.hasClass('reduce-motion'), false);
});

test('FlowSpace home uses its brand mark and keeps responsive editor contracts', () => {
  assert.match(html, /--panel:\s*#f5f5f7;\s*--text:\s*#1d1d1f/i);
  assert.match(html, /--accent:\s*#0066cc/i);
  assert.match(html, /html\[data-theme="dark"\]\s*\{\s*--bg:\s*#111113/i);
  assert.match(html, /--accent:\s*#79baff/i);
  assert.match(html, /<span class="home-logo" aria-hidden="true"><\/span>/);
  assert.match(html, /<h1>FlowSpace<\/h1>/);
  assert.doesNotMatch(html, /<h1>新建思维导图|PLATE 01|class="screen-label"/);
  assert.match(html, /grid-template-columns:\s*minmax\(0,\s*1fr\)\s+clamp\(/);
  assert.match(html, /@media\s*\(max-width:\s*760px\)/);
  assert.match(html, /\.editor-grid\s*\{\s*display:\s*block/);
  assert.match(html, /#resource-chips\s+\.chip\.active\s*\{\s*background:\s*var\(--surface\)/);
  assert.match(html, /role="group" aria-roledescription="思维导图"/);
  const app = runtime({ width: 320, height: 260 });
  app.run('openExample();fitMap()');
  const fitted = JSON.parse(app.run('JSON.stringify({zoom,pan,bounds})'));
  assert.ok(fitted.pan.x + fitted.bounds.w * fitted.zoom <= 320);
  assert.ok(fitted.pan.y + fitted.bounds.h * fitted.zoom <= 260);
  app.run('openEditorMenu()');
  assert.match(app.get('#dialog-content').innerHTML, /删除选中分支/);
});

test('library search matches license and language with multiple terms and reset restores the full catalog', () => {
  const app = runtime();
  app.get('#resource-search').value = '数值计算 Apache';
  app.run('renderResources()');
  assert.equal(app.get('#resource-count').textContent, '2 项资料');
  assert.match(app.get('#resource-list').innerHTML, /MindSpore/);
  assert.doesNotMatch(app.get('#resource-list').innerHTML, /RT-Thread/);
  app.run("filter='电子';renderResources()");
  assert.match(app.get('#resource-list').innerHTML, /没有匹配/);
  app.run('resetResources()');
  assert.equal(app.get('#resource-count').textContent, '13 项资料');
  assert.equal(app.get('#resource-reset').hidden, true);
});

test('library details show verification date, separate code license and title-only generation boundary', () => {
  const app = runtime();
  app.run("openResource('rtthread-cn')");
  assert.match(app.get('#dialog-content').innerHTML, /2026-12-02/);
  const body = app.get('#dialog-content').innerHTML;
  assert.match(body, /gitee.com\/rtthread\/rt-thread\/blob\/master\/LICENSE/);
  assert.match(body, /访问条件/);
  assert.match(body, /JavaScript/);
  assert.match(body, /不会读取原站全文/);
  app.get('#resource-topic').onclick();
  assert.equal(app.run('page'), 'home');
  assert.match(app.get('#prompt').value, /RT-Thread/);
  assert.match(app.get('#prompt').value, /没有读取原站全文/);
});

test('node study preview attaches code/links through the actual edit history and preserves metadata in backups', () => {
 const app=runtime();app.run('openStudy()');assert.equal(app.get('#study-overlay').hidden,false);
 app.run('editStudy()');app.get('#study-note-text').value='复利说明';app.get('#study-language').value='Python';app.get('#study-code-input').value='print(100 * 1.1)';
 app.get('#study-links').value='说明 | https://example.com';app.run('saveStudyForm()');
 assert.equal(app.run('decodeStudyNote(current.nodes.find(n=>n.id===selected).note).study.code'),'print(100 * 1.1)');
 assert.equal(app.run('past.length'),1);app.run('undo()');assert.equal(app.run('decodeStudyNote(current.nodes.find(n=>n.id===selected).note).study.links.length'),0);
 app.run('redo()');assert.equal(app.run('decodeStudyNote(current.nodes.find(n=>n.id===selected).note).study.links.length'),1);
});
test('node study preview uses identical built-in scripts and safely displays saved code as text', () => {
 const app=runtime();app.run("openStudy('ring');studyStep(3)");assert.match(app.get('#study-body').innerHTML,/a\[5\] = 5/);
 app.run("selectStudyDemo('stack');studyStep(99)");assert.match(app.get('#study-body').innerHTML,/栈顶变成 2/);
 app.run("openStudy();studyState.note.study.code='<img src=x onerror=alert(1)>';renderStudy()");
 assert.match(app.get('#study-body').innerHTML,/&lt;img/);assert.doesNotMatch(app.get('#study-body').innerHTML,/<img src=x/);
});
test('node study preview cannot apply a generated candidate over a newer node revision', () => {
 const app=runtime();app.run(`openStudy();studyState.candidate={...VISUAL_LESSONS[0],id:'generated'};studyState.generationRevision=current.revision;applyEdit(()=>{current.title='新版'});applyStudyCandidate()`);
 assert.match(app.run('studyState.error'),/旧候选不能覆盖/);assert.equal(app.run('decodeStudyNote(current.nodes.find(n=>n.id===selected).note).study.generated===undefined'),true);
});

test('free placement fields are optional, validated and never required by legacy documents', () => {
  const app = runtime();
  assert.equal(app.run('validate(current)'), true);
  assert.equal(app.run("(()=>{const d=clone(current);d.placement='free';d.positions={};d.nodes.forEach((n,i)=>d.positions[n.id]={x:i*10,y:i*20});return validate(d)})()"), true);
  for (const code of [
    "d.placement='manual'",
    "d.placement='free';d.positions={ghost:{x:1,y:2}}",
    "d.placement='free';d.positions={};d.positions[d.rootId]={x:'1',y:2}",
    "d.placement='free';d.positions={};d.positions[d.rootId]={x:100001,y:0}",
    "d.placement='free';d.positions=[]"
  ]) {
    assert.throws(() => app.run(`(()=>{const d=clone(current);${code};return validate(d)})()`), /位置|布局/);
  }
});

test('free coordinates drive the visible scene and missing nodes fall back to auto layout', () => {
  const app = runtime();
  app.run('openExample()');
  const ids = JSON.parse(app.run('JSON.stringify(current.nodes.map(n=>n.id))'));
  app.run("current.placement='free';current.positions={};current.nodes.forEach((n,i)=>current.positions[n.id]={x:i*300+5,y:i*200+7})");
  const coords = JSON.parse(app.run('JSON.stringify(sceneCoords(current,false).map(p=>[p.node.id,p.x,p.y]))'));
  assert.equal(coords.length, ids.length);
  for (const [id, x, y] of coords) {
    const index = ids.indexOf(id);
    assert.equal(x, index * 300 + 5);
    assert.equal(y, index * 200 + 7);
  }
  app.run("delete current.positions[current.nodes[2].id]");
  const fallback = JSON.parse(app.run('JSON.stringify(sceneCoords(current,false).map(p=>[p.node.id,p.x,p.y]))'));
  const missing = fallback.find(([id]) => id === ids[2]);
  assert.ok(missing, 'the node without coordinates must still be rendered');
  assert.ok(Number.isFinite(missing[1]) && Number.isFinite(missing[2]));
});

test('free placement snapshots every node, including collapsed descendants', () => {
  const app = runtime();
  app.run('openExample();current.nodes.find(n=>n.id===current.rootId).collapsed=true');
  assert.equal(JSON.parse(app.run('JSON.stringify(sceneCoords(current,true))')).length, 10);
  assert.equal(JSON.parse(app.run('JSON.stringify(sceneCoords(current,false))')).length, 1);
  const positions = JSON.parse(app.run('JSON.stringify(freePositions(current))'));
  assert.equal(Object.keys(positions).length, 10);
  for (const value of Object.values(positions)) {
    assert.ok(Number.isFinite(value.x) && Number.isFinite(value.y));
  }
});

test('dragging a branch moves its subtree rigidly and commits one undoable revision', () => {
  const app = runtime();
  app.run('openExample()');
  const branch = JSON.parse(app.run("JSON.stringify(current.nodes.find(n=>n.parentId===current.rootId))"));
  const before = JSON.parse(app.run('JSON.stringify(Object.fromEntries(sceneCoords(current,false).map(p=>[p.node.id,{x:p.x,y:p.y}])))'));
  const revision = app.run('current.revision');
  const start = before[branch.id];
  app.run(`beginNodeDrag('${branch.id}', ${start.x}, ${start.y})`);
  app.run(`moveNodeDrag(${start.x + 80}, ${start.y + 40})`);
  app.run('endNodeDrag(false)');
  assert.equal(app.run('current.placement'), 'free');
  assert.equal(app.run('selected'), branch.id);
  assert.equal(app.run('current.revision'), revision + 1);
  const after = JSON.parse(app.run('JSON.stringify(current.positions)'));
  const subtree = JSON.parse(app.run(`JSON.stringify([...subtreeIds(current,'${branch.id}')])`));
  for (const id of subtree) {
    assert.ok(after[id], `missing position for ${id}`);
    assert.equal(after[id].x, before[id].x + 80);
    assert.equal(after[id].y, before[id].y + 40);
  }
  app.run('undo()');
  assert.equal(app.run('Object.prototype.hasOwnProperty.call(current,"positions")'), false);
  assert.equal(app.run('Object.prototype.hasOwnProperty.call(current,"placement")'), false);
});

test('releasing a 2D drag stops immediately without inertia', () => {
  const app = runtime();
  app.run('openExample()');
  const branch = JSON.parse(app.run("JSON.stringify(current.nodes.find(n=>n.parentId===current.rootId))"));
  const before = JSON.parse(app.run(`JSON.stringify(sceneCoords(current,false).find(p=>p.node.id==='${branch.id}'))`));
  app.run(`beginNodeDrag('${branch.id}', ${before.x}, ${before.y});moveNodeDrag(${before.x + 60}, ${before.y + 30});endNodeDrag()`);
  const after = JSON.parse(app.run(`JSON.stringify(current.positions['${branch.id}'])`));
  assert.ok(Math.abs(after.x - (before.x + 60)) <= 2, `x drifted from ${before.x + 60} to ${after.x}`);
  assert.ok(Math.abs(after.y - (before.y + 30)) <= 2, `y drifted from ${before.y + 30} to ${after.y}`);
});

test('other nodes move out of the way during a drag, not only on release', () => {
  const app = runtime();
  app.run('openExample()');
  const info = JSON.parse(app.run(`JSON.stringify((()=>{const c=sceneCoords(current,false);const a=c.find(p=>p.node.parentId===current.rootId);const b=c.find(p=>p.node.parentId===current.rootId&&p.node.id!==a.node.id);return{a:{id:a.node.id,x:a.x,y:a.y},b:{id:b.node.id,x:b.x,y:b.y}}})())`));
  app.run(`beginNodeDrag('${info.a.id}', ${info.a.x}, ${info.a.y})`);
  app.run(`moveNodeDrag(${info.b.x}, ${info.b.y})`);
  const pushed = JSON.parse(app.run(`JSON.stringify(nodeDrag.items.find(i=>i.id==='${info.b.id}'))`));
  const first = Math.hypot(pushed.x - info.b.x, pushed.y - info.b.y);
  assert.ok(first > 1, 'the neighbouring branch must be pushed while the finger is still down');
  app.run(`moveNodeDrag(${info.b.x}, ${info.b.y})`);
  const pushedAgain = JSON.parse(app.run(`JSON.stringify(nodeDrag.items.find(i=>i.id==='${info.b.id}'))`));
  const second = Math.hypot(pushedAgain.x - info.b.x, pushedAgain.y - info.b.y);
  assert.ok(second > first + 0.5, 'repeated frames keep easing the neighbour out instead of snapping');
  app.run('endNodeDrag()');
  const saved = JSON.parse(app.run(`JSON.stringify(current.positions['${info.b.id}'])`));
  assert.ok(Math.hypot(saved.x - pushedAgain.x, saved.y - pushedAgain.y) <= 2,
    'release must keep the eased position instead of snapping to a new one');
});

test('2D cards carry a layered shadow for the 2.5D look', () => {
  const app = runtime();
  app.run('openExample()');
  const svg = app.get('#map-svg').innerHTML;
  assert.match(svg, /id="node-lift"/);
  assert.match(svg, /filter="url\(#node-lift/);
});

test('connectors start straight and can be bent from their midpoint', () => {
  const app = runtime();
  app.run('openExample()');
  const svg = app.get('#map-svg').innerHTML;
  assert.match(svg, /class="graph-edge"/);
  assert.match(svg, /class="graph-link-hit"/);
  assert.doesNotMatch(svg, /class="graph-handle"/);
  assert.match(svg, / L/);
  const key = JSON.parse(app.run("JSON.stringify((()=>{const c=sceneCoords(current,false);const child=c.find(p=>p.node.parentId===current.rootId);return current.rootId+'>'+child.node.id})())"));
  app.run(`setEdgeBend('${key}', { x: 36, y: -28 })`);
  assert.equal(app.run(`current.bends['${key}'].x`), 36);
  assert.equal(app.run(`current.bends['${key}'].y`), -28);
  assert.match(app.get('#map-svg').innerHTML, / Q/);
  app.run('undo()');
  assert.equal(app.run('Object.prototype.hasOwnProperty.call(current,"bends")'), false);
});

test('bend metadata is validated against real nodes', () => {
  const app = runtime();
  const root = app.run('current.rootId');
  const child = app.run("current.nodes.find(n=>n.parentId===current.rootId).id");
  assert.equal(app.run(`(()=>{const d=clone(current);d.bends={['${root}>${child}']:{x:10,y:10}};return validate(d)})()`), true);
  assert.throws(() => app.run(`(()=>{const d=clone(current);d.bends={'ghost>${child}':{x:1,y:1}};return validate(d)})()`), /弧度|未知/);
  assert.throws(() => app.run(`(()=>{const d=clone(current);d.bends={['${root}>${child}']:{x:Infinity,y:1}};return validate(d)})()`), /弧度|坐标/);
});

test('cancelling a drag restores coordinates without writing a revision', () => {
  const app = runtime();
  app.run('openExample()');
  const branch = JSON.parse(app.run("JSON.stringify(current.nodes.find(n=>n.parentId===current.rootId))"));
  const before = JSON.parse(app.run('JSON.stringify(Object.fromEntries(sceneCoords(current,false).map(p=>[p.node.id,{x:p.x,y:p.y}])))'));
  const revision = app.run('current.revision');
  app.run(`beginNodeDrag('${branch.id}', ${before[branch.id].x}, ${before[branch.id].y})`);
  app.run(`moveNodeDrag(${before[branch.id].x + 120}, ${before[branch.id].y + 60})`);
  app.run('cancelNodeDrag()');
  assert.equal(app.run('current.revision'), revision);
  assert.equal(app.run('Object.prototype.hasOwnProperty.call(current,"positions")'), false);
  const after = JSON.parse(app.run('JSON.stringify(Object.fromEntries(sceneCoords(current,false).map(p=>[p.node.id,{x:p.x,y:p.y}])))'));
  assert.deepEqual(after, before);
});

test('collision resolution separates overlapping nodes with the minimum gap and scales to 500 nodes', () => {
  const app = runtime();
  const items = JSON.parse(app.run("(()=>{const items=[{id:'a',x:0,y:0,w:150,h:44},{id:'b',x:20,y:10,w:150,h:44},{id:'c',x:400,y:300,w:150,h:44}];resolveCollisions(items,new Set(),8,12);return JSON.stringify(items)})()"));
  const separated = (p, q) => (p.w + q.w) / 2 + 12 - Math.abs((p.x + p.w / 2) - (q.x + q.w / 2)) <= 0.5 ||
    (p.h + q.h) / 2 + 12 - Math.abs((p.y + p.h / 2) - (q.y + q.h / 2)) <= 0.5;
  for (let i = 0; i < items.length; i++) {
    for (let j = i + 1; j < items.length; j++) {
      assert.ok(separated(items[i], items[j]), `${items[i].id}/${items[j].id} still overlaps`);
    }
  }
  const started = Date.now();
  const overlaps = app.run("(()=>{const items=[];for(let i=0;i<500;i++)items.push({id:'n'+String(i).padStart(3,'0'),x:(i%25)*220,y:Math.floor(i/25)*80,w:150,h:44});items[0].x=items[1].x+10;items[0].y=items[1].y+5;for(let frame=0;frame<10;frame++)resolveCollisions(items,new Set(),4,12);let bad=0;for(let i=0;i<items.length;i++)for(let j=i+1;j<items.length;j++){const p=items[i],q=items[j];if((p.w+q.w)/2+12-Math.abs((p.x+p.w/2)-(q.x+q.w/2))>0.5&&(p.h+q.h)/2+12-Math.abs((p.y+p.h/2)-(q.y+q.h/2))>0.5)bad++}return bad})()");
  assert.equal(overlaps, 0);
  assert.ok(Date.now() - started < 3000, 'collision resolution must stay usable at 500 nodes');
});

test('released drag settles within the frame budget and keeps coordinates finite', () => {
  const app = runtime();
  app.run('openExample()');
  const branch = JSON.parse(app.run("JSON.stringify(current.nodes.find(n=>n.parentId===current.rootId))"));
  const start = JSON.parse(app.run(`JSON.stringify(sceneCoords(current,false).find(p=>p.node.id==='${branch.id}'))`)).x;
  app.run(`beginNodeDrag('${branch.id}', ${start}, 0)`);
  app.run(`moveNodeDrag(${start + 400}, 200)`);
  app.run('endNodeDrag(false)');
  assert.ok(app.run('lastSettle.frames') <= 40);
  assert.equal(app.run('Object.values(current.positions).every(p=>Number.isFinite(p.x)&&Number.isFinite(p.y))'), true);
  assert.equal(app.run('Object.values(current.positions).every(p=>Math.abs(p.x)<=100000&&Math.abs(p.y)<=100000)'), true);
});

test('long-press menu exposes add, edit, reparent, delete and organize with root restrictions', () => {
  const app = runtime();
  app.run('openExample()');
  const rootId = app.run('current.rootId');
  const childId = app.run("current.nodes.find(n=>n.parentId===current.rootId).id");
  app.run(`openNodeMenu('${rootId}')`);
  let body = app.get('#dialog-content').innerHTML;
  assert.match(body, /添加子节点/);
  assert.match(body, /编辑/);
  assert.match(body, /整理布局/);
  assert.doesNotMatch(body, /删除分支/);
  assert.doesNotMatch(body, /改父级/);
  app.run(`openNodeMenu('${childId}')`);
  body = app.get('#dialog-content').innerHTML;
  assert.match(body, /添加同级节点/);
  assert.match(body, /改父级/);
  assert.match(body, /删除分支/);
});

test('adding a node in free mode places it beside its parent; reparenting keeps coordinates', () => {
  const app = runtime();
  app.run('openExample()');
  app.run("applyEdit(()=>{current.placement='free';current.positions=freePositions(current)})");
  const rootId = app.run('current.rootId');
  const childId = app.run("current.nodes.find(n=>n.parentId===current.rootId).id");
  const parentPosition = JSON.parse(app.run(`JSON.stringify(current.positions['${rootId}'])`));
  app.run(`selected='${rootId}';nodeDialog('addChild')`);
  app.get('#node-text').value = '自由模式新节点';
  app.get('#node-form').onsubmit({ preventDefault() {} });
  const added = JSON.parse(app.run("JSON.stringify(current.nodes.find(n=>n.text==='自由模式新节点'))"));
  const addedPosition = JSON.parse(app.run(`JSON.stringify(current.positions['${added.id}'])`));
  assert.ok(addedPosition.x > parentPosition.x);
  assert.ok(Number.isFinite(addedPosition.y));
  const before = JSON.parse(app.run(`JSON.stringify(current.positions['${childId}'])`));
  app.run(`moveNodeTo('${childId}','${added.id}')`);
  assert.equal(app.run(`current.nodes.find(n=>n.id==='${childId}').parentId`), added.id);
  assert.deepEqual(JSON.parse(app.run(`JSON.stringify(current.positions['${childId}'])`)), before);
});

test('user zoom is clamped between 0.1% and 300%', () => {
  const app = runtime();
  app.run('openExample();fitMap()');
  app.run('zoomAt(1000, 195, 165)');
  assert.equal(app.run('zoom'), 3);
  app.run('zoomAt(0.0000001, 195, 165)');
  assert.equal(app.run('zoom'), 0.001);
  assert.equal(app.get('#zoom-label').textContent, '0.1%');
});

test('zoomAt keeps the map point under the anchor fixed', () => {
  const app = runtime();
  app.run('openExample();fitMap()');
  const before = JSON.parse(app.run('JSON.stringify({zoom,pan})'));
  const mapX = (200 - before.pan.x) / before.zoom;
  const mapY = (100 - before.pan.y) / before.zoom;
  app.run('zoomAt(zoom * 1.8, 200, 100)');
  const after = JSON.parse(app.run('JSON.stringify({zoom,pan})'));
  assert.ok(Math.abs((200 - after.pan.x) / after.zoom - mapX) < 1e-6, 'x anchor drifted');
  assert.ok(Math.abs((100 - after.pan.y) / after.zoom - mapY) < 1e-6, 'y anchor drifted');
});

test('pinch zoom follows the two-finger distance and midpoint', () => {
  const app = runtime();
  app.run('openExample();fitMap()');
  const start = JSON.parse(app.run('JSON.stringify({zoom,pan})'));
  const mapX = (200 - start.pan.x) / start.zoom;
  const mapY = (150 - start.pan.y) / start.zoom;
  app.run('beginPinch({clientX:150,clientY:150},{clientX:250,clientY:150})');
  app.run('updatePinch({clientX:100,clientY:150},{clientX:300,clientY:150})');
  const after = JSON.parse(app.run('JSON.stringify({zoom,pan})'));
  assert.ok(Math.abs(after.zoom / start.zoom - 2) < 0.02, `pinch scaled to ${after.zoom / start.zoom}, expected 2`);
  assert.ok(Math.abs((200 - after.pan.x) / after.zoom - mapX) < 1e-6, 'pinch midpoint x drifted');
  assert.ok(Math.abs((150 - after.pan.y) / after.zoom - mapY) < 1e-6, 'pinch midpoint y drifted');
});

test('double tap zooms to 2x around the tap and fits again when already zoomed in', () => {
  const app = runtime();
  app.run('openExample();fitMap()');
  const fitted = app.run('zoom');
  const before = JSON.parse(app.run('JSON.stringify({pan})'));
  const mapX = (220 - before.pan.x) / fitted;
  app.run('doubleTapZoom(220, 120)');
  assert.equal(app.run('zoom'), 2);
  const after = JSON.parse(app.run('JSON.stringify({pan})'));
  assert.ok(Math.abs((220 - after.pan.x) / 2 - mapX) < 1e-6, 'double tap anchor drifted');
  app.run('doubleTapZoom(220, 120)');
  assert.ok(Math.abs(app.run('zoom') - fitted) < 1e-9, 'second double tap must fit the whole graph');
});

test('the 3D view, its controls and its renderer are gone', () => {
  assert.doesNotMatch(html, /id="view-toggle"/);
  assert.doesNotMatch(html, /id="reset-view"/);
  assert.doesNotMatch(script, /drawMap3D|projectedItems3D|toggleViewMode|beginRotate3D|viewMode/);
});

test('optional relation links are validated and drawn as labeled cross-links', () => {
  const app = runtime();
  assert.equal(app.run('validate(current)'), true);
  assert.equal(app.run("(()=>{const d=clone(current);d.links=[{from:d.rootId,to:d.nodes[1].id,label:'包含'}];return validate(d)})()"), true);
  for (const code of [
    "d.links=[{from:d.rootId,to:'missing',label:'关联'}]",
    "d.links=[{from:d.rootId,to:d.rootId,label:'关联'}]",
    "d.links=[{from:d.rootId,to:d.nodes[1].id,label:'x'.repeat(41)}]",
    "d.links={}"
  ]) {
    assert.throws(() => app.run(`(()=>{const d=clone(current);${code};return validate(d)})()`), /关系|links|链接/);
  }
  app.run('openExample()');
  const children = JSON.parse(app.run('JSON.stringify(current.nodes.filter(n=>n.parentId===current.rootId).map(n=>n.id))'));
  app.run(`current.links=[{from:'${children[0]}',to:'${children[1]}',label:'跨分支关系'}]`);
  app.run('drawMap()');
  const svg = app.get('#map-svg').innerHTML;
  assert.match(svg, /跨分支关系/);
  assert.match(svg, /graph-link extra/);
});

test('the editor can add a demo set of cross-links and undo it', () => {
  const app = runtime();
  app.run('openExample()');
  const revision = app.run('current.revision');
  app.run('addRelationDemo()');
  assert.equal(app.run('Array.isArray(current.links)&&current.links.length>=2'), true);
  assert.equal(app.run('current.revision'), revision + 1);
  app.run('undo()');
  assert.equal(app.run('Object.prototype.hasOwnProperty.call(current,"links")'), false);
});

test('reduced motion commits the drag without running glide frames', () => {
  const app = runtime();
  app.run('openExample();settings.reduceMotion=true');
  const branch = JSON.parse(app.run("JSON.stringify(current.nodes.find(n=>n.parentId===current.rootId))"));
  const start = JSON.parse(app.run(`JSON.stringify(sceneCoords(current,false).find(p=>p.node.id==='${branch.id}'))`)).x;
  app.run(`beginNodeDrag('${branch.id}', ${start}, 0);moveNodeDrag(${start + 130}, 40);endNodeDrag()`);
  assert.equal(app.run('lastSettle.frames'), 0);
  assert.equal(app.run('current.placement'), 'free');
});

test('organize clears free positions and one undo restores them', () => {
  const app = runtime();
  app.run('openExample()');
  const branch = JSON.parse(app.run("JSON.stringify(current.nodes.find(n=>n.parentId===current.rootId))"));
  const start = JSON.parse(app.run(`JSON.stringify(sceneCoords(current,false).find(p=>p.node.id==='${branch.id}'))`)).x;
  app.run(`beginNodeDrag('${branch.id}', ${start}, 0);moveNodeDrag(${start + 50}, 30);endNodeDrag(false)`);
  const saved = JSON.parse(app.run('JSON.stringify(current.positions)'));
  app.run('organizeLayout()');
  assert.equal(app.run('Object.prototype.hasOwnProperty.call(current,"positions")'), false);
  app.run('undo()');
  assert.deepEqual(JSON.parse(app.run('JSON.stringify(current.positions)')), saved);
});

test('JSON backups carry free positions through export and import, while legacy backups still open', async () => {
  const app = runtime();
  app.run('openExample()');
  const branch = JSON.parse(app.run("JSON.stringify(current.nodes.find(n=>n.parentId===current.rootId))"));
  const start = JSON.parse(app.run(`JSON.stringify(sceneCoords(current,false).find(p=>p.node.id==='${branch.id}'))`)).x;
  app.run(`beginNodeDrag('${branch.id}', ${start}, 0);moveNodeDrag(${start + 70}, 30);endNodeDrag(false)`);
  const saved = JSON.parse(app.run('JSON.stringify(current.positions)'));
  await app.run("exportDoc('json')");
  const backup = JSON.parse(await app.downloads.at(-1).blob.text());
  assert.deepEqual(backup.document.positions, saved);
  assert.equal(backup.document.placement, 'free');
  const before = app.run('docs.length');
  await app.get('#import-file').onchange({ target: { value: 'free.json', files: [{ size: 500, text: async () => JSON.stringify(backup) }] } });
  assert.equal(app.run('docs.length'), before + 1);
  assert.deepEqual(JSON.parse(app.run('JSON.stringify(current.positions)')), saved);
  const legacy = JSON.parse(JSON.stringify(backup));
  delete legacy.document.positions;
  delete legacy.document.placement;
  await app.get('#import-file').onchange({ target: { value: 'legacy.json', files: [{ size: 500, text: async () => JSON.stringify(legacy) }] } });
  assert.equal(app.run('Object.prototype.hasOwnProperty.call(current,"positions")'), false);
  assert.equal(app.run('validate(current)'), true);
});
