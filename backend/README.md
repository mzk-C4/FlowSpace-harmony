# FlowSpace 自然语言导图 AI 网关

Node.js 24+ 网关通过 OpenAI 兼容 Chat Completions 调用模型，网页和鸿蒙客户端共享同一套生成接口。服务端配置无效会返回可处理的错误。

## 启动

在新工程根目录执行：

```powershell
Copy-Item backend/.env.example backend/.env
# 在本地编辑 backend/.env，填写自己的供应商地址、模型和密钥
node --env-file-if-exists=backend/.env backend/server.mjs
```

环境变量：

| 变量 | 含义 |
| --- | --- |
| `LLM_BASE_URL` | 供应商兼容根地址，如 `https://example.com/v1`，或完整 `/chat/completions` 地址。不要填写平台网页地址。 |
| `LLM_MODEL` | 供应商实际可用的模型标识 |
| `LLM_API_KEY` | 只由服务器读取的密钥；不得进入 HAP、日志或仓库 |
| `HOST` | 默认 `127.0.0.1`；手机同局域网联调可设 `0.0.0.0` |
| `PORT` | 默认 `8787` |

`.env` 由 backend/.gitignore 忽略。局域网联调时，手机端使用电脑局域网地址。使用 HDC 反向映射时，手机端使用映射的回环地址。

网关根地址提供同源网页工作区。若使用本机 llama.cpp，可将兼容服务启动到 `127.0.0.1:11524`，并运行 `npm run start:local -- <模型名称>`。本机网关默认监听 `127.0.0.1:18797`，可在模型名称后附上端口。首次生成要求返回 JSON，修改结果由 JSON Schema 约束。配置指向回环地址时可省略密钥。[运行示例](../README.md)

## HTTP 与 SSE

`GET /api/health` 返回 `{configured,model,message}`。`configured:true` 只表示三个变量具备有效形状，不代表已连接或测试供应商；响应明确说明这一点。

`POST /api/mindmaps/generate` 使用 `Content-Type: application/json`。请求形状与共享 `GenerationRequest` 完全相同：

```text
requestId, documentId, baseRevision, mode(create|revise), instruction,
scopeNodeId, document(MindMapDocument), messages(ChatMessage[])
```

创建同样使用客户端传入的 documentId 和根 ID。`baseRevision` 必须等于传入文档的 revision。修改必须指定真实 scopeNodeId，整图修改也明确指定 rootId。

成功进入生成时返回 `text/event-stream`，每条事件为 `data: 单行JSON\n\n`，仅有四种：

```text
{type:'progress',message:string}
{type:'candidate',candidate:{requestId,baseRevision,document,summary}}
{type:'error',code:string,message:string}
{type:'done'}
```

candidate 必须完整通过校验才会发出；原始 token、模型推理字段和未完成 JSON 不会转发给客户端。候选 revision 保持 baseRevision，由客户端统一命令入口在用户确认后递增；网关没有文档长期存储，不能替代客户端的当前 revision 检查。

请求错误在 SSE 开始前返回普通 JSON `{code,message}`，HTTP 400/409/413/415；缺配置为 503。已开始 SSE 的上游或模型错误以 error 再 done 结束，HTTP 状态维持 200，客户端必须解析事件，不能只看 HTTP 状态。客户端关闭连接会立即中止上游请求；超时为 120 秒，整个生成与一次修复共用此期限。

## 校验与一致性

- 输入指令至多 20000 字符，请求体至多 512 KiB；上游响应至多 2 MiB。
- 首次候选至多 200 节点，修改候选及传入文档至多 500 节点，深度至多 8 层（包括根）。检查唯一根、父 ID、重复 ID、环、孤儿和字段类型。
- 首次生成时，模型输出标题与嵌套大纲，网关创建节点 ID。修改时，模型输出改动的节点及待删分支 ID。网关将改动应用到请求快照，保留文档身份、版本、原始输入和对话，校验后才向客户端返回完整候选。分支修改保留原文档标题。
- 修改范围外节点逐字段不变；范围根的 ID、父 ID 和顺序不能改变。保留节点不可重新分配 ID，新增节点只能位于选中子树内；子树内部允许新增、删除、改名、移动。
- 节点 ID 代表身份。服务端能验证 ID 唯一性、保留 ID、范围边界和完全相同节点被换 ID；无法凭语义判断“全部文本也被重写”的节点究竟是新建还是改名，因此客户端仍应显示候选预览供确认。
- 无效模型 JSON/树结构最多追加一次修复请求；第二次仍非法时不返回候选。网络、鉴权和限流错误不会触发结构修复或自动无限重试。
- 同一 documentId 一次只允许一个活跃生成，其他请求 409；网关最多同时运行 8 个文档生成。
- requestId 绑定规范化请求体摘要。相同 requestId/不同内容 409；相同活跃请求 409；已完成请求在进程内最多缓存 5 分钟、30 个候选（每 30 秒清理），重复请求回放候选而不重复调用供应商。失败/取消可用原请求重试。重启、过期或容量淘汰后不保证跨进程幂等，不声称持久化计费去重。

这是本机/可信局域网课程联调服务，没有公网账号鉴权；对公网部署应在受控 HTTPS 网关后接入鉴权与限流。现有接口不提供云端文档同步。

## 测试与验证边界

```powershell
node --test backend/tests/*.test.mjs
```

测试使用本地 HTTP 假上游，无外部凭据、无付费调用。验证跨网络块 UTF-8/SSE、候选结构、一次修复、取消与并发、请求重放、超时和错误。未配置/调用任何真实供应商，真实模型输出质量与供应商特定参数兼容性仍需使用者填入配置后实测。当前请求使用 `stream:true`、`temperature:0.2` 和 `max_tokens:12000`；供应商须支持这些 Chat Completions 字段。

## 任意主题的节点动态讲解

`POST /api/lessons/generate` 复用相同 `LLM_BASE_URL`、`LLM_MODEL`、`LLM_API_KEY`。密钥只在服务端配置，不发给手机或网页。网页从网关的 `/` 打开，使用同源接口；手机沿用个人页设置的后端地址。

请求 JSON：`{requestId, documentId, nodeId, baseRevision, topic, instruction, context, code, links:[{title,url}]}`。主题最多500字，补充要求2000字，说明10000字，代码6000字，链接最多8项且仅允许 HTTPS。网关不抓取链接全文，也不运行代码。

成功返回 JSON：`{requestId, documentId, nodeId, baseRevision, script}`。`script` 固定为 `id:'generated'`，`kind` 为 `array|stack|flow|compare`；包含标题、概述、规律/限制、可选原始来源、代码行和2–12个步骤。每步有 `title, explanation, operation, cells, active, start, end, codeLine`。cells最多8项，指针/高亮索引从0开始，缺省应显式填-1。代码最多40行；总脚本最多8000字符。无代码主题用概念、关系和公式解释。

调用真实模型后校验结果；结构不合法修复一次，仍失败返回502，不替换为内置演示。来源 URL 只能来自输入链接。与导图生成共享文档并发锁；取消连接/超时终止上游。未配置返回503。前端先预览，显式应用后写入原节点；旧 revision 不得覆盖新编辑。

补充要求留空时，默认用 2–4 步解释一个具体小例子。本机模型模式为讲解使用专用 JSON Schema，约束可播放字段和来源地址。

这套结构校验只能确认可渲染与索引有效，不能证明知识事实或推导正确；AI内容在页面标记为待核对。内置环形数组、队列和栈用于教学/调试，明确标注不是本次AI结果。任意主题通过四种受控视图表达，不生成或执行任意 HTML/JavaScript 动画。
