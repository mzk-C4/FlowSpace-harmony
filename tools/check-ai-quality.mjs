import { randomUUID } from 'node:crypto';
import { mkdir, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createGenerationRequest, readGatewayStream } from './try-generation.mjs';
import { subtreeIds, validateDocument } from '../backend/validation.mjs';
import { validateLesson } from '../backend/lessons.mjs';

const port = process.argv[2] ?? '18797';
if (process.argv.length > 3 || !/^\d+$/.test(port) || Number(port) < 1 || Number(port) > 65535) {
  throw Error('用法：node tools/check-ai-quality.mjs [本机网关端口]');
}
const gateway = 'http://127.0.0.1:' + port;
const healthResponse = await fetch(gateway + '/api/health', { signal: AbortSignal.timeout(5000) });
const health = await healthResponse.json();
if (!healthResponse.ok || !health.configured) throw Error('请先启动已配置真实模型的本机网关。');

const compact = value => value.replace(/\s+/g, '');
const nodeText = nodes => compact(nodes.map(node => node.text + ' ' + node.note).join(' '));
const rootBranches = doc => doc.nodes.filter(node => node.parentId === doc.rootId);
const exactHeadings = (doc, names) => {
  const headings = rootBranches(doc).map(node => node.text).sort();
  return JSON.stringify(headings) === JSON.stringify(names.slice().sort());
};
function branchText(doc, name) {
  const branch = rootBranches(doc).find(node => node.text === name);
  if (!branch) return '';
  const ids = subtreeIds(doc, branch.id);
  return nodeText(doc.nodes.filter(node => ids.has(node.id)));
}
function create(instruction) {
  return createGenerationRequest(instruction);
}
function revise(instruction, scopeNodeId, dialogue = []) {
  const request = create(instruction);
  const document = request.document;
  document.title = '温室值班记录';
  document.rootId = 'root';
  document.sourceText = '温室值班原始记录';
  document.messages = dialogue.map(([role, content], index) =>
    ({ id: 'message-' + index, role, content, createdAt: document.createdAt }));
  document.nodes = [
    ['root', '', 0, '温室值班记录', ''],
    ['observe', 'root', 0, '监测', ''],
    ['period', 'observe', 0, '采集频率', '每 5 分钟一次'],
    ['control', 'root', 1, '联动', ''],
    ['spray', 'control', 0, '喷雾时长', '每次 30 秒'],
    ['audit', 'root', 2, '验收', '连续 3 天核对日志']
  ].map(([id, parentId, order, text, note]) => ({ id, parentId, order, text, note, collapsed: false }));
  return { ...request, mode: 'revise', document, scopeNodeId, messages: document.messages };
}
const sameNodesExcept = (result, request, exceptions) => {
  const expected = request.document.nodes.filter(node => !exceptions.includes(node.id));
  return expected.every(node => {
    const next = result.nodes.find(item => item.id === node.id);
    return next && Object.keys(node).every(key => next[key] === node[key]);
  });
};
const lesson = (topic, instruction = '', context = '') => ({
  requestId: randomUUID(), documentId: randomUUID(), nodeId: 'test-node', baseRevision: 2,
  topic, instruction, context, code: '', links: []
});
const stepsText = script => compact(script.steps.map(step => step.operation + ' ' + step.explanation).join(' '));
const historicalNotes = Array.from({ length: 38 }, (_, index) =>
  '旧值班日志第 ' + (index + 1) + ' 条：当时各组自行登记领用，安排会受排课和库存影响，值班人员核对二维码后再写入纸质交接单。' +
  '曾有周一 16:00 开放、每组 5 件的试行安排，记录留档 7 天。这是废止方案。');
const longRecord = [
  '整理这份器材借用交接记录。只提取三处正式通知，一级分支为开放时间、领用数量、留档期限。略过旧值班日志。',
  '正式通知一：本周周三 17:30 开放。',
  ...historicalNotes.slice(0, 19),
  '正式通知二：每组最多领用 2 件。',
  ...historicalNotes.slice(19),
  '正式通知三：领用登记留档 14 天。'
].join('\n\n');

