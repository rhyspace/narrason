# Mac TypeScript 与 iOS Swift 引擎比较

> 这是迁移前决策材料。用户已批准统一 Swift，实施结果见 [迁移说明](swift-core-migration-2026-11-01.md)。

日期：2026-11-01。范围：当前工作区的 Apple App，不涉及 Obsidian。用户倾向统一 Swift，最终技术路线尚未确定。本轮仅比较，不切换引擎、不删除业务代码。

## 判断

**长期建议 Mac/iOS 共用 Swift 执行核心；短期不能直接用现有 iOS 引擎替换 Mac 引擎。**

现有 TS 的优势是业务细节和异常处理积累；Swift 的优势是与当前两个 Apple App 的部署、生命周期及共享包结构一致。目标应是将已确认需要的能力迁入一个共享 Swift 核心，而不是让 Mac 直接接受当前 iOS 实现的全部行为。

这里的引擎是任务编排，不是本地语音模型。两者都访问百炼；统一语言不会自动改善音色、口播质量或模型计费。改写提示词、原文处理、路由和分句不同，才可能让输出不同。没有进行性能对照测试，不能承诺首帧延迟、CPU、内存或能耗改善幅度。

## 当前实现比较

| 维度 | Mac：TypeScript / Node | iOS：Swift | 对统一决策的影响 |
| --- | --- | --- | --- |
| 主链路 | 人物选择、SSE 改写、连续 Qwen WebSocket、双向/单次输入、限条件付费回退 | 已实现相同大类能力，并非空壳 | Swift 可以作为迁移基础，无须从零开始 |
| 两端复用 | 当前仅 Mac 运行；iOS 没有这套 runtime | 包声明支持 macOS 14 / iOS 18，Mac 工程已引用，但主讲述尚未调用 | Swift 路线最贴合现有 Apple 产品结构 |
| 异常恢复 | 有 HTTP 瞬态错误重试、取消信号；分类关联改写在未出文本时可退回独立请求 | 检测 SSE 未完成、校验任务 ID、支持取消；缺少等价的重试和关联请求恢复 | 不能只迁正常成功链路；重试必须限定在安全阶段 |
| 长文与分句 | 标题/段落/句子回退较细，并处理 Markdown/HTML 章节；单次输入完成改写后才建 TTS 连接 | 有 12,000 字处理单元和句子缓冲，但结构识别/标点口径不同；先建 TTS，另有 300 秒总上限 | 长文、慢改写和单次输入必须单列验收 |
| 上下文复用 | 分类返回 response ID，改写可使用 previous_response_id，失败时有一次无关联重发路径 | store:false，改写独立提交原文 | 属于需明确保留或放弃的行为；不能保证缓存命中或成本收益 |
| 统计和诊断 | 已采集文本/TTS token usage、首帧和阶段耗时；Mac IPC 接入日志 | 主要返回正文、人物和字符统计，生成进度未完整贯通 | 若直接替换，会丢失现有诊断能力 |
| 模型/人物校验 | Zod schema 和执行前启用模型校验较完整 | 有基础配置验证，但已复现人物优先级及模型启用校验缺口 | Swift 强类型语言并不等于当前配置已经强校验；目前仍大量使用动态 JSON |
| 部署链路 | App 内自带 Node；构建需准备 runtime、检查动态库依赖、签名和打包 JS | 可直接链接同一 Swift Package | 有机会移除一整条 Mac runtime/IPC 分发链路 |
| 传输和内存 | PCM 经 base64 JSON 行跨进程；TS 边回调音频边保留完整 chunks，结束还拼接完整 Buffer | 音频以 Data 回调给宿主，引擎仅累计字节数 | Swift 可去掉这部分复制/编码与引擎内部全量 PCM 副本；总 App 内存仍取决于播放器和历史写入 |
| 取消与故障边界 | 子进程可终止，也隔离部分崩溃；需额外处理进程退出和回调归属 | 同进程 Task，适合共享任务模型；引擎缺陷也可能直接影响宿主 | 移除进程桥会简化一部分逻辑，同时失去这层进程隔离 |
| 并发结构 | JS 流水线位于子进程，不在 Swift UI 主线程执行 | 引擎和 transport 目前都标为 MainActor，字符串解析也在其上执行 | 统一时应拆出执行 actor；不能把现有类原样扩大为所有业务的主线程入口 |
| 代码负担 | 保留旧服务队列、HTTP/文件、增量 session 等历史分支；Mac 试听仍实际依赖 HTTP | 更聚焦设备端，但依赖配置包与混有 UI/持久化的 TerminalCore，另有未接入的 backend 壳 | 两者都有结构债务；统一不应机械搬运旧分支 |
| 测试依据 | 当前测试覆盖分句、单次输入、恢复、Provider 与打包等路径 | 已有 mock 流式、取消、回退、标题和 SSE 测试；17 个 EngineCore 测试还包括早期壳 | 两套都具备基础，但通过数不能证明行为等价；需要共同 fixtures 和 App 验收 |

