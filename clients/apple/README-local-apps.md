# Narrason Local · 独立 Apple 客户端

Mac 内嵌完整讲述引擎；iOS 已于 2026-10-31 接入原生 Swift 本地编排，直接请求阿里云 Responses SSE 与 Qwen TTS WebSocket。两端均不需要旧 Narrason Server 或 Mac 中转。“本地”指设备端编排，语言模型与语音模型仍使用阿里云。文末为最新实现与验证，较早章节保留阶段记录。

| 项目 | 独立工程 / scheme | Bundle ID |
| --- | --- | --- |
| iOS 18+ / iPadOS 18+ | `clients/ios/NarrasonLocal/NarrasonLocal.xcodeproj` / `NarrasonLocal` | `com.narrason.ios.local` |
| macOS 14+ | `clients/macos/NarrasonLocal/NarrasonLocal.xcodeproj` / `NarrasonLocal` | `com.narrason.macos.local` |

两端显示名均为 **Narrason Local**，产物名 `NarrasonLocal.app`。Mac 是普通窗口 App。旧 `clients/ios/Narrason`、Mac `NarrasonMenuBar` 及其 Actions/Controls、工程和默认产物保持原样。Mac 不提供服务端/客户端切换、访问地址、连接测试或打开旧网页入口；配置和密钥由新 App 自己持有。可以与旧 App 并存。

## 构建（仓库根目录）

提交中包含完整 `.xcodeproj` 与共享 scheme，可直接用 Xcode 打开。若修改 `project.yml`，仅重新生成各自的新工程：

```sh
xcodegen generate --spec clients/ios/NarrasonLocal/project.yml
xcodegen generate --spec clients/macos/NarrasonLocal/project.yml

swift build --package-path clients/apple/NarrasonEngineCore --scratch-path /tmp/narrason-local-engine-build
swift test --package-path clients/apple/NarrasonEngineCore --scratch-path /tmp/narrason-local-engine-build

xcodebuild -project clients/ios/NarrasonLocal/NarrasonLocal.xcodeproj \
  -scheme NarrasonLocal -configuration Debug -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/narrason-local-ios-build CODE_SIGNING_ALLOWED=NO build

xcodebuild -project clients/ios/NarrasonLocal/NarrasonLocal.xcodeproj \
  -scheme NarrasonLocal -configuration Debug -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath /tmp/narrason-local-ios-device-build CODE_SIGNING_ALLOWED=NO build

xcodebuild -project clients/macos/NarrasonLocal/NarrasonLocal.xcodeproj \
  -scheme NarrasonLocal -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath /tmp/narrason-local-macos-build \
  CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES build
```

Mac 可直接打开 `/tmp/narrason-local-macos-build/Build/Products/Debug/NarrasonLocal.app`，也可单独复制该产物安装。iOS 模拟器产物位于 `/tmp/narrason-local-ios-build/Build/Products/Debug-iphonesimulator/NarrasonLocal.app`。真机构建上面的 `CODE_SIGNING_ALLOWED=NO` 只验证编译；安装真机时在新工程选择自己的签名 Team 后 Run，不改 bundle，不需要共享 Keychain/iCloud entitlement。没有签名的 iOS 产物不能直接安装真机。

## 本轮契约和可验证路径