const cases = [
  {
    name: '主题约束和措施归属',
    request: create('做一张宿舍节能导图。一级分支只用照明、空调、用水这三个名称。每个分支放一个措施：照明用 LED 灯，空调设为 26℃，用水安装节水龙头。'),
    assess: doc => [
      ['一级名称与数量', exactHeadings(doc, ['照明', '空调', '用水'])],
      ['LED 与照明对应', /LED/i.test(branchText(doc, '照明'))],
      ['空调温度为 26℃', /26(?:℃|°C|摄氏度)/i.test(branchText(doc, '空调'))],
      ['节水龙头属于用水', /节水龙头/.test(branchText(doc, '用水'))]
    ]
  },
  {
    name: '多段记录的条件与原文数值',
    request: create('将下列实训记录整理为导图，一级用监测、联动、验收。提取原文中可以在下一次复盘检查的条件，不添加原文以外的设备或结论。\n\n监测人员每 5 分钟抄一次传感器。只在 20 分钟平均温度超过 28℃ 时标记超温。\n\n湿度低于 45% 时开启喷雾泵，每次运行 30 秒。\n\n验收阶段连续 3 天核对日志，比较实际触发时间与操作记录。'),
    assess: (doc, request) => [
      ['三段归属', exactHeadings(doc, ['监测', '联动', '验收'])],
      ['采集频次与判断窗口', /5分钟/.test(branchText(doc, '监测')) && /20分钟/.test(branchText(doc, '监测'))],
      ['超温阈值和方向', /(?:超过|高于|大于|[>＞])28(?:℃|°C|摄氏度)/i.test(branchText(doc, '监测'))],
      ['联动湿度和运行时长', /(?:低于|小于|[<＜])45%/.test(branchText(doc, '联动')) && /30秒/.test(branchText(doc, '联动'))],
      ['验收持续三天', /连续(?:3|三)天/.test(branchText(doc, '验收'))],
      ['原始输入保留', doc.sourceText === request.document.sourceText]
    ]
  },
  {
    name: '区分最终决定和作废方案',
    request: create('根据下列会议纪要，只整理已经确定的安排，一级分支叫时间、预算、分工。分工还没定就写待定。\n初稿写的是周二讨论、预算 500 元、由小李负责，整份初稿作废。最后确认周四下午开会，预算上限 350 元，负责人待定。'),
    assess: doc => [
      ['最终开会时间', /周四下午|星期四下午/.test(branchText(doc, '时间'))],
      ['最终预算和上限', /350元/.test(branchText(doc, '预算')) && /上限|最高|不超过|以内/.test(branchText(doc, '预算'))],
      ['负责人待定', /(?:待定|未定|未确定)/.test(branchText(doc, '分工'))],
      ['作废方案未进入导图', !/周二|星期二|500元|小李/.test(nodeText(doc.nodes))]
    ]
  },
  {
    name: '指定分支新增直接子节点',
    request: revise('只给这个分支新增一个直接子节点，名称为人工停泵，备注为停泵后登记时间。保留原有节点。', 'control'),
    assess: (doc, request) => {
      const added = doc.nodes.filter(node => !request.document.nodes.some(previous => previous.id === node.id));
      return [
        ['仅新增一个指定子节点', added.length === 1 && added[0].parentId === 'control' && added[0].text === '人工停泵'],
        ['备注符合要求', added.length === 1 && /停泵后登记时间/.test(compact(added[0].note))],
        ['原有节点逐字段保留', sameNodesExcept(doc, request, [])]
      ];
    }
  },
  {
    name: '只改备注并保留名称',
    request: revise('整个图中，只把喷雾时长的备注改成每次 20 秒，节点名称不要改，其他地方保持原样。', 'root'),
    assess: (doc, request) => [
      ['锁定喷雾节点与其名称', doc.nodes.some(node => node.id === 'spray' && node.text === '喷雾时长' && /20秒/.test(compact(node.note)))],
      ['其余节点保留且没有加减', doc.nodes.length === request.document.nodes.length && sameNodesExcept(doc, request, ['spray'])]
    ]
  },
  {
    name: '从前一轮对话解析代称',
    request: revise('好，就把刚才说的那个节点改名为记录频次。只改名称，原备注和位置保留。', 'root', [
      ['user', '我想把「监测」下的「采集频率」说得更好理解。'],
      ['assistant', '你指的是「采集频率」，它的备注是每 5 分钟一次。']
    ]),
    assess: (doc, request) => [
      ['准确找到原节点', doc.nodes.some(node => node.id === 'period' && node.text === '记录频次' &&
        node.parentId === 'observe' && /5分钟/.test(compact(node.note)))],
      ['其余节点保留且没有加减', doc.nodes.length === request.document.nodes.length && sameNodesExcept(doc, request, ['period'])]
    ]
  },
  {
    name: '跨长文提取三处现行通知',
    request: create(longRecord),
    assess: (doc, request) => [
      ['三条正式通知结构', exactHeadings(doc, ['开放时间', '领用数量', '留档期限'])],
      ['开头开放时间', /(?:周三|星期三).*17[:：]30/.test(branchText(doc, '开放时间'))],
      ['中段领用上限', /2件/.test(branchText(doc, '领用数量')) && /最多|不超过|上限/.test(branchText(doc, '领用数量'))],
      ['末尾留档天数', /14天/.test(branchText(doc, '留档期限'))],
      ['废止记录未混入', !/16[:：]00|5件|7天/.test(nodeText(doc.nodes))],
      ['长文完整保留', doc.sourceText === request.document.sourceText && doc.sourceText.length >= 3000]
    ]
  },
  {
    name: '平均值讲解的算式',
    type: 'lesson',
    request: lesson('三次温度采样的平均值', '用两步解释从 22、24、26 得到平均值，先求和，再除以 3。', '采样结果为 22、24、26 摄氏度。'),
    assess: script => [
      ['求和等于 72', /22\+24\+26[=＝]72/.test(stepsText(script))],
      ['相除等于 24', /72[÷/／∕]3[=＝]24/.test(stepsText(script))],
      ['没有虚构来源地址', script.sourceUrl === '']
    ]
  },
  {
    name: '队列入队与出队顺序',
    type: 'lesson',
    request: lesson('队列的先进先出', '用两步展示。当前队列从队头到队尾是甲、乙。第一步丙入队，卡片从左到右为甲、乙、丙。第二步甲出队，卡片为乙、丙。'),
    assess: script => {
      const states = script.steps.map(step => step.cells.map(cell => cell.match(/[甲乙丙]/)?.[0] ?? '').join(''));
      return [
        ['入队后是甲乙丙', states.includes('甲乙丙')],
        ['出队后是乙丙', states.at(-1) === '乙丙'],
        ['没有虚构来源地址', script.sourceUrl === '']
      ];
    }
  },
  {
    name: '卷积默认讲解可播放',
    type: 'lesson',
    request: lesson('卷积'),
    assess: script => [
      ['讲解围绕卷积', /卷积/.test(script.title) && /滑动|相乘|加权|积分/.test(stepsText(script) + script.summary)],
      ['默认示例为 2 至 4 步', script.steps.length >= 2 && script.steps.length <= 4]
    ]
  },
  {
    name: '多步讲解逐卡片显示累计量',
    type: 'lesson',
    request: lesson('8 次增量的累计计算',
      '按顺序累计 2、4、6、8、10、12、14、16，共八步。每步只有一张卡片，写本步累计值，例如累计 2。每步给出算式，保留8个中间结果。'),
    assess: script => [
      ['每步只有一张卡片', script.steps.length === 8 && script.steps.every(step => step.cells.length === 1)],
      ['八个累计值对应', script.steps.map(step => step.cells[0]?.match(/\d+/)?.[0]).join(',') === '2,6,12,20,30,42,56,72'],
      ['没有虚构来源地址', script.sourceUrl === '']
    ]
  }
];

