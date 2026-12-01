# Narrason

Narrason 是 macOS / iOS / iPadOS 的个人讲述 App。设备自己编排任务，直接连接阿里云百炼完成改写与语音合成，通过用户授权的共享 Narrason 文件夹同步配置、声音资源和完成录音。日常使用不需要常驻 Mac 服务；“本地”指设备编排，模型推理仍在云端。

原文 → 固定本次配置 → 人物选择 → 整合口语化改写 → Qwen TTS → 连续 PCM 播放 → 完整录音入库。

## 当前产品与代码

| 位置 | 当前职责 |
| --- | --- |
| `clients/macos/NarrasonLocal` | Mac 主窗口、菜单栏、快捷键、控制中心、钥匙串、共享 Swift 引擎适配、开发者配置 |
| `clients/ios/NarrasonLocal` | iPhone/iPad App、快捷指令、分享动作、控制中心、任务及后台音频生命周期 |
| `engine/` | 旧 TypeScript 引擎，仅作行为回归参考和兼容构建；不进入 Apple App |
| `clients/apple/NarrasonLibraryCore` | 稳定资料库身份、唯一选择记录、访问事务、迁移盘点与 UUID/哈希对账 |
| `clients/apple/NarrasonEngineCore` | 两端共用的 Swift 路由、SSE 改写、Qwen 合成、试听、验证与诊断 |
| `clients/apple/NarrasonLocalSettings` | 配置发布/读取、共享人物目录、模板、复刻、云端删除 |
| `clients/apple/NarrasonTerminalCore` | 共享 SwiftUI、人物编辑状态、PCM 模型、历史/收藏/稍后听、保留策略 |
| `clients/apple/NarrasonLocalShared` | 由工程直接编译的平台播放、阅读、快捷键、系统动作与资源 |
| `clients/terminal-core` | JSON 契约及 Swift/TypeScript 常量生成，仍含旧远端路径 |
| `src/`、`worker/`、`.openai/` | 独立保留的 Sites 兼容原型，不是 Apple App 的运行依赖 |

Mac 顶层页面为播客 / 朗读 / 设置 / 开发者，菜单栏与主窗口使用同一任务和播放器。iOS 顶层为播客 / 朗读 / 设置。Mac 编辑全局模型与规则；Mac/iOS 均可编辑人物和声音。

**Mac 与 iOS 现在使用同一份 Swift 执行核心。** 平台层只保留系统入口、凭据、播放桥接和生命周期；主讲述、声音试听、路由和异常恢复共用源码。Mac App 不携带 Node，也不启动引擎子进程。Obsidian 保持现状。

[详细架构](ARCHITECTURE.md) · [2026-11-01 代码梳理报告](docs/architecture/app-audit-2026-11-01.md) · [SVG 框架图](narrason-architecture.svg) · [Mermaid 源图](narrason-architecture.mmd)

![当前组织框架](narrason-architecture.svg)

## 配置与资料

```text
Narrason/
├── library.json                     # 稳定 libraryID / schemaVersion / createdAt
├── Config/
│   ├── local-v1/HEAD.json + revisions/ # Mac 发布的基础配置
│   └── readers-v1/catalog.json        # 两端编辑的人物、声音与删除账本
│       同级 revisions/               # 人物修订回执
├── Avatars/<persona-id>/              # 模板、已有头像/人物资源、试听
├── History/<上海日期时间>_<UUID>/     # 完整录音；根下另有稍后听索引/保留策略
├── Favorites/<上海日期时间>_<UUID>/   # 收藏录音，排除自动清理
├── RunLogs/<device>/<request>.json    # 隐私安全的请求记录
└── VoiceOperations/receipts/          # 复刻回执的尽力发布副本
```

基础配置采用不可变 revision、哈希校验、HEAD 最后发布；人物目录叠加在基础配置上。每次新讲述使用读取到的配置快照。录音包包含 `audio.pcm`、`script.txt`、`original.txt`、`record.json`，最后发布 `record.json` 才可见。首次生成边收边播，历史重放不重新调用模型。取消/失败不作为成功录音入库；保存失败单独反馈。

API Key 留在各设备钥匙串，不进入共享 JSON、日志或打包资源。未使用的剪贴板内容不落盘；显式稍后听和完成录音保存正文。共享根由一个选择记录和 `LibraryContext` 统一，缓存、人物草稿、iOS last-good、录音和日志待发布目录按 libraryID 隔离。任务固定起始库，换库不会自动搬入旧库资料；选定库不可用时停止共享写入。基础/人物 revision 与 libraryID 组合为同一执行版本。