- `NarrasonEngineCore` 仅依赖 Foundation。`NarrationEngine` 接受不可变请求快照并输出请求级事件流；`NarrationBackend` 显式标识本地/旧远端。后端在请求开始前固定，无隐式远端或付费回退。
- 快照最小字段覆盖 request/library ID、语义版本、配置 revision、人物候选、模型/路由策略、一次性覆盖、credential profile/version 引用；不含任何凭据值。未指定 voice/compression/speed 保持自动。
- 事件预留 accepted / progress / script / metadata / audio / completed / error；音频约定 mono PCM Int16 little-endian 和采样率。`completed` 指生成结束，播放可继续。
- iOS 设置 → **检查本地引擎**（Mac 的播客图标与快捷键也接到同一 stub），使用内存固定 fixture，得到 `accepted → progress(preparing) → error(localEngineNotImplemented)`。这表示壳已接通，不表示讲述成功；不会输出假音频、假口播稿或完成历史。无自由输入测试台。
- `LocalEngineBackend` 使用 actor，支持按 request ID 取消、重复运行拒绝和消费方取消清理；stub 最多 3 个事件，使用有界缓冲。正式音频背压、全局公平排队还未实现。
- `LegacyRemoteBackend` 仅返回明确的未实现事件，不含 endpoint，不被两个 App 默认使用。

## 本轮未做

这是架构文 P1/P2 的最小骨架，**不是 P1/P2 完整交付**。请求结构是原型执行契约，不是 Config/v2 持久化格式。

未实现：人物分类/别名、完整口播规则/章节规划、Responses SSE、Qwen WS/TTS、单次输入/回退语义、PCM 播放、iOS 凭据安全存储、配置 v2/冲突与资源仓库、历史发布/迁移、输入提取、快捷指令/Actions/Controls/Live Activity、iOS Latest Request Wins 与真机后台。没有 provider 调用、计费或跨设备同步测试；也没有停用、删除或迁移旧 Node 服务。

设计依据：[device-local-narration-2026-10-28.md](../../docs/architecture/device-local-narration-2026-10-28.md)。

## 本轮验证（2026-10-29）

Xcode 27.1 / Swift 6.4：上述 `swift build`、`swift test`（7 项）及三种 `xcodebuild` 均通过。Mac 临时签名产物通过 `codesign --verify --deep --strict`。旧 App/Actions/Controls/TerminalCore 与基线 `9a3ecb4` 无 diff。未安装 iOS 真机；Mac 产物已启动，但 Computer Use 未获该 App 的操作许可，未完成界面点击验收。

## Mac 设置接入（2026-10-30）

- 复用 `TerminalApplicationShell`、`TerminalReaderManagementView`、`TerminalReaderEditorModel`、`TerminalHistorySettingsView`，并直接引用旧 Mac 的 `GlobalShortcut.swift`、`ReaderManagementModel.swift`（原生文件选择）、`AppLifecycle.swift`。生产 Mac 源码未修改。
- 新增 `NarrasonLocalSettings` 包作为共享人物编辑器的可注入数据源。旧客户端默认仍使用原 `TerminalReaderService`；新 Mac 只保存到自身沙箱的 `Library/Application Support/NarrasonLocal/Settings/`。
- 保留人物增删、默认顺序、ID/名称/标签、头像、语言/表现参数、声音和已生成音色选择的原逻辑。上传模板、复刻、生成试听暂时停用；本地删除仅移除副本引用，不调用云端删除。
- 历史目录选择、保留策略、快捷键录制/校验/冲突检查、草稿恢复和退出/重启保存提示已接入。全局快捷键首次默认关闭，以免占用旧 App 快捷键。生成和播放仍未实现。
- 网页独有设置整份保留服务器基线值，本轮不增加对应的 App 编辑页，不回写旧服务器。旧 Node 的生命周期操作保留在旧 App。
- 当前机器的原始无密钥备份在 `build/device-local-migration-20261030/server-config.snapshot.json` 和 `.sha256`，没有加入 Git。构建时可选地从 `clients/macos/NarrasonLocal/.local-state/server-config.snapshot.json` 打包初始配置；首次启动导入，之后不覆盖已有配置。没有该文件的干净 checkout 仍可编译，通过 App 的“导入配置…”选择无密钥 JSON 初始化。
- 可直接打开 `build/device-local-apps/Narrason Local.app`。本轮验证：Mac `xcodebuild` 通过；设置仓库 4 项测试、TerminalCore 原有 62 项测试通过；签名校验通过；新 App 进程已启动，沙箱内配置含 8 位人物，配置与原始基线一致。未完成界面点击验收。