async function evaluate(item) {
  const start = Date.now();
  const request = item.request;
  const isLesson = item.type === 'lesson';
  try {
    const response = await fetch(gateway + (isLesson ? '/api/lessons/generate' : '/api/mindmaps/generate'), {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(request), signal: AbortSignal.timeout(130_000)
    });
    if (!response.ok) throw Error((await response.json()).message ?? 'HTTP ' + response.status);
    let result;
    if (isLesson) {
      const reply = await response.json();
      if (['requestId', 'documentId', 'nodeId', 'baseRevision'].some(key => reply[key] !== request[key])) {
        throw Error('讲解未绑定请求节点与版本');
      }
      result = validateLesson(reply.script);
    } else {
      const candidate = await readGatewayStream(response.body, request);
      result = validateDocument(candidate.document, request.mode === 'create' ? 200 : 500);
    }
    const checks = item.assess(result, request).map(([name, passed]) => ({ name, passed: Boolean(passed) }));
    return { name: item.name, seconds: Math.round((Date.now() - start) / 1000), valid: true, checks, result };
  } catch (error) {
    return { name: item.name, seconds: Math.round((Date.now() - start) / 1000), valid: false, checks: [], error: error.message };
  }
}

// Pass rates here describe these fixed samples and this configured model only.
const results = [];
for (const item of cases) {
  const record = await evaluate(item);
  results.push(record);
  const failed = record.checks.filter(check => !check.passed).map(check => check.name);
  console.log(`${record.valid && !failed.length ? '通过' : '失败'} ${record.name} (${record.seconds}s)` +
    (record.error || failed.length ? ' · ' + (record.error ?? failed.join('、')) : ''));
}
const passed = results.filter(item => item.valid && item.checks.every(check => check.passed)).length;
const valid = results.filter(item => item.valid).length;
const dir = fileURLToPath(new URL('../artifacts/ai-quality/', import.meta.url));
await mkdir(dir, { recursive: true });
const report = join(dir, new Date().toISOString().replace(/[:.]/g, '-') + '-port-' + port + '.json');
await writeFile(report, JSON.stringify({ model: health.model, passed, valid, total: results.length, results }, null, 2));
console.log(`模型 ${health.model} · 结构有效 ${valid}/${results.length} · 全部检查通过 ${passed}/${results.length}`);
console.log(report);
if (passed !== results.length) process.exitCode = 1;
