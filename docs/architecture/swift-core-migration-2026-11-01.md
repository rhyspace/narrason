# 统一 Swift 内核实施记录

2026-11-01 开始，源码迁移验证于 2026-11-02 完成。用户已批准 Mac/iOS 共用 Swift 核心，并要求继承原 TS 引擎的有效优化。基于现有未提交工作继续修改，Obsidian 未动。此文记录源码迁移阶段；其后用户授权的签名安装、真实百炼与模拟器检查见[安装验收记录](swift-core-acceptance-2026-11-02.md)。

## 已实施

- Mac 主讲述从私有 Node 进程改为直接调用 `NativeNarrationEngine`；删除 `BundledNarrationEngine` 和 runtime 打包脚本。Xcode 不再执行 Node/esbuild，增量构建清除旧 LocalEngine 产物。
- 两端声音试听共用 `NativeNarrationEngine.preview`，有模型/人物/文本校验和 12MB 上限，直接收集所选模型的原生 MP3；不做改写、转码或自动换通道。
- 开发者配置保存使用 `NativeEngineConfiguration`，执行前也使用相同校验。LocalSettings 保留基础持久化校验，不产生反向包依赖。
- 引擎统一路由：显式 ID 优先；auto 检查前 100 个 Unicode 标量内最早有效的名字/别名标记（支持空格和大小写）；再全文标签分类，无匹配用默认人物。
- 修复 Mac 历史回放未取消旧生成的问题，所有回调校验 run ID；iOS 音频缓冲回调加入播放代次校验，系统停止连到 manager 的取消路径。

## 能力继承与验证

| 旧引擎的有效能力 | Swift 处理 | 验证 |
| --- | --- | --- |
| 一个 TTS 任务，SSE 逐句提交，首帧开始播放 | 双向发送/接收并发，直接 Data 回调 | mock 验证改写未完成即收到音频；两端 App 编译 |
| 完整口播稿单次输入、标签、20,000 字符上限 | 完稿后才启动真实 socket，保留段落/标签，一次 continue-task，enable_ssml:true，协议头 duplex | 单次提交、延迟建连、超长不建连、原文逐字保留测试 |
| 富语言情绪/拟声开关、全局模式 | 共享官方允许列表与作用范围，开关强制单次输入；无标签回到全局模式，不受旧 test-reader 字段影响 | 全局/标签模式测试 |
| 12,000 字以内全文，长文按结构处理 | 标题/段落优先，超大块按句子/标量回退；纯文本预处理在后台；JSON/HTML/Markdown 常用结构转换 | 长文无漏字、标题边界、JSON/HTML 事实测试；不宣称不同转换库逐字等价 |
| 剪贴板乱码恢复与临时压缩/速度 | 继续使用 TerminalSpeechRequest 的共享恢复，显式覆盖不改保存配置；字数元数据沿用 UTF-16，单次输入限额按 Unicode 标量 | 原有输入测试 + 新覆盖/Unicode 测试 |
| 分类后复用原文上下文 | store:true、response ID / previous_response_id、x-dashscope-session-cache，长文结构引用 | mock 检查引用与正文；真实缓存命中/费用未测 |
| 关联改写首文本卡住/空流恢复 | 12 秒未出文本或 IncompleteTextStream 时，只重发同一单元一次，保留人物/路由/温度/提示词，带回原文 | EOF 和计时恢复测试；部分文本后不重发 |
| 瞬态上游错误重试 | HTTP 429/500/502/503/504 和网络故障，最多 3 次，1/2 秒退避；已出文本不重试；取消/明确额度或未购买错误不重试 | URLProtocol 注入 503、401、429、403 和流中断；不请求公网 |
| 只在无音频时整条计费回退 | 只有 auto + 自动计费 + 明确额度/未购买可 Plus→Flash，重新选择人物和改写；首音频后禁止 | 原有及新 fallback 测试；普通限流不切付费 |
| 长讲述超时与取消 | 保留连接/活动超时，取消关闭 socket 并停止子 Task；移除固定 300 秒讲述总上限，发送/接收均刷新活动时间 | 取消/关闭测试；真实慢连接和超长讲述仍需验收 |
| 标题与正文分离 | 碎片化标题缓冲，标题不提交 TTS | 原标题测试 |
| 进度、用量与阶段耗时 | 字数/标题/阶段回调；LLM usage/cached tokens、TTS usage、首文本/首音频、改写/TTS/接收/总耗时、音频长度/RTF、merge=0 | usage/隐私日志/阶段测试；两端同一记录构造器 |
| SSE 与普通 JSON 响应兼容 | 字节级 SSE 保留空事件边界和 Unicode；普通 JSON 提取文本/ID/usage；拒绝不完整响应 | transport 和 SSE 测试 |
| 流式音频低开销 | 无 base64/跨进程传输；引擎不再保留全量 PCM；网络文本解析在非 MainActor，长文后台预处理，UI 文本进度 100ms 节流 | 构建与调用链检查；未做性能基准，不给速度/内存改善百分比 |