```sh
swift test --package-path clients/apple/NarrasonLocalSettings --scratch-path /tmp/narrason-local-settings-tests
swift test --package-path clients/apple/NarrasonTerminalCore --scratch-path /tmp/narrason-local-terminal-tests
xcodebuild -project clients/macos/NarrasonLocal/NarrasonLocal.xcodeproj \
  -scheme NarrasonLocal -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath /tmp/narrason-local-macos-settings-build \
  CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES build
```

## Mac 独立设置与密钥（2026-10-30，最新）

- 设置界面只有 App 自身的配置：阿里云百炼 API Key、配置导入/导出、历史存储和全局快捷键。人物编辑继续复用原生逻辑；没有服务端/客户端切换、服务安装/卸载、访问地址、连接旧服务或打开旧网页入口。
- 按量付费与 Token Plan Key 分别保存在本 App 的系统钥匙串命名空间 `com.narrason.macos.local.alibaba`；SecureField 只接受新值，已有值不回显，配置导出不含密钥。
- 用户授权的一次性迁移只读旧运行目录的对应 Key，经内存 stdin 送入已签名新 App，保存后读回核验。迁移命令保留已有项，不覆盖；正常启动不会读取旧 `.env`，不会请求旧 Node 服务。原文件和旧服务保留不变。
- `--credential-self-test` 只使用随机账户的假密钥完成写入/读取/清理；`--import-credentials-stdin` 为显式的一次性导入入口，仅输出固定存在/成功状态，不记录密钥。不要把真实值写入命令参数、日志、仓库或构建资源。
- 当前可打开产物：`build/device-local-apps/current/Narrason Local.app`。Mac 构建及假密钥钥匙串自检通过，两份真实 Key 的独立存储存在状态已核对。设置仓库测试通过。界面未完成点击验收。
- 已独立的是配置与凭据管理；完整口播/Responses SSE/Qwen TTS/新生成 PCM 流式播放仍未接入，不能据此宣称已可独立生成或播放。网页专有设置值保留在本地副本，编辑页面仍待迁移。

## Mac 播客入口与已有历史播放（2026-10-30）

- 启动默认显示播客页。顶部 Narrason 图标明确标为“朗读剪贴板”；与朗读快捷键共用入口，一次读取剪贴板，显示空内容/处理中/引擎未实现反馈，快捷键还会唤出窗口。不会假装生成成功。
- 播放历史显示所选目录内已完成的录音。点击记录或其图标即可播放，再点暂停；底部复用共享播放器，提供继续、停止、进度和前后 15 秒。直接引用旧 Mac 的 `AudioPlayerController.swift`，不改生产源码、不访问 Node、不生成云端请求。空历史提示用户选择自己的历史文件夹，不自动搬移旧 App 资料库。
- 快捷键注册失败会关闭启用状态并显示冲突提示；关闭时仍能录制新组合键。暂停快捷键作用于当前历史录音。
- 新内容生成仍是明确失败的本地引擎骨架。当前可打开版本在 `build/device-local-apps/playback/Narrason Local.app`；构建通过不等于已完成真实快捷键/界面点击/扬声器验收。

本次验证：Mac `xcodebuild` Debug 通过，`codesign --verify --deep --strict` 通过；更新后的 App 在 8 秒超时保护下完成两项密钥存在状态检查（不读取值），已启动新版进程。快捷键实按、历史音频听感与界面点击尚需实际验收。启动状态检查已改为异步元数据查询，避免签名变化后读取密钥值阻塞主界面。

## Mac 内嵌完整讲述流水线（2026-10-30，最新实现）