资料库 ID 独立于未来账户身份，目录移动保留 ID。当前没有账户登录或权限系统；API Key 仍属于设备钥匙串。人物改名、真机后台及真实双设备 iCloud 并发仍需后续验收。

## 构建与验证

兼容原型/参考测试需要 Node/npm；原生 App 需要完整 Xcode。工程由各自 `project.yml` 经 XcodeGen 维护，Mac/iOS 工程和 scheme 均为 `Narrason`。目录名、bundle ID 保留 Local 身份，兼容现有安装、偏好与钥匙串。

```sh
npm ci
npm run check
npm test
swift test --package-path clients/apple/NarrasonLibraryCore
swift test --package-path clients/apple/NarrasonEngineCore
swift test --package-path clients/apple/NarrasonLocalSettings
swift test --package-path clients/apple/NarrasonTerminalCore
npm run build:mac
npm run build:ios
```

原生构建仅需完整 Xcode；修改工程后使用 XcodeGen 重新生成。Node/npm 用于 Sites、契约生成和旧 TS 回归参考，不是 Apple App 的构建或运行依赖。API Key 仅在显式操作时读取并在进程内传递。

`npm run build` 构建旧引擎参考产物并打包 Sites 原型；`npm run dev` 只预览兼容原型，不运行 Narrason API。Sites 交付前运行 `npm run build` 和 `npm run test:sites`，产物须有 `dist/client/index.html`、`dist/server/index.js`、`dist/.openai/hosting.json`。

本轮资料库身份验收：Swift 四包共 126 项通过（LibraryCore 10、TerminalCore 66、LocalSettings 16、EngineCore 34）。Mac 已更新安装，确认同一稳定资料库 ID、211 条录音和旧录音回放；iOS 模拟器通过双库隔离、切回播放及配置页面验收。原共享 1,164 个文件哈希不变，旧本地录音和授权保留。详见[资料库验收记录](docs/architecture/shared-library-identity-next.md)。

前轮引擎迁移另有 JavaScript 56 项、Python 3 项及签名分发包检查 2 项通过，无跳过；Mac 真实百炼讲述、声音预览、回放与取消流程通过。短文扩写/事实补充仍是输出质量问题。真机后台、真实双设备 iCloud 并发、缓存命中及计费回退尚未验收，详见[引擎安装验收记录](docs/architecture/swift-core-acceptance-2026-11-02.md)。

## 文档入口

- [当前架构](ARCHITECTURE.md)：模块、执行流程与数据权威。
- [代码梳理与讨论清单](docs/architecture/app-audit-2026-11-01.md)：问题证据、冗余候选与建议顺序。
- [Swift 统一迁移说明](docs/architecture/swift-core-migration-2026-11-01.md)：能力继承、测试证据和未完成验收。
- [安装与运行验收](docs/architecture/swift-core-acceptance-2026-11-02.md)：签名安装、Mac 真实讲述、iOS 模拟器与发现的问题。
- [共享资料库身份与迁移](docs/architecture/shared-library-identity-next.md)：已实现的稳定 ID、访问事务、缓存隔离、账户边界与验收记录。
- [两套引擎比较](docs/architecture/engine-comparison-2026-11-01.md)：迁移前的 TypeScript / Swift 比较与决策依据。
- [Apple 开发说明](clients/apple/README-local-apps.md)、[iOS 说明](clients/ios/README.md)、[契约生成说明](clients/terminal-core/README.md)。
- [2026-10-31 切换记录](docs/architecture/local-cutover-audit-2026-10-31.md)：历史过程，工程名和测试数字以当前文档为准。
- [旧服务说明](docs/legacy/service-readme.md)：归档资料，不作为当前运行指南。

旧实现可从 `backup/pre-local-mainline-20261031` 或 Git 历史追溯。源码更新、安装切换与活跃资料迁移分别验收。Mac 已更新安装，原安装包留在 `build/swift-acceptance-20261102/previous-Narrason.app`。Swift 引擎安装验收未迁移或删除旧资料，真实测试新增两条完成录音。本次资料库身份实施与活跃库迁移单独记录于[资料库说明](docs/architecture/shared-library-identity-next.md)，旧资料与授权保留。
