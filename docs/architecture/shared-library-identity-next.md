# 统一资料库身份与账户边界

2026-11-02。身份模块、Apple 两端接入和现有 Mac 资料采用已实施；真实双设备 iCloud 同步尚未验收。Obsidian 不变。

## 已落地结构

```text
授权 Narrason 文件夹（名称和位置可改变）
├── library.json                         # schemaVersion=1、libraryID、createdAt
├── Config/local-v1/                     # Mac 写入全局基础配置，revision + SHA256 + HEAD
├── Config/readers-v1/                   # 两端人物、声音引用、删除账本及修订回执
├── Avatars/                             # 头像、声音原始模板、试听
├── History/                             # 完成录音、稍后听、保留策略
├── Favorites/                           # 收藏完成包
├── RunLogs/<deviceUUID>/                 # 兼容旧 Mac 封装及旧 iOS 裸记录
└── VoiceOperations/                     # 复刻回执尽力发布副本

本设备 Application Support
├── Narrason/Libraries/<libraryID>/
│   ├── Configuration/last-good.json     # iOS 配置缓存
│   ├── RecordingOutbox/                 # 已完成但原库暂不可写的录音
│   └── RunLogOutbox/                    # 只补发到同 ID 的库
├── Narrason/ResourceCache/<scopeHash>/  # scope 包含 libraryID；音频、人物、草稿、试听
├── Narrason/LibraryMigrations/          # 清单、旧选择记录、旧本地资料副本和对账计划
└── NarrasonLocal/Settings/Libraries/<libraryID>/VoiceReceipts/
```

`NarrasonLibraryCore` 位于包依赖最底层，不依赖 UI、引擎或账户系统。`LibrarySelection` 只保存一份设备私有选择记录（书签、预期 ID、显示名）；旧历史/日志书签留作恢复，不再竞争优先级。普通读取不会创建 manifest。

`LibraryContext` 持有文件夹授权，并在每次协调事务内检查 manifest。配置、人物、声音、历史、收藏、稍后听和日志都从该 context 取目录；不再由不同模块猜根。整个事务只获取一次协调锁，避免根目录和内部文件重复协调造成卡死。

新资料库需显式导入配置；正常启动不会把设备旧配置或打包 baseline 注入一个新库。旧本机配置只在显式采用其原库且无共享 HEAD 时引导；已有共享 HEAD 保留，实际采用前核对全局设置差异。

## 隔离与发布

- 请求固定起始 context 和完整配置快照。期间选择另一库，已开始的任务仍归属原库；Mac/iOS 播放器同时保留该次配置和录音库，不用新库的人物解释旧播放。
- 缓存、人物草稿、配置 last-good、录音和日志 outbox 按 libraryID 隔离。选定库不可用时阻止共享写入，不悄悄改写另一个库；重新启动且无法验证原库时不会加载其他库缓存。
- 完整录音写入本地 staging，音频、稿件、原文齐备后才发布 record.json。失败/取消不进入完成库；完成但共享发布失败的包保留原库 outbox，刷新时重试。重试先核对全部同名文件哈希，再补齐缺项，冲突不覆盖。
- 日志记录 libraryID、基础 revision、人物 revision；执行 revision 为这三项的确定性 SHA256 组合（UUID 表示）。同一基础配置、不同人物或不同库产生不同执行版本。日志内容继续排除正文和凭据。
- 旧录音无需改写。新录音 libraryID 是创建来源；显式导入后由当前容器确定所在库，不能把创建来源误当成权限。旧界面拿到的录音句柄不能在另一个库里执行播放、删除或标星。
- 普通换库不自动导入另一库。可访问的两份目录若具有同一 ID，拒绝静默切换；独立新库应有新 ID，不能通过复制整个旧库来假装新账户。当前没有“分叉成独立库”的专用工具。

## 为多账户保留的边界

| 身份 | 含义 | 本轮状态 |
| --- | --- | --- |
| libraryID | 一份资料集合，与路径和设备无关 | 已实现、持久化 |
| deviceID | 日志发布来源 | 已有，独立于库和账户 |
| recording UUID | 完成录音身份 | 已有，导入按 UUID + 内容哈希检查 |
| accountID | 未来用户登录主体 | 尚未实现；不写入 manifest 假装已有账户 |
| membership / 权限 | 未来账户与库的访问关系 | 尚未实现；可关联稳定 libraryID |
| provider credential profile | 百炼等服务凭据的账户归属 | 目前仍是设备 Keychain；未来需单独设计切换和迁移 |