Mac 不再调用离线 stub。`BundledNarrationEngine` 按请求启动 App Resources/LocalEngine 内的私有运行时，通过 stdin 传入不可变配置、输入和内存密钥，stdout 返回人物身份、口播稿、阶段与 PCM 帧。没有 HTTP listener、launchd、服务安装、旧服务目录读取或远端服务回退；子引擎与宿主共享 App 沙箱，退出/取消时终止。旧 Node 服务、生产 targets 和 `.env` 未修改。

本轮选择保留并复用已经验证的 `server/pipeline.ts` 执行逻辑，在构建时打包到 App，不包含 `server/index.ts` 或 HTTP 层。设备本地是执行位置；此实现使用随 App 携带的 Node 运行时，尚未把全部业务改写成 Swift。人物别名/标签分类、默认人物、完整规则/人格参数、Responses SSE、章节规划、连续 Qwen WS、富标签单次输入、明确配额回退逻辑来自同一流水线。Swift 原生播放器收到 PCM 立即播放，成功完成后通过共享历史写入器发布；失败/取消只清理暂存。iOS 未接入此引擎。

构建时 `scripts/prepare-local-app-engine.mjs` 使用本机依赖里的 esbuild，并复制一个自包含 macOS Node。可通过 `NARRASON_NODE_BINARY` 指定构建运行时，当前机器默认取已安装的 `.narrason/server/bin/node` 作为构建素材；分发后的 App 无此依赖。不要复制 `.env` 或运行目录到 App。新 App 仍使用 `com.narrason.macos.local`；更新签名后 macOS 可能要求重新允许读取本 App 原先保存的钥匙串条目。

当前产物：`build/device-local-apps/embedded-engine/Narrason Local.app`。使用前述 `xcodebuild` 命令即可构建包含引擎的 App。`--embedded-engine-self-test` 验证沙箱子进程与管道（假配置，无网络/密钥）；`--embedded-engine-live-test` 使用本 App 配置和钥匙串对固定短文本请求真实合成，只输出阶段与帧计数，不发布历史。真实调用可能产生少量计费。`--authorize-credentials` 仅用于显式允许系统钥匙串授权。

自动验证：别名路由/标签分类 → 口播改写 → 连续 PCM → 完成顺序的桥接测试通过；原单次输入、恢复/回退测试通过；共享核心 62 项通过。打包 App 启动沙箱子引擎自检通过。真实生成和扬声器/快捷键实按验收须单独记录，不以构建结果代替。

真实验证结果（2026-10-30）：用户在 macOS 钥匙串窗口授权后，最终分发 App 的 `--embedded-engine-live-test --authorize-credentials` 退出码 0，完成真实人物解析、口播改写与云端 TTS，收到 16 个 PCM 音频帧并收到生成完成事件。过程中未读取旧服务配置/密钥目录，未调用其 HTTP 接口。新版正常窗口已打开；扬声器听感、界面实按和真实快捷键仍须用户验收。离线相关测试共 19 + 62 项通过。

## Mac 旧版播客与播放器复用（2026-10-30，最新 UI）

- `LocalMacLibraryView` 从旧 `NarrationLibraryWindow` 迁入。归一化类型名与可用状态接口后，布局/交互源码逐字一致：继续收听、最近/收藏/稍后听、搜索/排序、人物头像与 Lucide 封面、收藏与删除确认、分栏原文/口播稿详情全部保留。
- 直接引用旧 Mac 的 `HistoryMarkdown.swift`、`LucideArtwork.swift` 以及已有离线字体与字码资源。生产源码/工程未改。
- `LocalMacNarrationPlayer` 复用原 Mac 播放器的紧凑密度、320 宽、玻璃材质、阴影和底部悬浮间距，置于共享 shell 的 player 槽，可跨播客/朗读/设置页显示。保留进度、时间、字数、人物身份、前后跳转、播放/暂停/停止与收藏。按既有 host 规则，仅播放时展示；暂停后收起。
- 按此前确认，品牌图标仍可朗读当前剪贴板；页面和播放器数据来自本地模型与包内引擎。快捷键开关不限制界面播放。生成异常通过弹窗给出，人物改动后刷新展示配置。
- 新可打开产物：`build/device-local-apps/library/Narrason Local.app`。`xcodebuild` 和严格签名检查通过；播客源码归一化对比一致。已实际点击历史播放，观察真实进度由 0:00 推进，并核对悬浮播放器、分栏详情、原文切换和暂停状态。没有执行真实删除或改动已有收藏。


