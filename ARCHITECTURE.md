# Narrason 当前代码架构

更新：2026-11-02。这里描述当前工作区的实现；Swift 内核迁移见[迁移说明](docs/architecture/swift-core-migration-2026-11-01.md)，安装与运行证据见[验收记录](docs/architecture/swift-core-acceptance-2026-11-02.md)；原审查报告记录迁移前问题。

## 组织框架

![Narrason 当前代码组织](narrason-architecture.svg)

[SVG 原图](narrason-architecture.svg) · [Mermaid 源文件](narrason-architecture.mmd)

两端是独立执行的 Apple App，百炼提供云端模型，授权文件夹提供配置与资料同步。运行时没有中心 Narrason 服务、App HTTP 监听器或 Mac 转发依赖。

**两端主讲述共用 `NativeNarrationEngine`。** Mac：`LocalMacModel → NativeNarrationEngine`；iOS：`NarrationManager → NativeLocalClient → NativeNarrationEngine`。声音试听共用 `NativeNarrationEngine.preview`；开发者保存使用 `NativeEngineConfiguration` 校验。

## 模块与依赖

| 模块 | 职责与边界 |
| --- | --- |
| `clients/macos/NarrasonLocal` | AppKit 状态栏/主窗口、剪贴板、快捷键、Keychain、单请求控制、开发者设置、Swift 引擎适配 |
| `clients/ios/NarrasonLocal` | iPhone/iPad 宿主、Intent/分享/控制中心、Latest Request Wins、配置缓存、Now Playing 协调 |
| `engine/` | TS 行为参考，保留原测试与兼容构建，不进入 Apple App |
| `NarrasonEngineCore` | 两端共用引擎、Provider 传输、文本策略、校验、试听和隐私安全诊断；仍有早期 backend 壳待清理 |
| `NarrasonLibraryCore` | Foundation 资料库身份、选择、文件访问事务、盘点与录音对账；无 UI/账户/引擎依赖 |
| `NarrasonLocalSettings` | 配置仓库、基础配置发布、共享人物保存、模板、复刻、删除账本；依赖 TerminalCore |
| `NarrasonTerminalCore` | 共享 SwiftUI、人物草稿、PCM 模型、历史/收藏/稍后听、保留策略和显示契约；仍含旧远端服务客户端 |
| `NarrasonLocalShared/Mac`、`IOS` | 工程直接编译的平台播放器、阅读、快捷键及扩展接收代码；不是单独 Swift Package |
| `clients/terminal-core` | JSON → Swift/TS 常量；有效选项/PCM 契约仍与旧 HTTP/WS 路径混放 |
| `src/`、`worker/`、Sites 配置 | 独立兼容原型，不作为 Apple App 运行时设置页 |

Swift Package 依赖：`NarrasonEngineCore → NarrasonLocalSettings → NarrasonTerminalCore`，EngineCore 也直接依赖 TerminalCore；Settings 与 TerminalCore 均依赖最底层 `NarrasonLibraryCore`。因此名为 TerminalCore 的包同时承担产品 UI、持久化和底层契约，是后续需要拆分的边界。

两端人物页复用 `TerminalReaderEditorModel` 和 `TerminalReaderManagementView`，平台层负责文件选择、图片处理和试听适配。Mac 菜单栏与主窗口属于同一个 App/任务/播放器。

## 一次新讲述

1. 平台接收原文。iOS 的分享/控制中心入口还会处理网页、文件和稍后听；Mac 当前直接提交剪贴板文本，两端入口能力尚未完全对齐。
2. 固定起始 LibraryContext，读取基础配置并叠加共享人物目录，固定资料库 ID、基础/人物 revision 和本次配置值；API Key 从本设备钥匙串取得。
3. 选择人物，再应用该人物的压缩率、temperature、声音和表演参数。统一优先级为显式 ID → 前 100 个 Unicode 标量内最早匹配标记 → 用户标签分类 → 默认人物。
4. 普通文档使用全文 SSE 整合改写，超长文档按处理单元改写并携带前文结尾。全局规则和人物风格进入同一次改写上下文。
5. 双向输入时持续向一个 Qwen 任务提交句子；单次输入时等待完整口播稿再提交一次，最多 20,000 字符，设置 `enable_ssml: true`，不生成 SSML；音频仍连续返回。
6. PCM Int16 little-endian 单声道帧到达平台播放器即排队播放，同时写入临时录音，不等待完整文件。
7. 成功后发布完整录音包；合成完成与播放结束是两件事。失败/取消不发布成功录音。历史回放直接读取已有音频。

自动计费模式只在明确套餐耗尽/未购买、且尚未交付音频时，将完整任务从 Token Plan Plus 重跑到按量 Flash。普通网络、凭据或限流错误不触发付费回退。该规则只在共享 Swift 核心实现；自动回退已做离线测试，安装验收只调用按量路径，没有触发真实计费回退。

## 数据权威

