# Narrason App 架构

当前主线是设备独立编排，百炼承担云端推理，iCloud 承担配置与完成资料同步。

| 模块 | 职责 |
| --- | --- |
| `clients/macos/NarrasonLocal` | 原生 Mac UI、菜单栏、钥匙串、播放桥接；声音管理直连百炼 |
| `clients/ios/NarrasonLocal` | 原生 iOS UI、分享与系统动作、后台播放生命周期 |
| `clients/apple/NarrasonEngineCore` | iOS 原生人物路由、改写 SSE、Qwen WebSocket 流式执行 |
| `engine/` | Mac App 私有进程所用流水线与模型配置；不依赖 HTTP 服务目录 |
| `clients/apple/NarrasonLocalSettings` | 配置校验、版本发布/缓存、共享声音资源与哈希校验 |
| `clients/apple/NarrasonTerminalCore` | Apple 共享资料库、人物编辑、播放器/请求契约 |
| `clients/apple/NarrasonLocalShared` | 两端复用的平台播放、阅读、系统动作与离线图标资源 |
| `src/`、`worker/` | 独立保留的 Sites 静态兼容原型；不是 Apple App 的运行依赖 |

Mac 将 Node 与 bundled `engine.mjs` 放入 App Resources。每次请求启动一个私有子进程；凭据只经 stdin 传入，不放进命令参数、环境或磁盘。二进制音频以 IPC 帧送入原生连续播放。iOS 使用原生 Swift 引擎。两者共用配置/资料契约，尚非同一份执行源码。

Mac 是配置唯一写入者。先保存共享资源，再发布不可变配置 revision，最后写 HEAD；iOS 校验 revision/digest，失败保留缓存。历史只发布完整录音；重放不重新调用模型。未使用的剪贴板内容不落盘。

Obsidian 与外部 HTTP 接入已退出当前产品范围。旧服务不得作为新 App 的隐藏依赖。旧服务监听器、安装器与依赖服务的 Apple 工程已移除，旧实现可从回退分支或 Git 历史恢复。Git 合并、安装身份与资料激活各自独立验收，见切换报告。
