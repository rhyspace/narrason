# Narrason for iOS

当前唯一 iOS 工程是 `NarrasonLocal/NarrasonLocal.xcodeproj`，scheme `NarrasonLocal`。

App 直接调用百炼，无需 Narrason Server 或 Mac 中转。保留资料库、阅读、流式播放器、文本 App Intent、分享动作与控制中心。Mac 是共享配置唯一写入者；iOS 读取并验证 iCloud 配置，API Key 存本机钥匙串。

使用 `npm run build:ios` 构建；项目由同目录 `project.yml` 经 XcodeGen 生成。平台复用资源位于 `../apple/NarrasonLocalShared`。旧服务客户端源码可从 Git 历史恢复。

iPhone Duo 的双屏全宽显示需要使用 Xcode 27.1 或更新版本构建。App 的最低系统版本仍为 iOS 18。

详见仓库 [README](../../README.md) 和 [架构](../../ARCHITECTURE.md)。
