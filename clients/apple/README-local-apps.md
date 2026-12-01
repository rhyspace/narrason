# Narrason Apple Apps

当前唯一产品主线为设备独立编排的 Narrason：Mac/iOS 直接连接百炼，共享授权 Narrason 文件夹，不需要常驻服务或 Mac 中转。

| 工程 | 运行实现 |
| --- | --- |
| `clients/macos/NarrasonLocal/Narrason.xcodeproj` | scheme `Narrason`；AppKit/SwiftUI + 共享 Swift 引擎 |
| `clients/ios/NarrasonLocal/Narrason.xcodeproj` | scheme `Narrason`；SwiftUI + 原生 Swift 引擎 |

两个 `.xcodeproj` 由同目录 `project.yml` 经 XcodeGen 维护。Local 目录、bundle ID、Keychain namespace 和偏好标识保留，避免无迁移改名丢失安装数据。

共享边界：

- `NarrasonLibraryCore`：稳定 libraryID、单一选择、访问事务、盘点与迁移对账；不包含账户登录。
- `NarrasonTerminalCore`：人物编辑草稿、SwiftUI、播放器界面、PCM 模型、历史/收藏/稍后听、保留策略。
- `NarrasonLocalSettings`：Mac 全局配置保存/发布、双端人物保存、模板、复刻和删除账本。
- `NarrasonEngineCore`：两端共用的 Swift 执行引擎、试听与诊断；旧 TS 仅作行为参考。
- `NarrasonLocalShared`：工程直接编译的平台播放、阅读、快捷键和扩展接收源码，以及品牌/Lucide 资源。

Mac/iOS 都可编辑人物、头像、模板、克隆和试听；模型和口语化规则由 Mac 编辑。全局基础配置在 `Config/local-v1`，人物覆盖在 `Config/readers-v1`，保存检查人物基线并保留修订回执。云端音色删除使用持久待办与 tombstone，保留仍被人物/复刻版本引用的 ID；失败可重试。模板和历史不随人物删除自动清理。

API Key 保存在设备钥匙串。Mac 常规安装使用固定 Apple Development 签名；密钥授权成功后只在进程中缓存。更新旧临时签名安装后，访问已有条目可能再次触发系统授权。

构建入口：根目录 `npm run build:mac` / `npm run build:ios`。Mac/iOS 原生构建均不需要 Node；旧 TS 仅作回归参考，发布包不携带 JS runtime。新库需显式导入配置；旧本地配置只在显式采用原库时引导，正常启动不会向新库注入打包 baseline。

2026-11-01：共享三包测试 34 / 14 / 63 项通过，两端含扩展无签名构建通过。实际后台/锁屏、计费、双设备 iCloud 并发及安装切换需要另外验收。共享根与组合执行版本现已由 LibraryCore 统一；缓存和 outbox 按库隔离，日志兼容旧裸记录；人物改名仍待整合，不能只根据构建成功判断两端行为一致。

参见[产品 README](../../README.md)、[当前架构](../../ARCHITECTURE.md)、[审查与优化讨论](../../docs/architecture/app-audit-2026-11-01.md)、[安装验收记录](../../docs/architecture/swift-core-acceptance-2026-11-02.md)。Mac 已更新安装，iOS 仅安装到模拟器；Obsidian 保持现状，资料库身份实施与活跃库迁移见[资料库说明](../../docs/architecture/shared-library-identity-next.md)。
