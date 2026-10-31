# Narrason

Narrason 由 Mac 和 iOS App 各自编排讲述，直接连接阿里云百炼；日常使用不需要常驻 Narrason Server。本地 App 是唯一产品主线。

完整链路：原文 → 人物路由 → 一次整合口语化改写 → Qwen TTS → 连续 PCM 播放。首次生成保持流式；只有成功完成的录音才进入历史。

## Apple App

- Mac 工程：`clients/macos/NarrasonLocal/NarrasonLocal.xcodeproj`，scheme `NarrasonLocal`。原生资料库、人物管理、设置、开发者配置，以及简化菜单栏播放器。
- iOS 工程：`clients/ios/NarrasonLocal/NarrasonLocal.xcodeproj`，scheme `NarrasonLocal`。资料库、阅读、播放器、分享入口、文本快捷指令和控制中心。
- 项目目录、bundle ID 暂保留 Local 身份，避免在代码合并时隐式覆盖已安装版本；Git 合并不等于资料迁移或安装切换。

Mac 独占共享配置编辑权。人物、全局规则、模型与声音设置以当前 Local 配置为准；iOS 验证并缓存 iCloud 发布的版本，每次新讲述固定配置快照。

模板上传是将录音保存到用户选定的共享 Narrason 目录；复刻由 App 直接调用百炼，Flash/Plus Voice ID 分别保存。模板与成品都可试听。API Key 留在设备钥匙串，不写入共享 JSON、日志或安装包。

## 共享资料

共享目录包含 `Config/local-v1`、`Avatars`、`History`、`Favorites` 和 `RunLogs`。配置使用不可变版本和 HEAD 最后发布；录音以 `record.json` 为完成标记。同 UUID 不同内容会中止导入；原始来源不被删除。iCloud 不可用不应清空最后可用配置。

## 开发验证

```sh
npm run check:local
npm run test:local
swift test --package-path clients/apple/NarrasonEngineCore
swift test --package-path clients/apple/NarrasonLocalSettings
swift test --package-path clients/apple/NarrasonTerminalCore
```

Mac 将 `engine/` 与自包含 Node runtime 打包进 App，通过请求级 stdin/stdout 子进程运行，不开启监听器，不注册系统服务，也不读取旧服务运行目录或 `.env`。构建时可通过 `NARRASON_NODE_BINARY` 指定自包含 Node 二进制。

## 退役与切换状态

Obsidian 旧客户端已移出源码，不属于本轮产品范围。旧服务监听器、安装器、服务型 Mac/iOS 工程已移除；仍复用的播放器、阅读和系统动作组件已迁入 `clients/apple/NarrasonLocalShared`。旧实现可从 `backup/pre-local-mainline-20261031` 或既有 Git 历史恢复。

`npm run build` 构建 App 引擎并检查保留的 Sites 静态原型；`npm test` 验证独立引擎、资料保护和静态打包。Mac/iOS App 分别使用 `npm run build:mac` / `npm run build:ios`，需要 Xcode 和适用的签名设置。构建不会安装 App、启动服务或迁移资料。

`src/` 与 Sites 必需文件作为独立兼容原型保留；`npm run dev` 仅预览该原型，不运行 Narrason API。

[切换核查与剩余限制](docs/architecture/local-cutover-audit-2026-10-31.md) · [当前架构](ARCHITECTURE.md) · [旧服务说明](docs/legacy/service-readme.md)
