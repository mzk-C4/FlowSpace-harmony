# FlowSpace 兼容包

HarmonyOS 4.3.0 上使用签名 APK 安装。应用内包含 FlowSpace 的首页、DIY 导图、资料库和个人页面。导图、对话和偏好保存在手机的应用空间，JSON 备份可在兼容版、浏览器预览和原生版之间恢复。APK 复用同一份网页界面和 AI 网关协议。[华为安装说明](https://consumer.huawei.com/cn/support/content/zh-cn01089223/)

本地编辑与文件导出可离线使用。AI 生成和继续整理需要能从手机访问的 FlowSpace 网关。在「个人 → 设置网关地址」配置地址，再点「检测连接」。默认地址为 `http://127.0.0.1:18817`，供 USB 调试使用。

## 构建并安装

在 Windows 上，使用 PowerShell 7、JDK 17、Android SDK 35 和 Build Tools 35.0.0。

```powershell
pwsh -File tools/build-android-compat.ps1 -AndroidSdk 'D:/tools/android-sdk' -Jdk 'D:/tools/jdk17/jdk17.0.21_1'
adb -d install -r artifacts/android-compat/FlowSpace-2.0.1-HarmonyOS-4.3.apk
```

构建使用独立的本机签名，首次生成签名材料并存放在当前用户的本地应用数据目录。更新安装需要用同一份签名。

如需连接本机模型，先按根目录 README 启动 llama.cpp，在电脑和手机之间建立 USB 转发。

```powershell
npm run start:local -- Qwen3-4B-Instruct-2507 18817
```

```powershell
adb -d reverse --no-rebind tcp:18817 tcp:18817
```

使用「个人 → 导入备份」选择 JSON 文件。编辑器中的「导出」会打开系统文件选择器，可保存 JSON、Markdown 或 PNG。[Android 系统文件选择器](https://developer.android.com/training/data-storage/shared/documents-files)
