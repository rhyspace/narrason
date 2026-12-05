# Narrason for iOS / iPadOS

当前工程为 `NarrasonLocal/Narrason.xcodeproj`，scheme `Narrason`；同目录 `project.yml` 是 XcodeGen 工程描述。保持 `com.narrason.ios.local` 安装身份与已有偏好。

App 使用 `NarrasonEngineCore` 的 Swift 引擎直接访问百炼，不依赖 Narrason Server 或 Mac 中转。顶层页面为播客 / 朗读 / 设置，复用共享人物编辑、资料库、阅读和播放器。入口包括不打开 App 的文本 App Intent、后台尝试读取一次剪贴板的控制中心动作、分享页朗读/稍后听。原生控制中心读取受系统粘贴授权及后台生命周期限制，不能将其等同于系统快捷指令“获取剪贴板 → 现在读”。

分享页的朗读/稍后听通过系统“打开方式”交给主 App：点击“打开 Narrason 并朗读/保存”，再在系统菜单选择 Narrason。扩展仅封装明确分享的文字或原文件，主 App 接收 `.narrasoninput` 后提取正文并执行，失败显示错误。扩展不直接运行音频任务，不依赖 SwiftUI `Button(intent:)` 将执行自动转发到主 App。开始播放前保持 App 在前台；后台持续生成与真机分享完整链路仍待验收。

iPhone Duo 的双屏全宽显示需要使用 Xcode 27.1 或更新版本构建。App 的最低系统版本仍为 iOS 18。

`NarrationManager` 负责 Latest Request Wins、平台播放和旧请求结果过滤；`NativeLocalClient` 固定起始 LibraryContext 与配置快照、执行、临时录音和完成发布。开始收到 PCM 即播放；文本 Intent 在开始播放后返回，manager 继续接收剩余流。

Mac 发布全局模型/规则配置；两端均可编辑人物和声音，保存到 `Config/readers-v1/catalog.json` 并检查人物基线。iOS 读取 `Config/local-v1` 的基础版本、叠加人物目录，缓存按 libraryID 隔离的上次可用配置；基础/人物 revision 与 libraryID 组成执行版本。API Key 存本设备钥匙串，不写共享 JSON。

分享/控制中心网页输入会使用百炼提取正文。当前 Local 文档转换使用 PDFKit 文本层和 Apple Vision 扫描/图片识别，与旧共享 Qwen 转换器尚未统一。Now Playing/后台音频已接线；稍后读已有 Live Activity 保存结果反馈。

构建使用根目录 `npm run build:ios`，离线包测试见根 README。2026-11-01 含三个扩展的 generic iOS 无签名 Debug 构建通过，不等于真机安装或后台持续生成验收。

当前已统一 Swift 引擎与 NarrasonLibraryCore，换库不导入前库资料，配置/草稿/音频缓存和日志/录音待发布均按库隔离。新录音和日志绑定起始库，旧 iOS 裸日志兼容读取。审查报告记录迁移前问题，不应作为当前实现清单。真机后台与双设备 iCloud 并发仍待验收，详见[资料库身份与迁移](../../docs/architecture/shared-library-identity-next.md)。

2026-11-02：build 3 已安装到 iPhone 17 模拟器。模拟器专用 `--library-acceptance` 创建两份沙盒测试库，验证跨库拒绝、录音/稍后听/声音/日志隔离及切回重放；不调用模型、不接触真实 iCloud。该入口不编入真机目标。

[产品 README](../../README.md) · [当前架构](../../ARCHITECTURE.md) · [Apple 共享模块](../apple/README-local-apps.md)

2026-11-03：文件图标入口注册 PDF、纯文本、Markdown 和图片，原文件经安全作用域与协调读取后默认执行现在读；保留旧 `.narrasoninput` 兼容入口。系统显示图标的具体位置由来源 App 和文件表示决定。分享/控制中心动作统一命名现在读、稍后读。底部原生 Action 扩展仍受主 App 启动限制，一次执行的替代承接方式待确认，不将直接文件打开的验证等同于底部操作验收。

