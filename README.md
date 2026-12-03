# FlowSpace · AI 思维导图

在鸿蒙手机上把一个主题或一段长文整理成树状导图。可以选中分支继续对话，先预览 AI 的修改，再决定是否应用。节点可手动增删、改名、移动或折叠。文档保存在本机，支持 PNG 全图、Markdown 和 JSON 备份。

## 在电脑上试一遍

**通过网关打开网页，即可输入一个主题或粘贴长文并生成导图。** 生成后进入编辑器，选择整图或一个分支继续整理，预览后确认应用。导图自动保存在当前浏览器。鸿蒙应用使用相同的生成协议与备份格式。

直接打开 [四页预览](docs/preview/index.html) 也可以离线编辑《信号与系统》示例和导入、导出备份。文件页与网关网页各自保存导图，可以用 JSON 备份在两边恢复。[网页操作说明](docs/preview/README.md)

编辑器使用美术馆图录式的 2.5D 画布：暖纸底、衬线根节点、编号分支和展签式叶子；拖动节点即可摆放，空白处平移，双指捏合或双击缩放，被挤开的节点会缓动让位，跨分支关系以虚线和标签显示。节点学习详情可保存说明、链接和代码，也可通过网关生成分步讲解。[画布说明](docs/preview/README.md) · [节点学习详情](docs/implementation/node-learning-result.md)

### 在电脑上用自己的模型

需要 Node.js 24+。在仓库根目录运行下面的命令，已有 `backend/.env` 时直接使用自己的配置。

```powershell
if (!(Test-Path backend/.env)) { Copy-Item backend/.env.example backend/.env }
# 在 backend/.env 填好 LLM_BASE_URL、LLM_MODEL、LLM_API_KEY，再启动
npm start
```

