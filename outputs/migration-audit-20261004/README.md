# Narrason 项目目录迁移检查

后续已实施独立服务安装方案，当前状态请以 [独立服务迁移记录](../independent-server-20261004/README.md) 为准。下文保留切换前检查结果；`prepared/` 的源码路径修正件已被替代。

检查日期：2026-10-04，Asia/Shanghai。

新主目录：`/Users/caoyunyu/源码/Narrason`

原目录：`/Users/caoyunyu/Library/Mobile Documents/iCloud~md~obsidian/Documents/Racio/Code/Narrason`

结论：复制完整，新目录可独立构建和运行；正式运行环境尚未切换，当前不能删除原目录。

## 删除前必须处理的依赖

1. `~/Library/LaunchAgents/com.openai.rarrason.prototype.plist` 的 `ProgramArguments` 和 `WorkingDirectory` 仍指向原目录。`launchctl print` 和进程工作目录均确认 PID 38476 正在原目录运行服务。直接删除会使后续静态资源读取、配置保存及服务再次启动失败。需要替换注册文件并重新加载服务；单独编辑磁盘上的 plist 不会改变已加载进程。
2. `/Applications/Narrason.app/Contents/Info.plist` 的 `NarrasonServiceRoot` 和 `NarrasonServerPayload` 仍指向原目录。删除原目录将破坏服务安装包定位和旧版服务根目录回退。需要更新 App 路径元数据、重新签名，并在保留未保存草稿后重新启动 App。

已在 `prepared/` 中备好修正路径的启动 plist 和 Mac App。Mac App 复制自当前已安装 App，只修改以上两个元数据值；可执行文件和资源保持原版本，重新使用与原 App 相同的 ad-hoc 签名方式签名，严格签名检查通过。启动 plist 格式校验通过。这些准备件尚未安装，正式服务和 App 均继续运行原版本。

切换顺序：确认没有正在生成的请求与未保存草稿；停止旧服务；再次核对/同步旧目录中的 `.env` 和 `.narrason` 最新状态；安装修正 plist 并重新加载；确认工作目录为新目录、健康接口和配置恢复；替换并重新打开修正 App；核对正常使用后再删除原源码目录。不要在旧服务仍运行时仅凭早先的复制一致性删除目录，它仍可能继续写入原目录。

## 文件与 Git

- 在构建验证前逐文件 SHA-256 校验原目录全部 31,235 个普通文件/符号链接，包含隐藏配置、Git、依赖、录音素材、未提交源码和构建备份。新目录没有缺失文件，公共文件内容与 POSIX 权限一致。新目录多一条本聊天产生的 Codex Git 引用。详见 `comparison.json`。
- 未发现损坏链接或指回原目录的符号链接；`.git` 和 `node_modules` 均为真实目录，没有旧目录 alternates/worktree 依赖。
- 两边 HEAD 均为 `3868ab3fe432a77867ad7fb19f96f32815e82041`，Git remote/config 一致。大量既有未提交修改已完整复制。
- 两边均包含 `.git/objects/cc/b2e338ecbcce6cc1fc4ea3ced8420b8e3ca36a 2`，完整 `git fsck` 因不符合命名规则的副本文件报告错误。解压并计算 Git 对象 SHA-1 后，内容有效，真实对象 ID 为 `ccb2e338ecbcce6cc1fc4ea3ced8420b8e3ca36a`；这是已有副本文件异常，并非迁移丢失。`git fsck --connectivity-only --no-dangling` 通过，现有提交的连接关系正常。可单独归档该副本后修复命名；本次未修改 Git 对象。
- 验证结束时再次核对 `.env`、`.narrason/config.json`、`.narrason/request-log.json`、`.narrason/voice-deletions.json`，两边仍一致。构建与审计产物已使新目录的生成文件增加/更新，这是本次验证的正常结果。

## 代码、资源及客户端

