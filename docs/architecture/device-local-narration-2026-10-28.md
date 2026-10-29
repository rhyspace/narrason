# 去中心 Service：各设备本地讲述架构提纲

日期：2026-10-28。状态：**方向已确认；本文为产品与工程设计，尚未实施迁移**。

## 1. 决策与目标边界

Narrason 的讲述执行单元从“某一台 Mac 上的中心 Node Service”变成“每台设备上的本地讲述引擎”。iPhone、iPad、Mac 各自完成输入处理、人物路由、口播改写和 TTS 编排，直连千问 Responses API 与 Qwen Audio TTS，再立即播放返回的 PCM。这里的“本地”指编排与状态位于设备，LLM/TTS 推理仍由千问云端完成。

iCloud / 用户授权的共享文件夹负责同步资料，不承担讲述调度、消息总线或在线代理职责。已有完整录音可离线播放；新生成需要设备自身可访问千问，并持有对应凭据和可用 Voice ID。Mac 关机不应影响 iPhone/iPad 发起讲述、保存稍后听或编辑人物。

本轮范围仅为设计文档和持久决策记录：不迁移真实资料，不读取、导出或回传密钥，不调用付费生成/克隆，不修改现有链路，不重启服务、App 或其他排查会话。

### 必须保留的产品行为

- Apple 端继续共用原生“播客 / 朗读 / 设置”、人物编辑器、播放器、输入转换和历史模型；不另建一个本地测试工作台。
- 保留现有快捷指令文字输入、Action Button、控制中心“现在听 / 稍后听”和分享操作。稍后听只保存内容；链接/PDF/图片沿用现有转换边界，不能因架构迁移变成裸 URL 朗读。
- 保留自动人物、显式人物 ID、一次性压缩/语速覆盖、标签与别名语义。人物完整配置跟随资料库，不随可选 HTTP 地址变化。
- 保留首帧 PCM 即播、取消、iOS Latest Request Wins、完整录音发布，以及原文/口播稿的既有展示。
- 新架构仍是单用户产品，不引入账号系统。云服务凭据通过安全存储提供，不能因为去掉中心 Service 而塞进普通同步配置。

### 本设计与旧设计的关系

2026-10-03 的 [人物归客户端可行性研究](client-owned-personas-feasibility-2026-10-03.md) 曾延期；[本地缓存方案](apple-local-cache-icloud-2026-10-03.md) 仍描述当前实现。此次新授权将研究推进到**执行也归各端**，并非旧文档中“客户端有人物、服务器接快照执行”的中间目标。旧服务保留到兼容迁移完成，不能根据本文直接删配置、母本、历史或 launchd 注册。

## 2. 当前职责与迁移落点

以下依据当前工作树源码核对，未读取运行配置和密钥。工作树已有其他会话的链路排查修改，本文不把它们当作本轮成果，也不据此断言已部署行为。

| 当前位置 | 现有职责 | 目标落点 |
| --- | --- | --- |
| `server/pipeline.ts` | 输入规范化、别名/标签选人、章节拆分、提示词、Responses SSE、句子提交、模型路由/回退、统计、队列；另有链接提取/视觉转换调用 | 原生共享引擎的编排与千问适配器；文档转换继续经共享输入层调用 |
| `server/qwen-websocket.ts` | Qwen 任务生命周期、连续音频、超时、取消、usage | 端内 `QwenAudioSession`，不搬运 Node 运行时 |
| `server/config.ts` | 全局/人物配置、修订校验、母本及克隆结果保存、密钥加载 | 同步配置仓库 + 本地设备设置 + `CredentialStore` + 声音资源仓库，分开拥有 |
| `server/persona-assets.ts` | `Avatars/<persona ID>` 资源、只读 catalog、ID 改名及历史引用迁移 | 共享资料库资源与迁移模块；catalog 降为可重建视图 |
| `server/voice-deletions.ts` | 未引用音色删除、重试、防复活 | 跨端可恢复的声音操作记录；不能直接复制“单服务串行”假设 |
| `server/http.ts` | HTTP/WS 对外契约、配置 API、网页设置 | 迁移期旧入口；最终可选本机兼容适配器 |
| Apple `NarrasonTerminalCore` | 流协议客户端、共享 UI/模型、缓存、输入、历史与稍后听 | 保留公开终端能力，接入本地引擎；配置编辑不再强依赖 `/api/config` |
| `clients/terminal-core/` | JSON 契约与 Swift/TS 生成代码 | 扩展为执行语义/事件契约与跨运行时测试样例来源 |
| iOS / macOS adapter | Intent、剪贴板、音频系统、Now Playing、平台生命周期 | 职责继续保持在平台层 |

