# Narrason Local · 首轮骨架

两套独立 App 默认注入 `LocalEngineBackend`，无需 Node、服务地址、API Key 或共享库授权。这里的“本地”是设备端编排；未来 LLM/TTS 仍使用云端模型。

| 项目 | 独立工程 / scheme | Bundle ID |
| --- | --- | --- |
| iOS 18+ / iPadOS 18+ | `clients/ios/NarrasonLocal/NarrasonLocal.xcodeproj` / `NarrasonLocal` | `com.narrason.ios.local` |
| macOS 14+ | `clients/macos/NarrasonLocal/NarrasonLocal.xcodeproj` / `NarrasonLocal` | `com.narrason.macos.local` |

两端显示名均为 **Narrason Local**，产物名 `NarrasonLocal.app`。Mac 本轮是普通窗口 App。旧 `clients/ios/Narrason`、Mac `NarrasonMenuBar` 及其 Actions/Controls、工程和默认产物保持原样；新 App 不管理旧服务，不读写旧配置、Keychain、剪贴板或共享历史。可以与旧 App 并存。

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
- 设置 → **检查本地引擎**，使用内存固定 fixture，得到 `accepted → progress(preparing) → error(localEngineNotImplemented)`。这表示壳已接通，不表示讲述成功；不会输出假音频、假口播稿或完成历史。无自由输入测试台。
- `LocalEngineBackend` 使用 actor，支持按 request ID 取消、重复运行拒绝和消费方取消清理；stub 最多 3 个事件，使用有界缓冲。正式音频背压、全局公平排队还未实现。
- `LegacyRemoteBackend` 仅返回明确的未实现事件，不含 endpoint，不被两个 App 默认使用。

## 本轮未做

这是架构文 P1/P2 的最小骨架，**不是 P1/P2 完整交付**。请求结构是原型执行契约，不是 Config/v2 持久化格式。

未实现：人物分类/别名、完整口播规则/章节规划、Responses SSE、Qwen WS/TTS、单次输入/回退语义、PCM 播放、凭据安全存储、配置 v2/冲突与资源仓库、历史发布/迁移、输入提取、快捷指令/Actions/Controls/Live Activity、iOS Latest Request Wins 与真机后台。没有 provider 调用、计费或跨设备同步测试；也没有停用、删除或迁移旧 Node 服务。

设计依据：[device-local-narration-2026-10-28.md](../../docs/architecture/device-local-narration-2026-10-28.md)。

## 本轮验证（2026-10-29）

Xcode 27.1 / Swift 6.4：上述 `swift build`、`swift test`（7 项）及三种 `xcodebuild` 均通过。Mac 临时签名产物通过 `codesign --verify --deep --strict`。旧 App/Actions/Controls/TerminalCore 与基线 `9a3ecb4` 无 diff。未安装 iOS 真机；Mac 产物已启动，但 Computer Use 未获该 App 的操作许可，未完成界面点击验收。