保持网关运行，打开 [FlowSpace 网页](http://127.0.0.1:8787/)。从终端生成可以使用下方命令，长文可用 `npm run try:ai -- --file "课程笔记.txt"` 读取 UTF-8 文件。

```powershell
npm run try:ai -- "按信号、系统和频域分析整理复习提纲"
```

命令会输出 JSON 备份的本地路径。模型密钥只由服务端读取。

### 用电脑上的开源模型运行

用 llama.cpp 启动兼容服务，再运行本机网关。将命令中的模型文件换成已下载的 GGUF 权重。这里的模型名称与 `--alias` 一致。[llama.cpp 运行说明](https://github.com/ggml-org/llama.cpp/tree/master/tools/server) · [Qwen3-4B-Instruct-2507 GGUF](https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF)

```powershell
llama-server --model "./Qwen3-4B-Instruct-2507-Q4_K_M.gguf" --alias Qwen3-4B-Instruct-2507 --host 127.0.0.1 --port 11524 --ctx-size 32768 --parallel 1
npm run start:local -- Qwen3-4B-Instruct-2507
```

两条命令在不同终端运行。浏览器打开 [本机模型工作页](http://127.0.0.1:18797/)。本地鸿蒙模拟器在「个人 → AI 服务」填 `http://10.0.2.2:18797`，保存后可测试连接。USB 真机使用授权设备的端口映射。供应商配置通过 `npm start` 加载。[华为模拟器联网说明](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides-V13/ide-emulator-access-network-V13/) · [真机步骤](docs/implementation/phone-testing.md)

手机端首页的「粘贴」可把剪贴板里的文字追加到草稿，直接进入长文模式。打开较大的 2D 导图时，画布先把中心节点显示在可读比例。用「适应画布」查看全图，或在「更多」中选择「聚焦选中节点」。

### 在电脑上预览原生页面

Windows 需要 PowerShell 7、HarmonyOS API 24 命令行工具、SDK Previewer 和 JDK 17。在本项目环境运行下列命令，用原生 ArkUI 渲染手机界面并输出截图到 `artifacts/native-preview/`。

```powershell
npm run preview:native
npm run preview:native -- -ColorMode dark
```

[首页](docs/screenshots/home.jpg) · [DIY 编辑器](docs/screenshots/diy.jpg) · [资料库](docs/screenshots/library.jpg) · [个人](docs/screenshots/profile.jpg) · [深色画布](docs/screenshots/diy-dark.jpg)

## 安装到手机

### HarmonyOS 4.3.0 兼容版

下载签名 APK 并用手机的「文件管理」打开安装。兼容版包含四个页面，导图保存在本机，AI 网关地址可在「个人」里设置。[安装包下载](https://github.com/mzk-C4/FlowSpace-harmony/releases) · [兼容包构建与安装](compat/android/README.md)

### HarmonyOS API 24 版

需要 API 24 或更高的鸿蒙手机、开启并授权 USB 调试，以及本应用 `com.mzk.flowspace` 的合法调试签名。公开构建产物为 unsigned HAP。本机签名工程里的证书与配置保留在仓库外。

```powershell
npm run build:harmony
npm run phone:check -- -Hap artifacts/entry-default-unsigned.hap
# 有签名工程后，将参数换成它的真实路径
./tools/build-harmony.ps1 -SigningProject 'D:/FlowSpaceSigning' -OutputDirectory 'D:/FlowSpaceHap'
# 使用上一步 VerifiedSignedHaps 中的实际文件，可带 -DeviceId 选择 hdc 设备
./tools/test-phone.ps1 -Hap 'D:/FlowSpaceHap/entry-default-signed.hap' -MapGateway
```

真机脚本会核对签名、包名、目标设备、API 和 Ability 启动结果，采用更新安装。USB 映射时手机后端地址使用 `http://127.0.0.1:8787`。其他电脑可用 `-Toolchain` 和 `-JavaHome` 指定工具路径。[签名与真机步骤](docs/implementation/phone-testing.md) · [三条课程演示](docs/部署与演示.md)

## 页面分工

| 页面 | 负责人 | 微调与联调内容 |
| --- | --- | --- |
| 首页 | 赵紫石 | 主题或长文输入、最近导图、整理和维护 8 门工科视频原站链接 |
| DIY 思维导图 | 黄崇杰 | 原生画布、节点增删改移、手势与布局、对话、撤销及导出 |
| 资料库 | 陈珂睿 | 维护 13 项国内中文学习资料，核对访问条件和使用条款，打磨检索与详情 |
| 个人 | 白长林 | 本地导图管理、JSON 恢复、外观、减少动效、后端配置 |
| 公共能力 | 马兆坤 | 领域命令、存储、AI 网关、合并、构建及验收 |

每位负责人可在 `entry/src/main/ets/ui/` 内调整自己的页面。页面共享双主题资源、系统线形图标和至少 44 vp 的常用触控按钮。旧学习工作台的 Git 快照位于 `archive/workbench-20261103`。[飞书分工与截图](https://nankai.feishu.cn/wiki/NVVxw1k9Sifu0okTLslcz0dRnbh)

## 验证与接口

```powershell
npm run check
npm test
npm run test:phone-scripts
```

启动真实模型网关后运行 `npm run check:ai -- 18797`。它会对中文指令、长文中的数值和条件、整图与分支修改、算式及讲解步骤逐项评分，并将结果写入 `artifacts/ai-quality/`。参数为本机网关端口。

专项手机脚本回归需要本机 SDK 和先前构建的 unsigned HAP。API 24 模拟器已验证真实模型生成、保存与 JSON 导出恢复。实体机签名安装、软键盘和触控体验待接机验证。[架构与本轮验收](docs/架构与验收.md) · [AI 协议](backend/README.md) · [AI 联调记录](docs/implementation/ai-connection.md) · [模块接口](docs/implementation/CONTRACT.md) · [视频来源](docs/implementation/videos.md) · [资料与许可](docs/implementation/resources.md)