当前的库选择与缓存隔离为多账户准备数据边界，**不等于账户登录、授权或访问控制**。libraryID 不是访问令牌。以后登录/退出还需定义授权失效、内存和本地缓存保留、后台任务、凭据选择、库列表及恢复策略；不能只换目录或修改一个 accountID 字段。

API Key 不进入共享 JSON、盘点输出、日志或 App 包。未用剪贴板仍不持久化，草稿/缓存/待发布保留在本机；统一资料库不意味着把所有设备状态上传 iCloud。

## 现有 Mac 资料采用

本次使用签名 App 解析其已有授权，先只读盘点，再显式采用：

| 项目 | 结果 |
| --- | --- |
| 旧共享根 | 1 个可解析 Narrason 根，无历史/配置双根分歧 |
| 原共享资料 | 210 条录音、1,164 个文件、1,737,852,295 字节 |
| iCloud 未就绪文件 | 2 个，已请求下载并复核为 0 个 |
| 旧本地完成录音 | 3 条、12 个文件；2 条与共享库逐文件一致，1 条缺失，0 冲突 |
| 采用后 | 211 条录音、1,168 个资料文件、1,739,816,501 字节（不计新增 manifest） |
| 原共享文件 | 1,164 个原路径逐文件哈希保持不变 |
| 旧本机全局配置对账 | engine/provider/oralization/output/chunking/server 无差异 |
| 稳定 libraryID | `2EE39886-5848-443C-A2A5-213D2FD6DE37` |
| 初始组合执行版本 | `7D6552B6-93C9-B480-4362-42E631E036F4` |

旧本地 3 条录音已完整复制到设备的 LibraryMigrations 备份目录并重新核验哈希；原目录和旧书签均保留。共享库只增加 manifest 和 1 条缺失完整包，没有重写旧音频、正文、人物、模板或配置。采用后再次盘点：旧本地 3 条均已匹配，0 缺项、0 冲突。

恢复材料在 Mac App 沙盒的 `Library/Application Support/Narrason/LibraryMigrations/`，含共享 inventory、selection-backup、identity，以及 `legacy-local-2F2F26B0-49A3-45EF-97C3-2F7EC82B56C7/` 下的原本地资料与导入计划。仓库 `build/library-identity-20261102/` 保存不含正文/密钥的审计结果和安装前 App 副本。盘点清单不是 1.74 GB 全量备份；原共享资料保留原位，旧本地另有实际副本。

回退应先停止新版本写入，再恢复安装前 App 和旧选择记录。已补入的那条录音可继续保留；不要把回退解释为删除用户资料。只有明确放弃身份采用时才处理新增 library.json；遇到 ID 冲突、坏 manifest 或不完整包，应保留原文件和清单逐项核对。

## 验收及限制

共享测试覆盖身份只读无副作用、重复采用、目录移动、清单变化拒绝、坏 manifest、身份替换、符号链接、活跃同 ID 副本、UUID/哈希对账、跨库草稿拒绝、组合版本、全局/人物并发保存、日志断开补发、录音完成后补发以及普通换库不导入旧资料。

2026-11-02 最终验收：

| 检查 | 结果 |
| --- | --- |
| LibraryCore | 10 项通过 |
| TerminalCore | 66 项通过，包含同 UUID 不同时间戳的导入冲突拒绝 |
| LocalSettings | 16 项通过 |
| EngineCore | 34 项通过 |
| 合计 | 126 项通过，0 失败 |
| macOS Release / iOS Simulator Debug | 均构建成功，build 3 |
| Mac 安装 | 同开发签名更新 `/Applications/Narrason.app`，严格签名验证通过；安装版 CLI 日志往返自测通过 |
| Mac 界面 | 设置显示完整稳定 ID、211 条录音；旧录音回放与停止正常 |
| 模拟器隔离 | A/B 两库、4 类跨库操作全部拒绝；B 库无 A 的录音、稍后听及日志；切回 A 可以回放 |
| 模拟器界面 | 配置和人物正常显示；录音播放、暂停、恢复及停止通过 |

安装前 App 副本、采用前后盘点、安装版盘点、模拟器 `LibraryAcceptance.json` 与四包测试日志保存于 `build/library-identity-20261102/`。该目录为本机验收产物，不纳入源代码。

iOS 使用模拟器专用的零模型调用验收夹具，不能证明真实 iCloud 账户或真机后台能力。人物 ID 改名事务、保留策略入口整合、复刻回执恢复界面和真实双设备 iCloud 并发仍在后续范围；本轮没有新建或删除云端音色，也没有增加账户登录。
