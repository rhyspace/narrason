# Narrason for iOS

Narrason for iOS 是 Mac Narrason Service 的系统能力终端，主路径是：

`Get Clipboard -> Narrate with Narrason -> NarrasonTerminalCore -> Now Playing -> PCM 即时播放`

原有文本 App Intent 不读取剪贴板，也不会把 App 拉到前台，继续由 Shortcut/Action Button 传入文字。新增的控制中心「朗读剪贴板」是独立入口：点击后打开 App，读取剪贴板并启动同一朗读流程。2.0 的主 App 与 Mac 保持同样的顶部「播客库 / 朗读者 / 设置项」框架，没有底部主导航。

`NarrasonTerminalCore` 的 `TerminalApplicationShell` 共用顶部切换、页面保留和浮动播放器位置；`TerminalReaderManagementView` 与 `TerminalReaderEditorModel` 共用人物信息、标签、排序、表达参数、模板、Flash/Plus 复刻、试听及保存逻辑。iPhone 使用原生列表进入编辑器，Mac 使用分栏；`IOSReaderManagementView` 只适配文件选择权限与头像解码。库搜索、排序和继续收听使用 `TerminalLibraryBrowsing`，列表/播放器沿用 `TerminalHistoryRow` / `TerminalNarrationPlayer`。页面切换保留草稿与播放，不创建第二个讲述播放器。

设置项只保留服务地址、连接测试、前往服务网页、历史文件夹与版本。人物编辑在原生「朗读者」页完成。Mac 专属服务安装与快捷键继续留在 Mac 适配层。

iPhone 和 iPad 每次首次打开或从后台回到前台时，自动执行一次健康检查并刷新服务配置，更新顶部连接状态。自动测试失败只更新状态，不弹窗；手动「测试连接」保留错误反馈。自动与手动测试共用进行中状态，避免重复请求。

## Project

打开 `Narrason.xcodeproj`。项目由 `project.yml` 通过 XcodeGen 生成，并依赖本地 Swift Package `../apple/NarrasonTerminalCore`。

- App bundle：`com.narrason.ios`
- Minimum deployment：iOS 18
- Default service：`https://rhimac.tail073650.ts.net:17831`
- Background mode：Audio, AirPlay, and Picture in Picture

App 使用自动签名并选择本地 Apple Developer Team。

## iCloud signing switch

完整的 iCloud 配置保留在 `Narrason/Narrason.entitlements`，但当前个人开发团队不支持 iCloud。现在 Debug 和 Release 都通过 `NARRASON_ICLOUD_ENTITLEMENTS_FILE` 使用空的 `Narrason/Narrason.Local.entitlements`，所以可以先安装到个人 iPhone。

注册付费 Apple Developer Team 并启用 `iCloud.com.caoyunyu.narrason` 后，把该开关改为 `Narrason/Narrason.entitlements`，再重新编译即可恢复 iCloud 签名能力。

免费个人签名默认使用 iCloud Drive 中的 `Narrason` 文件夹。首次在 iOS「设置 → 历史存储」和 Mac「客户端 → 历史存储」授权时，选择同一个 `iCloud Drive/Narrason` 文件夹；系统选择器会从其附近打开。若旧版已授权 iCloud Drive 根目录，新版会自动改用其 `Narrason` 子目录并迁移旧历史。所有 Apple 终端共用所选目录下的 `History`，不按 iPhone/Mac 拆分，以便两端浏览同一历史库。选择或切换目录时先复制旧位置及本机回退目录里的完整记录，原件保留。文件夹授权失效时需重新选择，应用不会暗中写入另一个本地库。此路径仍需在实体 iPhone 与 Mac 上验证跨设备同步。

## Shortcut

创建包含两个动作的 Shortcut：

1. Get Clipboard
2. Narrate with Narrason，把剪贴板结果传给 `Text`

把 Shortcut 绑定到 iPhone Action Button。`NarrateTextIntent` 使用 `AudioPlaybackIntent`，并保持 `openAppWhenRun` 关闭。

## Control Center（iPhone / iPad，iOS / iPadOS 18+）

更新 App 并打开一次后，在控制中心的「添加控制」中搜索 Narrason，添加「朗读剪贴板」。复制文字后点击该按钮，App 会打开并立即朗读；系统首次请求粘贴权限时需要允许。设备锁定时需要先解锁。

`NarrasonControls` 是随 App 嵌入的 WidgetKit 控制扩展，使用 `ControlWidgetButton` 调用 `NarrateClipboardIntent`。该动作在主 App 中运行，只在显式点击时读取一次剪贴板，不监听、不另建剪贴板缓存。它复用 `NarrationManager.start(text:)`，保留自动人格、PCM 即时播放、新请求替换旧请求以及完成后存入播客库。没有文字或粘贴未获授权时给出错误，不影响当前播放。

原有「获取剪贴板 → Narrate with Narrason」流程继续支持不打开 App 的后台朗读。控制中心发现、冷启动、跨 App 粘贴权限及锁屏行为仍需 iPhone/iPad 真机验证。

## Shared terminal protocol

iOS 与 macOS、Obsidian 共用 `/v1/audio/speech/ws`：发送完整 Narrason speech request，`response_format` 固定为 `pcm`；收到 `accepted` 后按服务返回采样率初始化播放器，首个二进制帧到达就开始播放。`progress`、`script` 与 `completed` 使用同一事件模型。

Latest Request Wins 属于 iOS 生命周期适配层：新请求取消上一条共享核心任务，并通过本地 request UUID 忽略旧回调；它不再需要独立 `/ws` 协议。

## Verification boundary

共享 Package 测试和 Xcode Simulator build 可验证编译、协议模型与资源打包。App Shortcuts discovery、后台播放、锁屏控制、Action Button 和 Tailnet 真机访问仍需实体 iPhone 最终验收。

正式名称保留 Narrason，应用别名保留「娓娓」。原有「获取剪贴板 → Narrate with Narrason」快捷指令保持不变；控制中心使用独立的前台剪贴板动作。两个朗读动作均在开始播放后返回，后续生成由 App 继续管理。