- 服务源码使用运行时根目录；打包脚本根据自身位置获取仓库根目录，无旧源码目录硬编码。Mac Swift Package 和 iOS Xcode 工程使用相对路径引用共享核心；Obsidian 构建引用也使用相对路径。
- `.env` 的 `NARRASON_PERSONA_ASSETS_DIR` 指向独立 iCloud 数据目录 `~/Library/Mobile Documents/com~apple~CloudDocs/Narrason/Avatars`。这不是旧源码目录，无需修改。配置中 12 条资源引用全部存在。
- Mac 持久化的播客库文件夹 bookmark 解析到 `~/Library/Mobile Documents/com~apple~CloudDocs/Narrason`，未过期。该数据目录目前含 123 个 History 包、1 个 Favorites 包。删除旧源码目录不会删除这一独立库。
- Obsidian 已安装插件位于 Racio 的 `.obsidian/plugins/narrason`，是独立目录；未发现插件文件符号链接到旧源码目录。终端服务地址是网络地址，不依赖源码位置。
- Tailscale Serve 为 HTTPS 代理到 `http://127.0.0.1:17831`，没有源码目录依赖；正式服务确认只监听 `127.0.0.1:17831`。目录迁移无需改 Serve 地址或终端地址。

## 次要残留

- `dist/Narrason.app` 以及 `dist/Narrason 2.app`、`Narrason 3.app`、`Narrason 4.app` 仍带原目录路径。以后在新目录正常重新打包会生成新路径；旧副本和 `build/`、`outputs/` 中的历史 App 不应作为已完成迁移的安装包使用。
- Swift `.build`、Xcode 构建数据库和历史日志含旧绝对路径。使用全新临时构建目录验证已通过，说明源码依赖正常。可重建对应缓存；不要批量删除 `build/`、`outputs/`，其中还有历史素材/迁移备份。
- `Avatars/**` 中 15 个历史录音/来源验证 JSON 保留旧路径，部分路径在先前的资产重排后已过期。这些是来源与测试记录，应用运行不读取它们。需要重放旧处理流程时再按实际素材位置修订，直接用新目录替换旧目录不能修复已变化的内部子目录。
- 两个定时任务 `narrason-ios-mac`、`narrason-ui` 的提示词含旧目录；当前均为 `PAUSED`，不影响运行。再次启用前应更新路径。
- Codex 项目主路径已确认是新目录，项目的附加 `rootPaths` 仍保留旧目录。删除前从项目附加目录移除旧路径，避免后续上下文引用它。新目录已是 trusted；旧目录的历史 trust 项不影响程序运行。
- `vite.config.mjs:12` 的开发服务器默认 host 是 `0.0.0.0`，与 AGENTS.md 的 localhost 约束不一致。这是已有开发配置问题，正式应用 listener 正常。应将开发默认值改为 `127.0.0.1`。

## 验证证据

| 检查 | 结果 |
| --- | --- |
| `npm run check` | 通过 |
| `npm run build` | 通过；Sites 所需三项构建产物均生成 |
| `npm test` | 43/43 通过 |
| `npm run test:sites` | 4/4 通过 |
| `node --test tests/terminal-history.test.mjs` | 2/2 通过 |
| Obsidian `npm run build` | 通过 |
| 共享 Apple 核心，全新 scratch 构建及测试 | 49/49 通过 |
| Mac 客户端，全新 scratch 构建及测试 | 11/11 通过 |
| iOS Simulator，全新 DerivedData 构建 | BUILD SUCCEEDED |
| 新目录构建产物隔离运行 | `127.0.0.1:17832` 健康、configured=true、六位朗读者 |
| 新旧运行配置版本比较 | 同为 `85b0d3424b8dadcde04b17c7ca21f45511acaa1eea065f129490e69648be99d3` |
| 浏览器检查 | 已打开新构建，模型页及人格页正常，头像和本地母本可加载，无浏览器 warn/error |
| 准备的 App / plist | codesign 严格校验及 plutil 校验通过 |

初次 Node/Swift/Xcode 验证遇到沙盒的 localhost 监听、系统模块缓存和模拟器服务访问限制；以正常本机权限重跑后全部通过。没有发起付费模型合成、真实语音复刻、物理设备或跨设备同步验收。隔离服务使用临时复制的配置、密钥与资源，避免改变正式 iCloud 资源和运行状态。