## Mac 开发者页与 iCloud 运行记录（2026-10-30，当前版本）

当前可打开产物：`build/device-local-apps/developer/Narrason Local.app`。第四个“开发者”页面包含模型与引擎、口语化改造、输出与合成、运行记录。全局设置复用原 Web 的配置契约及校验；人物参数仍在人物页。保存有版本冲突检查和上一版本备份，退出/重启提示未保存草稿。不会回写旧服务。监听地址/端口仅保留为不可见兼容字段，不启用监听。实时播放固定请求 PCM；文件格式/Opus 码率供兼容文件路径保留；Mac 仍一次执行一个请求，并发/队列值保存为兼容配置。上传、复刻、试听继续后续接入。

运行记录先写 App 私有 EngineRuntime/request-log.json，结束（成功/失败/取消）后发布至用户选择的 iCloud Drive/Narrason/RunLogs。每设备一个 UUID 子目录、每请求一个不可变 JSON；读取聚合所有设备并去重。离线保留本机记录，后续刷新补发。页面每十秒刷新，也可手动刷新；含状态/模型筛选与完整指标详情。记录不含输入正文、口播全文或密钥；音频/正文仍属于独立 History 包。共享格式见 `docs/architecture/shared-run-logs-v1.md`。

已通过：Mac xcodebuild、严格签名校验；本地设置仓库五项测试；嵌入引擎两项离线桥接测试（记录、隐私、模型选择、配置校验）；`--run-log-self-test` 跨设备目录聚合、去重及不可变性自检。实际界面已打开第四页并选择现有 iCloud Drive/Narrason，重开后状态确认使用 RunLogs；修改测试草稿后退出显示保存提示，取消并恢复原值后确认无未保存草稿。未生成假历史性能数据，未触发付费请求。iCloud 实际上传和另一设备下载尚未验收；旧客户端与新 iOS 尚未增加运行记录页面/读写器。

```sh
node --test tests/local-app-engine.test.mjs
swift test --package-path clients/apple/NarrasonLocalSettings --scratch-path /tmp/narrason-local-settings-tests
xcodebuild -project clients/macos/NarrasonLocal/NarrasonLocal.xcodeproj \
  -scheme NarrasonLocal -configuration Debug -destination 'platform=macOS' \
  -derivedDataPath /tmp/narrason-local-engine-app-build CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES build
```


## Mac 规则排序与生效检查（2026-10-31）

开发者 → 口语化改造中，每条非基本规则有上移/下移按钮，基本规则固定置顶。排序和文本修改同样需点击顶部“保存”；统一文档实时按当前顺序生成。排序只改变传入顺序，不表示模型具有程序式的覆盖优先级。保存后下一次点击品牌图标/快捷键生成新口播即生效，不需重启；旧历史重播和已开始请求不重新改写。人物关闭改写时跳过这些规则。

Local 引擎现在在每个人物的请求副本里补充讲述者主显示名字，解决自动路由虽选中人物却没有将姓名明确传给改写模型的问题。别名标记可提供请求称呼。平台名与人物名明确区分；不改用户规则，不强行给所有内容加开场。是否必须自我介绍需要规则明确规定。新记录的 service.localConfiguration 包含 revision、rulesCount、ruleIDs（顺序）和 promptSha256；老记录不追补这些证据。

本轮证据：用户第 8 条已在保存的规则数组和统一提示中；保存后那次请求已取消，之前成功记录早于规则保存。使用旧分发引擎和当前配置的无网络请求检查确认第 8 条进入 developer prompt，但自动人物名字未出现；同样检查新引擎确认规则和人物名字均出现。未用模拟结果冒充真实云端改写结果，也未读取真实 Key。