## 需要明确的边界

- 统一的是配置解释、人物路由、提示词、长文/分句、Provider 协议、回退、错误和事件契约。不要继续各写一套同名实现。
- 平台触发、Keychain、后台生命周期、Now Playing、音频播放桥接保留适配层。Mac 快捷键与 iOS App Intent 不需要同化。
- 资料库书签、人物改名、播放旧回调等问题不能靠换语言自动修复，仍需分别修复。
- 声音复刻/删除大部分已在共享 Swift 服务；但试听还有 Mac TS HTTP 与 iOS Swift WebSocket 两条路径。移除 Node 前必须统一或显式迁移试听。
- 本次不为尚未确定的跨平台/服务器需求保留两套长期产品引擎。TS 可以暂作回归参考，Obsidian 保持原状。

## 如果最终决定统一 Swift

建议采用“目标统一，能力逐项迁移”的方式：

1. 冻结行为契约：同一原文/配置/请求选择，得到一致的路由、模型通道、提示词结构、文本提交、统计和错误；先修已复现缺口。不要用两次 LLM 生成文本逐字相同作为等价标准。
2. 补齐 Swift：长文、关联上下文策略、阶段超时、安全重试、usage/进度、试听；将纯执行从 MainActor 和 UI 包中拆出。
3. Mac 接入共享 Swift：保留短期可回退路径，用模拟 Provider 及受控真实请求对照；不要对真实输入默认双跑，以免重复收费。
4. 验收后移除 Node/IPC：确认主讲述、配置验证、声音试听等实际调用全部替换，再删除 runtime、桥接、构建分支和仅服务旧入口的代码。

切换门槛至少包括：首帧前播放、长文无遗漏、单次输入一次提交及 20,000 字限制、无音频时才允许付费回退、取消无旧回调污染、历史可回放、两端统计/日志一致，以及 iPhone 后台/锁屏和 Mac 打包验收。

## 代码依据

- [Mac IPC 入口](../../clients/macos/NarrasonLocal/Engine/main.ts)、原 Swift 进程桥（迁移后已删除）、原 runtime 打包脚本（迁移后已删除）。
- [TS 流水线](../../engine/pipeline.ts)：`oralizationSections`、`retryFetch`、`oralizeChunkStream`、`synthesizeWithSingleInput`、`previewClonedVoice`。
- [TS WebSocket](../../engine/qwen-websocket.ts)：连接/活动超时、usage、chunks 和取消。
- [Swift 引擎](../../clients/apple/NarrasonEngineCore/Sources/NarrasonEngineCore/NativeNarrationEngine.swift)、[Provider transport](../../clients/apple/NarrasonEngineCore/Sources/NarrasonEngineCore/NativeProviderTransport.swift)、[包平台和依赖](../../clients/apple/NarrasonEngineCore/Package.swift)。
- [共享声音服务](../../clients/apple/NarrasonLocalSettings/Sources/NarrasonLocalSettings/SharedVoiceService.swift)、[iOS 试听](../../clients/ios/NarrasonLocal/Sources/LocalReaderManagement.swift)。
- [完整审查及复现结果](app-audit-2026-11-01.md)。本比较基于实现及前轮离线验证，不新增真实 Provider 或性能测试。