具体用例在 `NarrasonEngineCore/Tests`。Core 的 34 项中包含原 17 项，另增加 17 项；新增项覆盖上述关键迁移边界。Core 仍有早期 backend 壳测试，不将测试数解释为完整 App 场景数量。

文本预处理采用新的共享 Swift 实现，不继续依赖 marked/html-to-text。常用结构和信息保留已测试；复杂嵌套 HTML、特殊 Markdown、外部实体等还需真实资料集验收。不能以单元测试推断所有文章输出逐字等价；LLM 输出本身也有随机性。

## 日志与资料

`NativeNarrationLog` 构造统一的隐私安全记录，两端都使用 schemaVersion/deviceID/record 发布封装。Mac 沿用原本的本地 request-log archive，以便现有开发者视图继续读取；iOS 保留离线 outbox。未改写已发布历史记录，也未迁移旧 iOS 裸日志。记录不含原文、口播全文、密钥或上游任意报错正文；未知 usage 保持未知，不补造费用。

旧 TS 暂留作行为参考与兼容测试，`engine/` 和 `Engine/main.ts` 不进入 App。旧服务队列、session-v1 服务协议、多文件 HTTP 合并不是当前 Apple App 路径，没有搬入原生引擎。两端仍保留各自的触发、播放桥接和系统生命周期。

## 验证与限制

- npm check 通过；JS 56 项通过、2 个依赖真实签名安装包的控件验收跳过，Python 3 项通过。
- Swift EngineCore 34 项、LocalSettings 14 项、TerminalCore 63 项通过。
- Mac / iOS 含扩展无签名 Debug 完整构建通过；本轮构建产物确认不带 Node / LocalEngine；预置旧 runtime 哨兵文件后增量构建成功移除。Mac 二进制离线配置自检通过（未签名运行时系统有 sandbox-extension 提示，因此不将其解释为发布签名验收）。
- 迁移前审查复现包中的路由两项及模型校验现已修复，并进入正式测试；人物改名和组合配置 revision 两项仍是独立问题。

后续安装验收已验证 Mac 真实讲述和声音预览、两端签名构建与包检查、iPhone 模拟器本地回放。TerminalCore 增加旧终端标识兼容测试后为 64 项通过。尚未完成：真实缓存命中/计费回退、首帧/内存/能耗基准、iPhone/iPad 真机快捷指令后台和锁屏持续播放、系统扩展实际触发、双设备 iCloud 冲突；短文压缩/事实保留也未通过质量验收。详见安装验收记录，不将源码切换和构建成功解释为全场景通过。

原审查 R03 资料库身份/缓存、R04 人物改名、R07 流式 seek、R08 Mac 网页输入、R10 组合版本、R11 保留策略等未因本次引擎迁移自动完成，保留后续处理。没有在这次迁移中混入活跃资料库迁移或大规模删除。
