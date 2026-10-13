# Apple 文字详情 UI 验证

完成时间：2026-10-04（Asia/Shanghai）。

## 实现

- iOS/iPadOS 与 Mac 顶部同一行：左侧返回、中间原文 / 口播稿、右侧播放 / 暂停图标。
- 移除页面级 讲述详情 / 文字详情 标题及可见的 文字 picker 标签。
- iOS 标题、元数据和正文直接放在阅读页面，移除圆角卡片、正文重复类型标题、底部切换、大播放按钮。
- iPhone 返回清空导航路径；iPad 宽屏返回清空详情选择。原文继续 Markdown 阅读，口播稿继续可选择的纯文本。
- iOS 详情直接观察播放器状态，当前已加载录音用 togglePlayback 暂停/继续，而不是重新加载音频。
- 设计决定已写入 AGENTS.md。

## 证据与范围

- iOS Simulator 构建与 Mac debug/release 构建通过；Mac 应用签名验证通过。暂停前更新了 dist/Narrason.app，旧 bundle 位于 /private/tmp/narrason-before-text-detail.app。后续任务可能已更新该 bundle，未覆盖它们的产物。
- iPhone：原文、口播稿、顶部播放、暂停、恢复，以及返回列表后仍显示暂停播放状态均实测通过。截图 iphone-original.jpg（暂停前）、iphone-script.jpg（继续后）。
- iPad：宽屏列表/详情、顶部三控件布局、Markdown 原文与纯文本口播稿切换、播放与暂停均实测通过，返回可清空详情并显示选择提示。截图 ipad-original.jpg、ipad-script.jpg。返回后的最终快照中 30 秒样本已结束，因此该快照不能单独证明返回过程中持续播放；返回回调只清空详情选择。
- Mac：在 /private/tmp/narrason-text-detail-preview 的独立 AppKit 窗口中直接加载未修改的生产 NarrationLibraryWindow、HistoryMarkdown、AudioPlayerController 与 LucideArtwork 源文件；仅 MenuBarModel 替换为独立测试库适配器。详情展开、原文/口播稿切换、播放/暂停/恢复、返回后仍保留暂停播放按钮均实测通过。截图 mac-original.png。该证据不代表完整生产 App 的服务与草稿流程验证。
- simulator-verification.json 保存关键模拟器辅助功能快照。
- 音频为独立生成的 30 秒静音测试样本，只证明播放状态与控件行为；未做真实 iPhone/iPad 硬件或扬声器试听验收。
- 未清理、修改或删除用户的真实播客库；未重启运行中的生产 Narrason App，也未覆盖未保存草稿。
- 对源文件的 git diff --check 通过。保留已有其他任务的修改。
