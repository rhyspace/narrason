# Narrason 本地 Apple Apps

本地 App 已成为唯一产品方向，原先的独立实验约束已结束。

- Mac：`clients/macos/NarrasonLocal`，内置私有讲述引擎与自包含 Node，通过 stdin/stdout 交互，不监听端口。
- iOS：`clients/ios/NarrasonLocal`，原生 Swift 引擎，直接连接百炼。
- 两端共享配置、资料库、UI 与平台组件分别位于 NarrasonLocalSettings、NarrasonTerminalCore、NarrasonLocalShared；iOS 执行引擎为 NarrasonEngineCore，Mac 执行源码为根目录 engine/。
- Mac 负责配置发布，iOS 验证版本与哈希并保留有效缓存。API Key 留在各设备钥匙串。成功完成录音才发布到共享资料库。

构建：根目录 `npm run build:mac` / `npm run build:ios`。Mac 构建时的 Node 二进制由 NARRASON_NODE_BINARY 或当前 Node 指定，必须自包含；分发后的 App 不依赖开发工具或旧 Server。

目录与 bundle ID 保留 Local 身份，以避免 Git 合并隐式覆盖旧安装。代码清理不会停止现有服务、卸载 App 或迁移活跃资料。旧工程可通过回退分支和 Git 历史恢复。

详见根目录 README.md、ARCHITECTURE.md 与 docs/architecture/local-cutover-audit-2026-10-31.md。
