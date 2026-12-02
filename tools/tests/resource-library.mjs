// Execute the real native catalog and LibraryPage event methods. ArkUI rendering is
// verified separately in SDK Previewer; these tests do not emulate a browser/device.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
const root = new URL('../../', import.meta.url);
const read = path => readFileSync(new URL(path, root), 'utf8');
const moduleURL = text => 'data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(text, { mode: 'transform' })).toString('base64');
const catalogURL = moduleURL(read('entry/src/main/ets/data/ResourceCatalog.ets').replace(/^import .*;\r?\n/, ''));
const { OPEN_RESOURCES, RESOURCE_CATEGORIES, RESOURCE_LICENSE_URLS, RESOURCE_VERIFICATION, findOpenResources, resourceTopic } = await import(catalogURL);
function byId(id) { return OPEN_RESOURCES.find(r => r.id === id); }
const componentSource = read('entry/src/main/ets/ui/LibraryPage.ets');
const methods = componentSource.slice(0, componentSource.indexOf('  @Builder'))
  .replace(/^import .*;\r?\n/gm, '').replace('@ComponentV2', '').replace('export struct LibraryPage', 'export class LibraryPage')
  .replace(/@(Local|Param|Event)\s+/g, '');
const header = `import {OPEN_RESOURCES,RESOURCE_LICENSE_URLS,RESOURCE_VERIFICATION,findOpenResources,resourceTopic} from '${catalogURL}';
const $r = value => value;\nclass Scroller {scrollTo() {}}\n`;
const { LibraryPage } = await import(moduleURL(header + methods + '\n}'));
function page({ choice = 0, cancelled = false } = {}) {
  const app = new LibraryPage(), opened = [], topics = [], menus = [];
  app.getUIContext = () => ({ getFocusController: () => ({ clearFocus() {} }), getPromptAction: () => ({
    async showActionMenu(options) { menus.push(options); if (cancelled) throw Error('cancel'); return { index: choice }; }
  }) });
  app.onOpenResource = r => opened.push(r);
  app.onUseTopic = text => topics.push(text);
  return { app, opened, topics, menus };
}

test('13 stable resourceIds have complete independent verification metadata and official HTTPS license links', () => {
  assert.equal(OPEN_RESOURCES.length, 13);
  assert.equal(new Set(OPEN_RESOURCES.map(r => r.id)).size, 13);
  for (const r of OPEN_RESOURCES) {
    for (const key of ['id','title','category','description','url','source','language','kind','license']) assert.ok(r[key]?.trim(), `${r.id}.${key}`);
    const meta = RESOURCE_VERIFICATION[r.id];
    assert.equal(meta.resourceId, r.id);
    assert.equal(meta.verifiedAt, '2026-12-02');
    assert.ok(meta.resourceType && meta.access);
    assert.ok(RESOURCE_CATEGORIES.includes(r.category));
    for (const url of [r.url, RESOURCE_LICENSE_URLS[r.id], meta.codeLicenseUrl].filter(Boolean)) assert.equal(new URL(url).protocol, 'https:');
  }
  assert.match(byId('oiwiki-cn').license, /CC BY-SA 4.0.*SATA/);
  assert.match(byId('nju-os-cn').license, /CC BY-NC 4.0/);
  assert.match(byId('rtthread-cn').license, /文档内容以来源页条款为准.*Apache-2.0/);
  const hosts = new Set(['www.icourse163.org', 'www.xuetangx.com', 'oi-wiki.org', 'labuladong.online',
    'jyywiki.cn', 'docs.openeuler.org', 'www.openeuler.openatom.cn', 'docs.opengauss.org', 'opengauss.org',
    'prodocs.lceda.cn', 'www.rt-thread.org', 'www.paddlepaddle.org.cn', 'www.mindspore.cn',
    'www.modelscope.cn', 'help.aliyun.com', 'gitee.com']);
  for (const r of OPEN_RESOURCES) {
    assert.equal(r.language, '中文');
    for (const url of [r.url, RESOURCE_LICENSE_URLS[r.id], RESOURCE_VERIFICATION[r.id].codeLicenseUrl].filter(Boolean)) {
      assert.ok(hosts.has(new URL(url).hostname), `${r.id}: unexpected default destination ${url}`);
    }
  }
});

test('search combines category with case-insensitive multiple terms across source, license, language and URL', () => {
  assert.equal(findOpenResources('   ', '全部').length, 13);
  assert.deepEqual(findOpenResources('飞桨 Apache', '数值计算').map(r => r.id), ['paddle-cn']);
  assert.deepEqual(findOpenResources(' apache 中文 ', '电子').map(r => r.id), ['rtthread-cn']);
  assert.equal(findOpenResources('https://docs.opengauss.org/zh/', '全部')[0].id, 'opengauss-cn');
  assert.equal(findOpenResources('登录 课程', '课程平台').length, 2);
  assert.equal(findOpenResources('不存在的关键词', '全部').length, 0);
  assert.equal(findOpenResources('飞桨', '电子').length, 0);
  assert.equal(findOpenResources('', '数值计算').length, 2);
});

test('native filtering resets result count and lazy datasource for empty, matched and reset states', () => {
  const { app } = page();
  app.category = '课程平台'; app.filterResources();
  assert.equal(app.resultCount, 2); assert.equal(app.dataSource.totalCount(), 2);
  app.query = '不存在的资料'; app.filterResources();
  assert.equal(app.resultCount, 0); assert.equal(app.dataSource.totalCount(), 0);
  app.query = ''; app.category = '全部'; app.filterResources();
  assert.equal(app.resultCount, 13);
});

test('details and content/code license actions retain the exact selected resource and callback contract', async () => {
  const { app, opened, menus } = page({ choice: 1 });
  app.openDetails(byId('rtthread-cn'));
  assert.equal(app.showingDetails, true);
  assert.equal(app.selectedResource.id, 'rtthread-cn');
  await app.chooseLicense();
  assert.equal(menus.length, 1);
  assert.equal(opened[0].url, RESOURCE_VERIFICATION['rtthread-cn'].codeLicenseUrl);
  assert.equal(opened[0].id, 'rtthread-cn-license');
  app.openDetails(byId('nju-os-cn')); await app.chooseLicense();
  assert.equal(menus.length, 1);
  assert.equal(opened[1].url, RESOURCE_LICENSE_URLS['nju-os-cn']);
});

test('dismissing details or the native license menu produces no topic or source side effect', async () => {
  const { app, opened, topics } = page({ cancelled: true });
  app.openDetails(byId('paddle-cn')); await app.chooseLicense();
  assert.equal(opened.length, 0);
  app.detailClosed(); assert.equal(topics.length, 0);
});

test('theme creation delivers one title/intro-only prompt after sheet dismissal and retains filtering', () => {
  const { app, topics } = page();
  app.category = '系统'; app.query = 'openeuler-cn'; app.filterResources();
  app.openDetails(byId('openeuler-cn')); app.useTopic(); app.useTopic();
  assert.equal(app.showingDetails, false); assert.equal(topics.length, 0);
  app.detailClosed(); app.detailClosed();
  assert.equal(topics.length, 1);
  assert.equal(topics[0], resourceTopic(byId('openeuler-cn')));
  assert.match(topics[0], /没有读取原站全文/);
  assert.match(topics[0], /不要声称已阅读、总结或引用原站具体章节/);
  assert.equal(app.category, '系统'); assert.equal(app.query, 'openeuler-cn');
});