2026-11-03（build 6）：用户选择共享快捷指令实现下方现在读 / 稍后读。签名安装文件及可审查工作流位于 `Shortcuts/`，由 `scripts/generate-ios-share-shortcuts.py` 生成。两条工作流接收共享输入，直接执行主 App 前台文件 Intent，不读取剪贴板、不弹确认、不使用 Open In。旧两个 Action 扩展不再嵌入 App，防止重复操作。控制中心保留独立剪贴板入口，上方 Narrason 图标保留原文件打开能力。快捷指令已加入当前 Mac 的用户资料库；iPhone 的 iCloud 同步及实际共享执行尚未确认，不能将构建/签名成功当作真机端到端验收。

2026-11-04（build 7）：按输入来源区分名称。文字/剪贴板及控制中心为现在读、稍后读；文件 App Intent 和共享快捷指令为现在读文件、稍后读文件。用户资料库的四条现有快捷指令仅重命名，执行步骤保留。macOS 控制中心源码同步改用现在读/稍后读，本次仅安装 iPhone 更新。

2026-11-04（build 8）：稍后读的剪贴板、文字和文件 App Intent 改为后台 LiveActivityIntent，不主动打开 App、不播放；新增灵动岛/锁屏保存状态，只有资料库写入成功才显示已保存，失败显示保存失败，结果短暂显示后结束。未启用实时活动时仍执行保存，系统的粘贴授权限制继续适用。现在读路径保持不变。Release 真机构建、签名通过，已安装到 RhiPhone；已核对主 App 三个保存入口及 Control 扩展的生成元数据，均为后台且不打开 App。实际快捷指令/控制中心后台触发和灵动岛显示仍待真机操作验收。

2026-11-04（build 10，故障排查）：控制中心稍后读实测返回 ClipboardNarrationError，保存事务尚未开始；只读检查可读取同一资料库的稍后读索引。不能据此认定所有后台粘贴均不可用或必须改用快捷指令；先检查系统粘贴授权，再复测原生控制中心。错误区分空剪贴板与有文字但无法读取，灵动岛展开态显示安全的具体原因；本地保留最近一次错误域、代码、描述和时间，成功后清除。已移除临时启动探针。Mac build 4 同时记录控制中心实际错误，当前待用户重现后读取；快捷指令中未知操作不等于控制中心故障原因。

2026-11-04（build 11）：控制中心稍后读在创建 Live Activity 前捕获剪贴板；支持纯文本、URL 和 UTF-8 文本表示，并在控制中心切换期间最多等待 1.1 秒重试。读不到时不再把 hasStrings=false 等同于空剪贴板；明确提示系统未能提供内容。文字参数保存 Intent 可在快捷指令中发现，作为系统 Get Clipboard 传入的替代入口。Mac build 5 增加 URL 表示支持。上述改动经过构建，原生控制中心实际复制后保存仍需复测，不能声称已绕过系统后台剪贴板限制。

2026-12-05（未提交排查）：保留现在读/稍后读的后台配置，以及现在读不等待 App `.active` 的修复。两个剪贴板 Intent 声明成功结果的系统对话及 snippet；这不是剪贴板授权，也不能保证每个系统入口都会呈现窗口。设置页增加主 App 的最近执行检查点（只保留时间、阶段或错误域/代码，不含剪贴板正文）。iPhone 17 / iOS 27.0 模拟器复现控件动作生成失败：Intent 参数序列化的 XPC 连接中断，WidgetKit 无法构造动作，SpringBoard 点击记录 `viewModel?.action is nil`，未进入 `perform()`；补临时签名后仍存在。iOS 26.5 模拟器也出现同类错误。模拟器构建和实际控件包测试通过不代表后台剪贴板朗读成功，手机上的故障原因仍需区分系统粘贴授权、安装版本与控件路由。未安装真机，也未验证小窗/播放成功。

同日补充：经用户授权只读查询实体 Duo（iPhone19,4），实际系统为 iOS 27.3（24C5049f）；用户确认 Narrason 设置中没有“从其他 App 粘贴”。不能把该选项缺失解释为拒绝授权，也不能把较旧模拟器上的动作生成失败当作这台手机的已确认根因。当前本机没有 iOS 27.3 模拟器 runtime。本次仅纠正错误提示，未安装、启动或更改真机 App。