当前已有 `History/YYYY-MM-DD_HH-mm-ss_<UUID>/`、`Favorites/` 和 `History/.listen-later.json`；共享文件夹通过设备自己的授权访问。不要另起历史根目录，也不要把已有只读 `Avatars/catalog.json` 误当成可安全多端写入的完整配置库。当前声音模型包含 **3.1 Flash、3.0 Flash、3.0 Plus** 及各自多代克隆，不应退化成只有一对 Flash/Plus ID。

## 3. 目标架构与代码边界

```mermaid
flowchart LR
    subgraph Device[每台设备内独立执行]
        A[Intent / 分享 / 剪贴板 / 笔记] --> B[输入转换与固定请求快照]
        B --> C[人物路由]
        C --> D[一次集成口播改写 · SSE]
        D --> E[句子提交或 single-input]
        E --> F[一个 Qwen Audio 任务]
        F --> G[PCM 即时播放与本地暂存]
        G --> H[完整录音包发布]
        S[配置与人物仓库] --> B
        K[系统安全凭据仓库] --> C
        K --> F
    end
    C <--> Q[千问 Responses API]
    D <--> Q
    F <--> T[Qwen Audio WebSocket]
    S <--> I[iCloud / 已授权共享文件夹]
    H --> I
    I <--> O[其他设备的资料库副本]
```

### Apple 端：同一套代码执行

建议在 `clients/apple/` 新增独立 Swift Package `NarrasonEngineCore`，由现有 `NarrasonTerminalCore` 依赖。名称是规划建议，本轮不建空壳代码。避免让含 SwiftUI 编辑器的 TerminalCore 成为所有执行环境的必需依赖，也避免把上千行 pipeline 直接塞进现有网络客户端。

| 模块 | 对外职责 |
| --- | --- |
| `NarrationEngine` | 接受请求快照，输出事件流；拥有取消、状态机、背压与请求生命周期 |
| `PersonaRouter` / `OralizationPlanner` | 别名、标签分类、默认人物、章节策略、提示词与句子边界 |
| `QwenResponsesClient` / `QwenAudioSession` | TLS 鉴权、SSE 解析、WebSocket 任务与 usage；以协议注入网络和凭据 |
| `LibraryRepository` | 配置提交、资源读写、冲突、历史/稍后听与兼容迁移，不依赖某个 serviceURL |
| `CredentialStore` | 只按 credential profile 返回调用所需凭据；配置层只持引用 |
| `VoiceOperationCoordinator` | 克隆/删除操作凭证、模型和账号绑定、待恢复结果 |
| `TerminalCore` façade | 把本地引擎或旧远端 transport 接入现有 UI/播放器，避免平台分别改语义 |

引擎使用 Swift actor / 后台异步任务管理状态，不能把 SSE 解析、文件扫描和 TTS 提交都放在 MainActor。通过 `NarrationBackend` 抽象保留 `LocalEngineBackend` 与 `LegacyRemoteBackend`：迁移期显式选择后端；请求开始后固定，**不因网络失败悄悄改用远端或重复付费生成**。

一次请求固定：`requestID`、`libraryID`、执行语义版本、配置 revision、人物候选及模型/路由策略、单次覆盖、credential profile/version 引用。自动人物解析后的实际人物和数值进入运行结果与历史。同步更新只能影响下一个请求；凭据在内存按需取用，不落入快照文件。

事件契约沿用 accepted、progress、script、metadata、audio、completed/error 的语义，直连时通过内存事件流交付，无须设备先请求自己的 HTTP。`completed` 表示生成完成，播放队列仍可继续；配置提交、克隆与播放分别有自己的状态。

### “同一套链路”与跨运行时的现实边界

Mac/iPhone/iPad 可真正共用一个 Swift 引擎。Obsidian 插件运行在 JavaScript 环境，Hermes 常以 HTTP 调用；不能声称把代码放进 Swift Package 后它们就自动可用。

建议 Apple 原生先共用 Swift；非原生端先走**本机可选兼容入口**，随后用同一版本化规则、事件契约和 fixtures 验证 TS 实现。若最终要求所有平台运行完全相同的编排代码，需要另立 Swift 原生桥接或可移植内核选型验证，不在本轮预先承诺 Rust/WASM 重写。TS 运行时未交付前，Obsidian 移动端仍属于待迁移终端，不能宣布“全端已去中心”。