验证：Swift 设置包六项测试（含排序、边界、保存重读、执行文档顺序）；两项桥接测试（别名/自动路由、真实发出提示内容、新旧规则跨请求切换、记录指纹）；Mac xcodebuild 与严格签名。当前产物路径继续为 build/device-local-apps/developer/Narrason Local.app。

实际界面验收：第 8 条上移后列表及底部可选择文本预览均变为第 7 条，移回后恢复原顺序并确认保存按钮禁用；没有改写用户规则或留下测试草稿。预览按生成文档身份重建，避免 macOS 可选择文本保留旧显示。


## 统一紧凑规则编辑（2026-10-31）

替换逐条上下移/编辑/删除按钮：规则列表顶部只有一个“编辑/完成编辑”入口。普通模式显示“规则一：内容标题”及处理文字；编辑模式同时开放全部标题和处理文字，显示每条的拖动柄、删除图标及顶部添加规则。每一条均可通过拖动柄排序，包括基本规则。完成编辑只收起控件，仍需顶部保存提交配置。原有规则文字和用户顺序不自动改写。拖动重排保留 ID 与文本，执行文档同步生成；继续使用原产物路径。

本次验证：Mac xcodebuild 与严格签名通过，设置包 6 项测试通过（任意规则跨行重排、ID/文本保留、保存重读及文档顺序）。真实界面核对只读/统一编辑切换、全部输入框、拖动柄、删除图标、标题编辑后的统一文档同步、添加与删除测试条目，并恢复无草稿状态。系统截图仅返回窗口缩略图，尚未完成真实鼠标拖动手感验收；未改动用户规则文字、顺序或配置文件。


## 编辑/保存合并及 Markdown 批量导入（2026-10-31）

开发者顶部仅保留统一主操作：只读为“编辑”；进入编辑无修改为“完成编辑”；有草稿改动为“保存”。保存成功回到只读，失败保留草稿。其他全局设置同样先编辑再修改，运行记录刷新不受影响。此页移除 JSON 导入/导出和规则区重复编辑按钮。

全文区保留可复制的执行文档，并增加“批量导入”，点击后直接编辑/粘贴全文 Markdown。保存时解析为上方同一份规则并生成提示；编辑全文时卡片只读以避免两份草稿冲突。支持原文档的基本规则/编号/处理格式、Markdown 标题、普通全文作为一条补充规则。空全文或无处理文字的空章节拒绝保存。导入只触及规则，不替换人物和其他全局配置；原始全文草稿同样受退出提示保护。

验证：Mac xcodebuild/严格签名通过，设置包 7 项测试通过。真实界面验证默认编辑、无修改完成编辑、全文改动后保存、空全文错误保护，以及全文解析保存成功回到只读。以原文追加空白作为保存验证，保存前后配置内容指纹一致，规则文字/顺序/其他设置均未改变；仅本 App 配置版本按正常保存更新。旧 App、旧服务与真实密钥未改动。


## iOS 本地执行与 Mac 单向发布配置（2026-10-31）

