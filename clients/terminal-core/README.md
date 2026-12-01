# Narrason 共享契约与 Apple 核心

本目录 `clients/terminal-core` 保存 JSON 契约与 TypeScript 辅助代码；Swift 实现位于 `clients/apple/NarrasonTerminalCore`。两者名称相近但不是同一个构建目标。

## 当前职责

- 统一人物/压缩/速度的请求选项及显示格式；三个请求选项初始均为“自动”。缺省时由最终人物提供压缩率和速度，平台可暂存单次覆盖。
- PCM Int16 little-endian 单声道模型、字节对齐、已接收音频归档及 WAV 包装。
- 输入/口播字数、时间、已解析人物身份与头像等共享展示模型。
- Apple 共享 SwiftUI 壳、人物编辑草稿与服务协议、资料库浏览、播放器、历史/收藏/稍后听和保留策略。

`terminal-contract.json` 仍有旧 `defaultRequest` 数值李易 / 0.6 / 1.1，作为兼容 fallback；不能把它描述为当前 UI 的默认请求选择。旧 `/v1/audio/speech/ws`、`/api/config`、health 和终端 ID 也仍保留在契约中，**Apple 本地 App 已不通过这些远端入口生成讲述**。

修改 JSON 后运行 `npm run generate:terminal-core`，生成 Swift 与 TypeScript 常量。生成器不会更新 Obsidian；本轮不修改 Obsidian。当前常量同时混合本地产品与旧远端语义，后续需明确拆分。

## 平台与执行边界

Mac/iOS 共同调用 NarrasonEngineCore；TerminalCore 提供数据与界面。平台适配保留剪贴板、快捷键、文件选择、AVAudio 播放、App Intent/分享/控制中心与生命周期。

共享包仍含 `NarrasonTerminalClient`、`TerminalReaderService` 和 `TerminalConfigurationTransport` 等旧服务适配代码。本地人物编辑通过注入 `SharedVoiceService` 接入文件存储。URL 识别和缓存键等仍引用旧类型，不能整包删除；详见[审查](../../docs/architecture/app-audit-2026-11-01.md)。

## 完成资料

用户授权 Narrason 根下的 `History/YYYY-MM-DD_HH-mm-ss_UUID/` 与 `Favorites/` 保存完整录音包：

- `audio.pcm`：原始连续单声道 Int16 LE 音频。
- `script.txt`：口播稿。
- `original.txt`：原文；较旧记录可能没有。
- `record.json`：UUID、标题、时间、采样率/时长、人物、实际压缩率/速度、统计、来源和 schema。

UUID 是身份，目录日期使用 Asia/Shanghai。先本地暂存，再发布音频和正文，最后发布 record.json；失败/取消不会提交成功记录。历史回放不再次调用模型。旧 UUID/v1 布局仍由共享包兼容。

收藏移动完整包，不重写音频/正文；收藏排除自动保留策略。稍后听原文保存在 `History/.listen-later.json`，播放不会删除待听项。保留策略支持条数、时间、十进制 GB，默认全部保留，保存限制前需要确认；Mac 的持续策略执行与当前录音保护仍需修复。

元数据/文字和部分音频可以缓存以支持离线重开；共享目录冲突检查和缓存不能混称为跨设备强一致性。共享目录身份与完整快照版本已由 NarrasonLibraryCore 统一；缓存/草稿/待发布按 libraryID 隔离。人物改名及真实 iCloud 并发仍待整合，见[资料库说明](../../docs/architecture/shared-library-identity-next.md)。

检查：`swift test --package-path clients/apple/NarrasonTerminalCore`。2026-11-02 为 66 项通过（LibraryCore 另有 10 项）。测试通过不代表实际 iCloud 双端冲突、系统播放器回调或真机后台已验收。

[产品 README](../../README.md) · [当前架构](../../ARCHITECTURE.md)
