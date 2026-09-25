# Narrason for iOS

Narrason for iOS 是 Mac Narrason Service 的系统能力终端，主路径是：

`Get Clipboard -> Narrate with Narrason -> NarrasonTerminalCore -> Now Playing -> PCM 即时播放`

App Intent 不读取剪贴板，也不会把 App 拉到前台。触发仍由 Shortcut/Action Button 负责；主 App 显示服务连接、与 macOS 相同的两行运行信息，以及人物/压缩/语速本次请求设置。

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

## Shortcut

创建包含两个动作的 Shortcut：

1. Get Clipboard
2. Narrate with Narrason，把剪贴板结果传给 `Text`

把 Shortcut 绑定到 iPhone Action Button。`NarrateTextIntent` 使用 `AudioPlaybackIntent`，并保持 `openAppWhenRun` 关闭。

## Shared terminal protocol

iOS 与 macOS、Obsidian 共用 `/v1/audio/speech/ws`：发送完整 Narrason speech request，`response_format` 固定为 `pcm`；收到 `accepted` 后按服务返回采样率初始化播放器，首个二进制帧到达就开始播放。`progress`、`script` 与 `completed` 使用同一事件模型。

Latest Request Wins 属于 iOS 生命周期适配层：新请求取消上一条共享核心任务，并通过本地 request UUID 忽略旧回调；它不再需要独立 `/ws` 协议。

## Verification boundary

共享 Package 测试和 Xcode Simulator build 可验证编译、协议模型与资源打包。App Shortcuts discovery、后台播放、锁屏控制、Action Button 和 Tailnet 真机访问仍需实体 iPhone 最终验收。

正式名称保留 Narrason，应用别名保留「娓娓」。使用现有「获取剪贴板 → Narrate with Narrason」快捷指令；App 不直接读取剪贴板。朗读动作在开始播放后返回，后续生成由 App 继续管理。
