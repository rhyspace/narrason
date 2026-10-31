# 本地 App 主线切换核查（2026-10-31）

## 产品与代码边界

用户已明确要求成熟的本地 Apple App 成为唯一产品主线，清理原 Server 路线并在 GitHub 合并到 main。旧服务设计不再约束本地产品；安装身份与活跃资料迁移独立处理，代码合并不会自动执行这两项操作。

- Mac/iOS 唯一工程分别为 `clients/macos/NarrasonLocal`、`clients/ios/NarrasonLocal`，scheme 均为 NarrasonLocal。
- Mac 使用 `engine/` 的独立流水线，通过 App 私有 Node 子进程/stdin/stdout 讲述；iOS 使用 NarrasonEngineCore 直接访问百炼。没有旧 Server 运行依赖。
- 已删除 `server/` 的 HTTP/WS 入口及兼容转出口、launchd 安装/打包脚本、旧服务型 Apple 工程和 Obsidian 客户端。仍复用的阅读、播放器、快捷键、系统动作与图标迁至 NarrasonLocalShared，并重新生成两端 Xcode 工程。
- 从 Git 索引移除 6,064 个构建/缓存文件；构建目录及离线备份通过忽略规则保留在本地，不再进入新提交。
- App 源码和测试直接引用独立 engine，保留人物路由、SSE 改写、单条连续 Qwen 音频、限定配额回退、取消与声音试听回归。旧 HTTP 路由/服务安装测试随对应实现退役，可从旧 Git 历史恢复。
- `src/`、worker、Sites handoff 必需文件仍作为独立兼容原型保留；不提供本地服务 API。默认 build/check/test 验证 App 引擎，build 同时验证静态兼容原型，原生工程使用 build:mac/build:ios。
- Mac 构建时 Node 来自显式 NARRASON_NODE_BINARY 或当前 Node，且拒绝依赖 Homebrew 等外部动态库的二进制。本轮使用复制到忽略目录 build/runtime 的已核验自包含二进制；App 分发包内携带 runtime。

本地 App 的人物/全局规则继续权威；API Key 保留各设备钥匙串，未将密钥写入共享 JSON。Mac 配置发布、iOS 缓存、声音模板上传、直连百炼复刻/试听、控制中心和分享入口随分支一起保留。

## 验证

- npm run check、npm test、npm run test:sites 通过：JavaScript 56 项通过，2 项需指定 App 包的验收测试默认跳过；Python 离线迁移保护 3 项通过。
- NarrasonEngineCore 17 项、NarrasonLocalSettings 10 项、NarrasonTerminalCore 63 项通过。
- 修复资料库哈希比较的路径规范化问题：对枚举出的文件和包根同时规范化，避免 /private/tmp 与 /tmp 的路径差异被误判为 UUID 内容冲突。原重复导入/换目录回归测试和真实冲突保护测试均通过。
- Mac Debug 与 iOS 真机架构的 Xcode 完整无签名构建通过，包含各自控制中心和 iOS 分享扩展。此结果不等于真机安装、正式签名分发或真实计费复刻验收。

## 回退与数据

- Git 完整备份 `build/local-cutover-20261031/before-cutover.bundle` 已 verify；包含旧 main、原 App 分支与完整历史。原工作树补丁及未跟踪源码副本仍在同目录。
- `backup/pre-local-mainline-20261031` 指向切换前本地 main（9a3ecb41）；此次通过普通 PR 合并保留原有提交历史，不强推改写 main。
- 既有离线暂存清单仍为 staged-not-activated：239 条完整录音，3 条收藏，0 条稍后听，0 个不完整包；本轮未改写活跃 iCloud 资料。
- 代码清理不会卸载、停止或重启已安装的旧服务/App；也不会更改 bundle ID、钥匙串身份或用户文件夹授权。旧实现可以从回退分支/Git 历史恢复。

GitHub 合并的最终 PR 与提交以仓库实时记录为准。后续正式安装切换、iPhone 实际 iCloud 下载、快捷指令后台运行和活跃资料激活应按各自证据验收，不与 Git 合并混称为完成。
