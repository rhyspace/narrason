# NarrasonTerminalCore

`NarrasonTerminalCore` 是所有播放终端的共享契约层。终端只保留触发方式、平台播放桥接和平台专属操作；以下内容必须从这里取得，不能在各端另建一套常量：

- `/v1/audio/speech/ws` 连续 PCM 调用协议与终端 ID；
- PCM Int16 little-endian、单声道、服务端采样率、奇数字节拼接和完整流归档规则；
- 人物配置快照、进度、口播稿、文本统计与耗时模型；
- 文字/语音两行运行信息的计算规则；
- 人物、压缩和语速请求设置的选项与显示文字。

共享请求默认值也在 `terminal-contract.json`：优先选服务配置中显示名为“李易”的人物，压缩率为 `0.6`，语速为 `1.1`。找不到“李易”时才回退到服务的当前人物。平台只可暂存单次请求覆盖，不能保存自己的默认人物、压缩率或语速。

修改 `terminal-contract.json` 后运行 `npm run generate:terminal-core`。生成器会同时更新 Swift 与 TypeScript 常量，macOS、iOS 和 Obsidian 的构建也会先执行生成器，避免某个终端漏改。

## 平台适配层

- macOS：剪贴板触发、菜单栏生命周期、网页配置/重启/退出。
- iOS：App Intent、Latest Request Wins、Live Activity、后台音频。
- Obsidian：笔记标题栏点击、右键/长按、Web Audio。

平台层不得改变共享请求语义：完整输入交给 Narrason pipeline，收到首个 PCM 二进制帧立即播放，`completed` 只表示输入结束，已排队的 PCM 仍需播放完。

## Local history

Completed generations save one package per UUID: `record.json` (title, generated script, ISO-8601 UTC creation time, sample rate, request choices and character counts), `script.txt`, and `audio.pcm` (unchanged mono Int16 little-endian provider bytes). Folder names use lowercase UUIDs. Original input is not stored. Apple writes incoming PCM to a hidden staging directory, then publishes the complete package; Obsidian commits metadata after audio and script writes. Failed/cancelled streams never publish history.

Apple clients use their Application Support `Narrason/History` directory (inside the iOS sandbox on iOS). Obsidian uses `<vault config directory>/plugins/narrason/history`. These are separate libraries; no cross-client sync is implemented. Vault-level sync may carry Obsidian's files if configured to include its plugin directory, but that is not native-app sharing.

macOS: open the history dropdown in the menu popover. iOS: select an entry in the app's history section. Obsidian: use the history ribbon or `历史记录：播放已保存的讲述` command. Replay reads local audio and restores the generated script/character metadata without any synthesis or configuration request. Initial generation remains PCM streaming. History retention is currently unlimited; there is no automatic eviction or deletion UI. Older in-memory recordings cannot be recovered after a client exits.

Checks: `node --test tests/terminal-history.test.mjs` from the repository root; `swift test --package-path clients/apple/NarrasonTerminalCore` for disk persistence and cancellation tests.

Resolved playback identity arrives in a `metadata` event containing `persona`,
`effective_compression`, and `effective_speed`, immediately after classification
and before binary PCM. Title metadata is independent and must not reset that
identity. Before resolution, Apple players and Now Playing use the Narrason App
mark; afterward they resolve the narrator avatar by stable persona ID. The
`completed` event retains the same fields for history and older clients.