| 数据 | 权威与写入者 | 发布 / 消费 |
| --- | --- | --- |
| 全局模型、规则、合成配置 | 当前资料库 `Config/local-v1`，Mac 开发者页写入，旧本地配置仅留作显式采用/恢复 | `Config/local-v1/revisions/<revision>.json` + SHA256 + HEAD 最后发布 |
| 人物、顺序、默认人物、声音、删除账本 | 共享 `Config/readers-v1/catalog.json`，Mac/iOS 均可写 | 比较保存基线、修订回执，读取时叠加基础配置 |
| iOS 可用配置缓存 | 设备本地 `Libraries/<libraryID>/Configuration/last-good.json` | 仅复用同库缓存，换库清空当前快照，不回落到其他库 |
| API Key | 各设备 Keychain | 不进入共享 JSON、日志、打包资源或进程参数 |
| 模板/试听 | `Avatars/<persona-id>/voices/<sound-id>/…` | 内容哈希命名、文件协调及校验，替换不删除旧模板 |
| 完成录音 | `History/`、`Favorites/` | UUID 为身份，目录日期用上海时区，`record.json` 最后发布 |
| 稍后听 | `History/.listen-later.json` | 显式保存原文，播放不自动删除 |
| 保留策略 | 所选 History 下的策略文件 | 共享策略、收藏排除、限制保存前确认；Mac 调用整合待补齐 |
| 运行日志 | 本地暂存，再发布 `RunLogs/<device>/<request>.json` | 使用共享记录构造器和 schemaVersion/deviceID/record 封装；读取兼容旧 iOS 裸记录；本地 outbox 按库隔离 |
| 复刻回执 | 设备本地 `Libraries/<libraryID>/VoiceReceipts/` | 云端返回 ID 后先落本地；配置保存成功后尽力发布共享副本，暂无恢复 UI |

`library.json` 是资料库身份权威，`LibrarySelection` 是设备唯一选择记录。配置、声音、历史和日志由同一 context 派生目录；context 持有授权并在每个事务内复核身份。不存在多个旧书签竞争优先级。旧书签只用于显式采用与恢复。

执行版本由 libraryID、基础 revision、人物 revision 的 SHA256 组合得到；日志同时保存三个分量。账户 ID、设备 ID、目录名都不参与资料库 ID。未来账户通过成员关系关联资料库，当前未实现登录、账户权限或账户级凭据切换。

生成期间切换库，录音与日志仍发布到起始库；原库离线时完整录音和日志进入对应 ID 的本地 outbox。换库不会继承另一库的草稿、配置或音频缓存，也不会自动导入旧库历史。显式采用先盘点/哈希，再增加 manifest 和备份选择记录，保留原文件及旧授权；同 UUID 内容冲突、重复活跃 libraryID、坏 manifest 都阻止自动处理。

完整包包含 `audio.pcm`、`script.txt`、`original.txt`、`record.json`。旧 v1/UUID 包兼容由共享资料库承担。收藏通过移动完整包保存，不重生成音频；自动保留策略排除收藏。

## 构建与遗留边界

两端 `.xcodeproj` 和 scheme 名均为 `Narrason`，与 `project.yml` 同步维护。Local 目录名、bundle ID、Keychain namespace、UserDefaults 不能作为普通冗余直接改名，需要显式迁移设计。

两端直接链接 Swift Package。原生构建不调用 Node/esbuild；Mac 增量构建会移除旧产物中的 LocalEngine。CPU 密集的长文预处理和 URLSession 文本流解析在主线程之外执行；MainActor 仅协调任务和 UI/播放事件，文本进度按 100ms 节流。单次输入等改写完成再建连，WebSocket 使用连接/活动超时，不再有固定五分钟讲述总上限。

`LocalAppView`、`LocalEngineBackend`、`LegacyRemoteBackend` 是早期壳/占位，未接入当前讲述入口。旧远端客户端仍在共享包中，少量工具函数/缓存键仍依赖它，不能盲删整个 TerminalCore。TS 的旧持久化、队列、增量 session、HTTP 合成分支仍有测试/脚本引用；Mac 试听已迁到共享 Swift WebSocket 路径。TS 仅作参考，不应再引回 App。

Obsidian 保持现状，不纳入本轮改动。Sites 必需文件继续保留。旧研究方案和切换日志是历史记录，不再作为现状架构。

## 后续顺序

本轮已完成两端统一 Swift 主讲述、试听、配置校验与诊断，并保留 TS 行为参考。Mac 已安装并完成基本真实讲述验收，iOS 完成模拟器安装和本地回放；输出质量、真机后台与 iCloud 多设备验收仍有未完成项。

统一资料根、稳定身份及按库隔离已实施，见[共享资料库身份与迁移](docs/architecture/shared-library-identity-next.md)。后续先做真机双端 iCloud 验收，再处理人物改名事务、保留策略整合及账户/成员关系设计。
