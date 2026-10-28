# Narrason macOS App

macOS 14+ 菜单栏 App。点击菜单栏图标、启动 App 或 Finder 重新打开，显示紧凑的原生迷你播放器。封面开始朗读最新剪贴板；空闲／停止显示 App 图标，播放显示人物头像。封面右侧的主 App 按钮带服务连接状态小亮点，点击进入可缩放、记忆尺寸的 Narrason 主窗口，默认显示播客库。

- **播客库**：已完成录音的搜索、继续收听、文字详情与删除。沿用共享 Apple 历史库和播放器。
- **朗读者**：完整人物目录与编辑，包括头像、外部 voice ID、默认人物、标签、语言风格、Temperature、压缩、富语言标签、TTS instructions、语速/音调/音量，以及多组模板录音和独立 Flash/Plus 克隆、归一化、试听。
- **设置项**：原有服务端 / 客户端安装与开关、重启、连接地址、历史文件夹、快捷键；App 重启／退出位于窗口右上角图标。人物摘要表已移除。

页面切换保留已打开的编辑器、播客库详情和播放任务。顶部按钮朗读最近复制的文字；剪贴板缓存只在内存中保存。终端讲述继续使用共享 PCM WebSocket 协议。

朗读者完全使用 SwiftUI 和 AppKit：原生侧边列表、分区检查器、文本编辑器、数值滑块、文件选择面板和音频播放器。`TerminalReaderConfiguration`、`TerminalReaderService`、`TerminalConfigurationTransport` 与 `TerminalApplicationSection` 位于 Apple 共享核心；Mac 适配层负责草稿、文件选择和预览播放生命周期。此阶段不改 iOS 界面。

配置请求始终发往客户端已保存的服务地址。人物编辑保存前会重新读取服务配置，保留最新全局设置，并拒绝覆盖其他界面的并发人物修改。上传、复刻和预览先保存草稿；更换模板清除该组原克隆结果；Flash 和 Plus 独立克隆。关闭／重启 App 会保护未保存的人物草稿。

共享播放器悬浮于所有页面之上，采用原生毛玻璃，页面末尾留有可滚动空间。页面切换不停止播放。

在项目根目录构建：

```bash
npm run build
npm run build:menubar
```

产物为 `dist/Narrason.app` 与独立服务端 `dist/NarrasonServer`。客户端不打包 HTML 编辑器或 WebView。更新客户端不会自动重启托管服务。


## 系统控制中心（macOS 26+）

`npm run build:menubar` 使用 Xcode 26+ 和 XcodeGen，通过 `clients/macos/project.yml` 构建宿主与 WidgetKit 扩展，再签名嵌入完整 App。SwiftPM 仍用于客户端测试，单独的 `swift build` 产物不含控制中心扩展，不能作为分发 App。

更新并打开 App 后，在系统控制中心的“编辑控制”中搜索 Narrason，添加“现在听”或“稍后听”。两端统一使用 Narrason 品牌标记，稍后听带时钟角标。朗读按钮由主 App 读取一次剪贴板并复用现有流式讲述；稍后听只保存原文，不请求服务、不启动或中断播放。macOS 14/15 仍可使用 App 内的稍后听列表，系统控件要求 macOS 26 或更新版本。

实际分发包检查：`NARRASON_MAC_CONTROLS_APP=dist/Narrason.app node --test tests/apple-controls.test.mjs`。检查嵌入扩展、宿主动作元数据、版本一致性、控件种类及签名。