- iOS 保留原播客列表、详情 Markdown/口播阅读、历史播放、稍后听/收藏、悬浮播放器、Now Playing 与文本输入 App Intent。复用原音频系统桥接代码，不修改生产 iOS 源码。独立的 `Narrate with Narrason Local` 快捷指令动作接收“获取剪贴板”的文字；新旧 App 的动作并存。
- iOS 没有开发者页，没有访问地址、连接测试或打开旧网页。人物页只读；设置只负责授权同一共享目录、读取配置、本设备 Key 和历史管理。
- Mac 保存人物/开发者配置后发布至选定的共享 Narrason 根目录：`Config/local-v1/revisions/<revision>.json`（不可变）与 `Config/local-v1/HEAD.json`（schema/revision/SHA-256，最后写入）。Mac 设置也提供“发布到 iCloud”和发布结果。共享目录优先沿用运行记录授权，其次历史目录授权；两端必须选中同一个 Narrason 文件夹。
- iOS 每次新朗读、前台恢复和前台定期刷新读取共享配置，检查 revision/schema/digest 与人物约束，成功后原子更新独立缓存。缺失、损坏、下载未完成均保留上次有效版本；第一次还没有有效配置时明确阻止生成。正在运行的请求持有固定快照。Mac 可以关机，iOS 无需连接它。
- 配置不包含 Key。iOS 的两种 API Key 分别存入 `com.narrason.ios.local.alibaba` 的本设备钥匙串；不会自动读取 Mac 钥匙串或云端明文。密钥同步/存储方案调整按用户要求暂缓。
- `NativeNarrationEngine` 在 iOS 内执行别名/ID/用户标签分类、人格提示和规则派生、章节规划、Responses SSE 改写、句级提交、单条 Qwen WebSocket 连续 PCM 播放。富语言标签或单向模式只提交一次文本，保留段落并设 `enable_ssml: true`，上限 20,000 字；不生成 SSML、不转码或合并音频。首个音频帧即可播放，只有完整音频进入历史。
- 自动回退仅适用于自动计费/自动模型，明确的 `Allocated quota exceeded` 或 `AccessDenied.Unpurchased` 且尚未向播放桥交付音频时才重新执行完整管线。普通限流/网络/鉴权失败不付费回退。取消会关闭原生任务和 socket，生命周期保留 Latest Request Wins 与旧回调过滤。
- 网页直接通过阿里云 web_extractor 提取并验证工具执行；文字/PDF 文本层本地读取，扫描页和图片改用 Apple Vision 本机 OCR。iOS 完成/失败/取消的脱敏运行记录先保存在独立 outbox，再发布 `RunLogs/<deviceUUID>/<requestUUID>.json`，Mac 开发者页可以聚合读取；没有 iOS 日志编辑界面。

验证命令：前文的 iOS 模拟器/真机架构与 Mac `xcodebuild` 命令继续适用；另运行：

```sh
swift test --package-path clients/apple/NarrasonEngineCore
swift test --package-path clients/apple/NarrasonLocalSettings
```

当前验证范围：虚拟 provider 验证流式首帧、人物身份/规则提示、单次富语言提交、限定回退、取消、长文及标题流解析；临时目录验证共享发布、不可变版本、冲突、损坏与凭据拒绝。真机架构的无签名 build 不等于安装；iPhone 真正 iCloud 下载、真实阿里云音频、快捷指令后台持续生成仍需已签名真机验收。暂未为 Local 添加独立 Actions/Controls/Live Activity 扩展；旧 App 的扩展保持原样。完整 Config/v2 迁移/多写端冲突图、音色复刻/试听和自动密钥同步继续后置。


本次结果：`swift build` 成功；EngineCore 15 项、LocalSettings 9 项测试通过；iOS 模拟器、iOS 真机架构和 Mac 的 `xcodebuild` 均成功，最终模拟器构建无警告。Mac 产物严格签名校验通过，并已实际向当前 iCloud Drive / Narrason 发布 8 位人物、9 条规则的配置，版本 `C1176C1B-C637-405E-9687-600EBB9D3C9E`，HEAD 与正文 SHA-256 一致。这证明 Mac 本机发布成功，不代表 iPhone 已完成下载。

本机产物：`build/device-local-apps/developer/Narrason Local.app`（已更新、可打开）；`build/device-local-apps/ios-simulator/Narrason Local.app`；`build/device-local-apps/ios-device/Narrason Local.app`（无签名，仅真机架构编译验证）。初始 `LocalEngineBackend` 的离线探针保留供契约测试，新的实际 Mac/iOS 讲述路径均不经过它。