## 4. 本地链路必须保持的语义

1. 原文统一规范化；按现有规则处理显式别名、直接 ID 和自动标签分类。只依据用户管理的标签分类，无匹配用默认人物，不创造“其他”。保持人物 ID 唯一、标签唯一、至少一个人物、首位/default 一致。
2. 普通文档按整篇进行集成改写，通过 SSE 获得文本后按完整语句提交。超过 12,000 字符沿用标题优先、段落感知的章节策略；不是固定 500 字拆 LLM 请求。保留语言风格关闭时原文直达 TTS 的行为。
3. 默认 duplex 在同一个 Qwen 任务中多次 `continue-task`；情绪/表情标签启用时强制 single-input，完整文本保留段落和标签，`enable_ssml: true`，只提交一次，不生成 SSML。继续校验现有 20,000 字符上限，不静默拆任务。Qwen 协议头仍是 `streaming: "duplex"`。官方事件文档也明确了开启该选项后的单次提交限制。[Qwen 客户端事件](https://help.aliyun.com/zh/model-studio/qwen-audio-tts-client-events)
4. 终端实时播放保持 PCM Int16 little-endian、协商采样率、奇数字节拼接、首帧即播；不等待整篇、不在本地合并/转码。显式完整文件导出才使用已有编码格式路径。
5. 保留北京区域与现有 pay-as-you-go / Token Plan 路由、非思考默认值和顶层 `enable_thinking`。自动模式只有明确额度耗尽/未购买错误且尚未向播放/调用方交付音频时，才整体重启分类/改写/TTS 到允许的付费 Flash 路由；429、网络错误和一般鉴权失败不得触发。显式模型请求不被自动改写。
6. `previous_response_id` 是单次运行、账号与路由相关的供应商上下文，不作为可跨设备恢复的同步状态。换路由重新建立上下文。保留现有 SSE 停滞检测与独立请求恢复语义，以故障 fixtures 验证后再宣称 Swift 等价；供应商 `store` 策略另作数据留存决策。
7. 每设备/进程保留终端隔离与公平排队；iOS 维持 Latest Request Wins。去掉中心后无法靠原 `PipelineQueue` 保证全账号全设备并发上限。设保守本地并发、429 退避和显式错误；共享文件不充当配额锁。若需要严格账号总限额，就需要可选协调服务，这是额外能力。
8. 输入转换同样直连：网页正文提取、图片/扫描 PDF 的千问请求也经本地 provider adapter。PDF 文本层继续本地解析；保留大小/页数/字符上限、页面顺序和“失败不保存部分结果”。

## 5. 共享资料面与本地状态面

原则：**身份稳定、完成包不可变、可变索引可重建、所有写入可判断来源与版本**。同步从当前用户选定的 `Narrason` 文件夹增量演进。

| 数据 | 共享范围 | 本地独有 |
| --- | --- | --- |
| 模型/路由、共用口语化规则、输出、人物/标签/顺序/默认、参数 | 共享配置；端能力不足时提示，不改写共享值 | 设备能力、后端选择、局部诊断 |
| API Key | Apple 可选 iCloud Keychain；不是普通文件夹数据 | 实际调用的安全存储、设备单独配置模式 |
| 人物资源、母本、原始档案、各模型克隆代次 | 资源引用与校验哈希；按策略同步文件 | 下载副本、试听缓存、克隆操作暂存 |
| 完整历史包、收藏、稍后听 | 沿用现有共享库；新增版本化侧车状态 | PCM 接收 staging、播放缓冲、可重建搜索缓存 |
| 草稿、授权 bookmark、剪贴板、运行任务 | 默认不共享 | 草稿持久化；未使用剪贴板仍仅内存；当前 socket/请求不跨端接管 |
| 播放位置与运行记录 | 首阶段不跨端同步；历史保留生成来源和实际参数 | 本机播放游标、privacy-safe 运行日志、每设备并发设置 |

### 建议的增量文件布局

```text
Narrason/
  Config/v2/
    library.json                  # libraryID、schema 与最低 writer 版本；无密钥
    commits/<revision>.json       # 无密钥完整执行配置，parent revision(s)、来源设备
    HEAD.json                     # 可重建加速指针；不是唯一证据
  Avatars/<public-persona-ID>/     # 保留现有人物资源路径和母本/档案
  History/<date>_<UUID>/          # 原有 record.json、script.txt、audio.pcm 等
  History/.listen-later.json      # 迁移前权威；迁移后仅兼容视图
  Favorites/<date>_<UUID>/        # 保留既有收藏包约定
  LibraryState/v2/
    listen-later/<itemUUID>/<operationUUID>.json
    records/<recordUUID>/<operationUUID>.json
    voices/<operationUUID>/...    # 操作/结果凭证，不含鉴权头或原始请求体
```

这是目标格式草案，schema 需要在 P1 锁定。首版以完整配置的不可变提交 + parent revision 实现并发检测，不先做通用 CRDT。每次提交可写多个 parent 以明确记录冲突合并；HEAD 丢失或冲突时可由提交图重建，不能用文件 mtime 选赢家。设备 ID 使用随机标识，不写设备个人名称。

为人物增加稳定内部 `personaUUID`，继续把用户可改的公开 ID 作为 API `voice`。声音身份、母本、操作记录以稳定身份关联；资源路径仍遵循当前公开 ID 布局。ID 改名需要恢复日志和旧新映射，不能把“改名”误判为删除再克隆。历史保持旧包读取与现有显式 `voice` 改名例外；音频、正文、UUID 不变。

### 配置与同步冲突

- 启动和发起请求读取**本地最近完整且验证通过的配置**；后台同步更新。无缓存且配置或所需资源未下载时明确等待/失败，不去依赖 Mac 获取。
- 同 revision 的两端保存产生分支，保留双方。首版不静默合并：展示差异，由用户选择或逐项合并。保存生成以双方为 parent 的新提交。不同人物的独立变更以后可加入自动三方合并；相同字段、ID/标签、顺序/default、路由冲突必须显式解决。
- 配置冲突未解决时，允许按当前已验证的本地快照播放/讲述，并明确显示版本冲突；阻止声音删除等破坏性动作。编辑草稿不被后台更新覆盖。删除人物记录 tombstone，旧目录和延迟旧配置不能使人物复活。
- `NSFileCoordinator`、原子替换与 `NSFileVersion` 用于设备文件访问/冲突读取；**不提供跨设备分布式互斥**。扫描 iCloud conflict versions、验证提交图/资源哈希，才能判断是否完整。[Apple iCloud 文档同步示例](https://developer.apple.com/documentation/uikit/synchronizing-documents-in-the-icloud-environment)
- 非 iCloud 共享文件夹也须实现完整读取、不可变发布和冲突发现。SMB、第三方同步盘和普通本地文件夹的语义不相同；只对经过兼容验证的文件提供器承诺多端写，其他先提供本地/导入导出模式。
- 授权失效不静默写到另一个库；本地已缓存内容可读，待发布成果明确进入本地恢复区，提示重新授权。重启恢复后仍按原 UUID 发布，不生成重复包。

### 历史与稍后听

历史继续本机 staging 接收 PCM，成功完成后发布音频/文本，最后写 `record.json`；失败、取消、中断不会进入完整历史。新包附加文件大小/哈希等完成信息，旧包用兼容校验器读取。**写入顺序不等于远端到达顺序**：另一台设备看到 record.json 后仍须检查所需文件是否已到齐；下载中可显示占位，校验通过才能播放，不把占位误报成损坏或删除。

录音按 UUID 去重；同 UUID 不同内容进入冲突隔离，不用新包覆盖旧包。两个设备分别生成同一文章是两个合法录音，不按文本哈希自动删一个。历史保存实际人物/模型/速度/压缩及生成设备信息，旧记录未知字段保持未知。

稍后听从单一 `.listen-later.json` 逐步迁至“每条内容 + 不可变增删操作”，避免两端离线新增后整索引互相覆盖。条目用 UUID 识别，删除写 tombstone；再次收藏同文产生新 UUID。播放完成不删除条目，保存不触发合成。旧 JSON 可由新记录重建，**不能允许旧客户端继续把兼容视图当唯一写源**。

收藏/取消收藏、删除与保留策略同样是跨端可变状态。保留现有 History/Favorites 路径，通过 UUID 及侧车操作裁决临时双份；并发收藏优先保护，冲突时暂停自动清理。库删除与本机缓存淘汰分开：缓存清理永不删除共享包；跨端删除先写可恢复标记，物理回收放到同步状态已核对的后续操作。墓碑首版不自动压缩；长期离线设备重新加入先全量核对，不能恢复旧写源。

## 6. 密钥、安全同步与账号绑定

推荐 `CredentialProfile` 引用独立于配置内容：pay-as-you-go 与 Token Plan 分开，记录非敏感 profile UUID、地域、用途和版本。母本及克隆绑定 provider/account profile/地域/模型，不用 API Key 本身或其哈希作为共享账号标识。profile 由用户配置与受控校验关联，不能凭“两个 Key 长得相似”认定同账号。

Apple 首选系统 Keychain；可选择启用 `kSecAttrSynchronizable` 同步到同一用户的其他 Apple 设备。共享 access group、签名与 provisioning 必须实测，不假设相同 bundle 名即可互读。iCloud Drive 文件夹共享权限与 Keychain 同步是两件事，不能通过“共享文件夹”把 Key 自动交给另一 Apple ID。[Apple synchronizable 说明](https://developer.apple.com/documentation/security/ksecattrsynchronizable)

后台音频路径评估 `AfterFirstUnlock` 可访问性；同步项不能同时使用 `ThisDeviceOnly`。产品提供不同选择：允许同步的凭据，或本设备专用凭据；首次解锁前/钥匙串未同步完成时明确不可用。不要为每次后台生成添加必须交互的生物认证。[Apple 可访问性说明](https://developer.apple.com/documentation/security/restricting-keychain-item-accessibility)

跨非 Apple 平台首阶段要求设备各自配置安全凭据。Obsidian 的插件配置 JSON、Vault、用户选择的共享目录和诊断包都不能存明文 Key。桌面可通过本机原生入口使用系统安全存储；移动插件直连必须先验证宿主确有合适的安全存储和鉴权 WebSocket 能力。若不存在，就不能把“持久保存 Key 并直连”宣称为已支持。

后续如确有跨平台自动同步需求，再设计应用层加密凭据包：独立恢复材料、密钥派生/轮换、设备撤销和恢复流程一起设计，解密材料不与密文放在同一共享文件夹。首阶段不自建密码管理器。

迁移当前服务密钥时，只能由正式迁移功能在设备内直接送入目标安全存储，日志仅输出成功/失败；不得导出到普通 config、迁移报告或聊天。本轮不执行。移除设备只能阻止未来访问；已持有共享 provider Key 的设备需要供应商轮换才能真正撤销。单设备取消启用也不得误删同步钥匙串中其他设备仍需的项目。

## 7. 声音母本、克隆与删除

### 母本同步策略

默认共享人物元数据、当前和历史各模型克隆引用；**当前使用的精选母本随人物可用**，本机可按需下载。完整长录音、视频原始档案、旧实验素材保留独立归档，默认不为手机主动下载；用户可选择“仅本机 / 同步精选母本 / 同步完整档案”。母本缺失只影响试听和重克隆，有可用 Voice ID 时不应阻止普通 TTS。

母本按内容哈希和 MIME/长度校验，以现有 `Avatars/<ID>/voices/...` 资源引用定位；避免绝对路径与内联音频占满配置提交。替换母本新增资源版本，保留旧母本与旧克隆，普通同步不重克隆、不清理档案。母本是敏感资料；用户须知道开启共享后的文件访问范围，不能把普通共享文件夹描述为应用自行提供的端到端加密库。

### 克隆与删除的可靠性

克隆由发起设备完成，先落本地操作 ID、persona/identity UUID、母本 hash、目标模型和 credential profile，再调用云端并持久保存结果，然后发布配置提交。调用超时不等于供应商未创建成功；未知结果显示“待核对”，查询本次操作可能的结果，不盲目重试创建。设备丢失/离线时，其他设备不凭文件锁自动接管。供应商是否支持足够的查询/幂等标识需要验证。

Voice ID 必须与创建时 `target_model` 对应；3.1/3.0、Flash/Plus、不同账号/地域不可默认互换。当前官方接口列出 URL / Base64 Data URI 输入能力，但实施仍沿用项目批准的通道并按所选模型验证，不为此自动启用 OSS 或公网母本上传。[声音复刻 API](https://help.aliyun.com/zh/model-studio/voice-clone-design-http-api)

**云端物理删除是去中心设计最需要改变的地方。** 单服务能串行检查全部引用，多端离线时无法证明别的设备没有新增引用。建议继续保留“删除人物/声音时同步删除未引用云音色”的产品意图，但分两步显示结果：逻辑删除先提交；云端删除在条件满足时完成，之前明确显示待处理。

具体条件为：创建/删除操作有唯一执行设备；该设备已看到当前配置所有已知分支；有效设备集合已确认删除 revision，安装禁止重新引用目标 Voice ID 的 tombstone，并结束相关在途使用；所有待同步提交/克隆均无引用；未确认设备必须恢复核对或由用户明确退休。执行前再核对 profile 与引用。**共享文件夹租约或等一段时间不足以证明安全**，不能依赖超时自动接管。若同一账号的其他资料库也可能引用这些音色，需要纳入引用核对；无法证明作用域完整时保持待处理，不扫描或删除账号内无关音色。

永久离线设备使严格自动删除可能一直待处理；用户可恢复设备，或明确选择忽略其未同步变更并承担重新克隆风险。退休设备再加入必须重置到已确认库版本，禁止上传旧引用。该协议和确认文案需要产品评审；P1 未验证前保留旧服务删除功能并阻止两套 writer 同时操作同一声音库，不能假装已经达到等价可靠性。

## 8. iOS 后台直连的验收门槛

当前 `NarrateTextIntent` 是 `AudioPlaybackIntent`，`openAppWhenRun = false`，在 PCM 开始播放后返回，由 `NarrationManager` 继续处理。目标保持这个入口和 Latest Request Wins；后台可用性不能用模拟器编译成功替代。

直连后设备承担完整 SSE 和 WebSocket 生命周期。首音前要经历提取/分类/改写，single-input 还要等待完整稿，这段比播放期更容易失去执行机会。建议先做最小真机原型，使用系统支持的音频生命周期，主 App/Intent 运行期接管请求，实际 PCM 到达后立刻交付 `.playback` 音频队列；分享扩展只转交内容，不在扩展里运行整篇生成。

Apple 的后台下载 session 适用于文件传输，不能据此推导任意 SSE/WebSocket 编排能脱离 App 持续执行；普通 URLSession 能否继续工作取决于合法后台模式和实际生命周期。[后台下载说明](https://developer.apple.com/documentation/foundation/downloading-files-in-the-background) 有限后台执行时间也不是无限保证，应用可能提前到期。[后台执行时间](https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time)

不要用静音音轨、Live Activity 或轮询伪装后台音频来保活。暂停后没有真实音频、首音极慢、长篇 single-input 和系统终止都是独立失败场景。到期时取消 provider 任务，保留可恢复的待处理源内容/操作状态，绝不将半成品发布成完成历史；恢复需明确重试，不能自动重复计费。运行中的生成不承诺跨进程/跨设备续接。

真机矩阵至少覆盖：冷/热启动快捷指令且不打开 App、立即锁屏、duplex 与 single-input 长文、较慢分类/正文提取、弱网/蜂窝切换、来电/音频中断、蓝牙、暂停后回前台、重启后尚未首次解锁、重复触发/停止、强制退出与存储授权失效。测量首音、后台完成率、取消后残留任务、功耗与历史完整性。

如果“长文 single-input + 全程不打开 App”无法稳定满足，先报告明确限制并继续保留可选旧入口；是否允许该组合要求用户前台等待，需要新的产品决定。不能为满足它重新强制用户购买/常开 Mac，也不能静默改成 duplex 或拆成多段文件。

## 9. Obsidian / Hermes 与 HTTP 入口

建议**保留兼容协议，取消中心服务器必选地位**。

| 使用方 | 近期迁移 | 最终边界 |
| --- | --- | --- |
| Apple 原生 | 本地引擎优先，旧远端后端作为显式过渡选项 | 日常生成不依赖 HTTP、Tailscale 或 Mac；云端千问 HTTPS/WSS 仍必需 |
| Obsidian 桌面 | 可连接同机原生兼容入口，使用该机器的安全存储与引擎 | 桌面插件可选本机入口；不要求另一台中心 Mac |
| Obsidian 移动 | 迁移期保留用户明确配置的旧远端；另做宿主直连与安全存储验证 | 若要无其他设备，必须交付端内 provider transport/TS 引擎或真实可用的原生桥，列为独立验收项 |
| Hermes / OpenAI-compatible 调用 | 保留 `voice` ID 和模型别名、`/v1/audio/speech` | 调用宿主可选安装兼容入口；HTTP 仍缓冲输出，原生 WS 仍实时 PCM；非 Apple 宿主的打包另验收 |

可选入口只是该设备共享引擎的协议适配器：不拥有另一份人物真相、独立改写逻辑和密钥文件。保留 HTTP、旧 WS 首帧以及 `session-v1` 的兼容语义；版本化新增能力，不破坏现有客户端。iOS 不充当稳定的入站 HTTP server，也不能保证后台响应 Obsidian 对主 App 的 IPC；该路径不能凭设想当成已解决。

迁移期旧 Node 可以作为显式 legacy backend 独立存在；长期本机入口应调用原生引擎，不再要求每台设备跑 Node。启动 Apple App 不安装/启动/重启兼容监听。入口默认关闭、仅监听 `127.0.0.1`；确有远端兼容需求时继续 Tailnet-only Serve HTTPS，不改成 `0.0.0.0` 或 Funnel。纯 Apple 本地用户无需配置该地址。

Web 设置页在过渡期继续服务旧 Node；原生设置补齐全局模型/规则/输出后，作为本地配置的正式编辑入口。长远 Web UI 是否维护，取决于兼容入口用户需要，不能继续作为手机修改自身链路的必经之路。不存在额外自由输入输出工作台。

## 10. 迁移阶段、退出条件与分支建议

各阶段按门槛推进，不给尚未测量的工期承诺。当前工作树有其他任务未提交更改，本轮不切分支、stash 或改其代码。实施时用独立 worktree；以下只是分支命名建议。

| 阶段 / 建议分支 | 工作 | 完成与回退门槛 |
| --- | --- | --- |
| P0 `docs/device-local-architecture` | 本文、现状职责和待决项 | 仅设计；没有运行迁移或业务改动 |
| P1 `feat/local-engine-contracts` | 配置 v2、快照/事件、CredentialStore 协议、fixture；iOS 后台与插件宿主可行性 spike | 使用模拟/测试凭据或设备安全输入；锁定写入/冲突/删除协议；后台失败场景有真机证据 |
| P2 `feat/apple-local-narration-engine` | Swift 人物路由、Responses SSE、句子规划、Qwen WS、取消/usage/fallback | 离线 fixtures 与旧 TS 语义一致；用户选定测试后真机直连，关闭 Mac 服务仍成功；不读取/批量重克隆生产库 |
| P3 `feat/shared-library-config-v2` | 配置提交图、密钥安全存储接入、母本、历史完整性、稍后听操作、声音操作恢复 | 双设备并发/断网/冲突/删除与授权失效通过；真实旧包不变；可从备份及 journal 恢复 |
| P4 `feat/apple-local-backend-rollout` | 两 Apple App 接入、共享原生全局设置、输入提取、后台实测 | Mac 关闭/不在同一网络，iPhone/iPad 都可独立全链路；快捷指令/控制中心/分享各自验收；已安装 App 验证 |
| P5 `feat/local-compatibility-api` | 可选本机 HTTP/WS façade；Hermes、Obsidian 桌面契约回归 | 与本机原生共用引擎和库；HTTP/WS/session-v1、取消/排队/模型兼容通过；不强制远端中心 |
| P6 `feat/obsidian-device-local-runtime` | 移动端安全存储、provider 网络能力与 TS/桥接引擎 | 无外部 Mac 时 Obsidian 移动全链路成功；按同一 fixtures 和真实宿主验证，未达到则明确仍属兼容模式 |
| P7 `chore/retire-required-node-service` | 去掉必须安装 server 的引导；默认纯本地；保留可选兼容包 | 全部目标端退出旧写入；迁移、回退、数据核对已演练；是否卸载旧服务由用户显式决定 |

依赖：P2 可以和 P3 在契约稳定后分别开发；P4 依赖二者，P5/P6 依赖引擎语义固定。**Apple 本地成功不等于全部终端完成迁移；P7 不应抢跑。**

### 数据迁移与回退

1. 正式实施前制作可恢复清单和备份，确认所选资料库、配置 revision、全部人物/声音代次、母本 hash、历史 UUID、稍后听数量。密钥只在设备内迁移到安全存储，不进入清单。dry-run 只检查格式与引用，不生成、不删除。
2. v1 → v2 导入幂等，以来源 revision/operation ID 防重复。复制并验证先于切换；保留旧配置/目录和录音字节，不重合成。history 新字段可以补充侧车，不能批量重写原始包。
3. **写入所有权切换按资料库进行，不能按设备随意混写。** 旧 Web/Node/原生旧版 writer 与 v2 writer 不能同时编辑人物、稍后听和音色。旧版不会理解 v2 标记，不能指望加一个文件就能阻止它；要先升级可检查最低 writer 版本的兼容版本，或显式停用旧写入口。旧播放只读可继续保留。
4. 切换失败，恢复已验证 v1 备份或经验证的降级投影；v2 期间新增资料另保留待导入，不强行丢弃新人物/录音。冻结 v2 写入后才恢复旧 writer。回退不回收 provider 克隆，保留操作凭证以便核对。
5. `Avatars/catalog.json` 在过渡期间只由明确的当前 writer 发布为兼容投影，不能让 Node 定时发布旧目录把新资料盖回去。缓存命名从 serviceURL 主导改成 libraryID + profile + 执行 revision；跨库/账号不得串用声音试听。
6. 验收与切换均不自动卸载服务。源码通过、构建通过、安装生效、真机后台、跨设备 iCloud、第三方宿主六类证据分别记录。

## 11. 风险与开放问题

| 风险 | 影响与建议 |
| --- | --- |
| iOS 首音前与暂停期被挂起 | 最先做真机 spike，特别验证长文 single-input；没有证据前不能承诺无前台限制 |
| 多端离线写、文件到达乱序 | 不可变提交、显式冲突、tombstone 和资源完整性检查；不靠 mtime / 文件锁 |
| 云端删除与迟到引用 | 明确设备确认/退休流程，待处理状态可长期存在；不以“本机无引用”自动删除 |
| 克隆成功但结果丢失 | 操作日志、结果恢复、未知状态不盲重试；验证供应商查询能力 |
| 非原生端能力缺口 | Swift 无法直接覆盖移动 Obsidian，网络鉴权/安全存储必须实测 |
| 跨设备共用配额 | 只有本地并发上限；预算展示先做设备统计，不能伪装全账号实时强一致限额 |
| 电量、内存与 PCM 体积 | 边收边落 staging、有界缓冲与缓存淘汰；按真实耗电与长文内存测量 |
| 旧客户端写回/旧服务发布 | 版本门槛、资料库级 writer 切换；回退需冻结写入与资料核对 |
| 文件夹授权/Keychain 条件不一致 | 各自诊断；有配置不代表有密钥，有 Voice ID 不代表账号/模型可调用 |
| 上游 API 演进 | adapter 隔离；以项目现有模型和行为为迁移基线，供应商新模型/新 endpoint 另评估 |

建议下一步优先明确以下问题，不阻塞本轮提纲：

1. 首个交付门槛是否是 Apple 完全独立，随后补 Obsidian 移动；还是所有终端同时切换？建议先 Apple，但保留全端最终验收。
2. iOS 若某些长文/富标签请求必须前台等首音，是否接受显式限制？这是最早需要真实实验结果的产品取舍。
3. Apple 签名/分发条件能否提供共同 Keychain access group 与可同步项？若不能，是否先接受各设备单独安全录入？
4. 密钥是否希望跨 Apple ID 或跨平台自动同步？首版建议只做同账号 Apple 安全同步，其余独立配置。
5. 云端删除是否接受“所有活跃设备确认后再删，离线设备会导致待处理”？若要求严格即时自动删，必须承认额外协调服务或丢失离线变更的代价。
6. 精选母本默认同步、完整长录音默认仅归档是否符合使用习惯？由谁选择同步整个档案库？
7. Hermes 实际运行宿主/协议能力有哪些？Obsidian 移动是否允许选择共享 Narrason 库，还是先保留 Vault 独立历史？不要在没有宿主验证前合并两套历史。
8. 是否需要跨设备续播与统一用量？本轮保留为后续共享面，不把运行中任务、socket 或供应商 response ID 当作可接力对象。

## 12. 本轮结论与后续最小行动

建议选择 **Apple 原生共享引擎 + 文件型共享资料库 + 系统安全凭据 + 可选本机兼容入口**。中心 Node 从产品必需项退到迁移兼容项，随后可由同一原生引擎的协议 façade 替代。

下一轮最小可执行任务是 P1：锁定请求/配置/冲突契约，做 iOS 首音前后台及 single-input 真机验证，核实签名/钥匙串条件和 Obsidian 移动宿主能力，再决定 P2/P3 的具体实现范围。不要先卸载服务、搬库或批量改写业务。
