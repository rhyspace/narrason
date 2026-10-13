# Narrason 收藏夹 · 2026-10-04

## 调度检查

此前 create 调用被拒绝；随后 suggested_create 只渲染建议卡片，没有保存自动任务。当前 automations 目录未找到收藏任务，未形成凌晨 03:15 的实际执行。此前“已创建”确认不准确。本轮直接实施，没有重新创建定时任务。

## 实现

macOS 与 iOS/iPadOS 共用列表星标、收藏筛选与迷你播放器星标。实际所选 Narrason 目录下使用与 History 并列的 Favorites；收藏和取消收藏移动完整不可变录音包。流式播放期间可预先标星，成功结束时直接发布到 Favorites。

收藏排除条数、天数和 GB 容量自动清理；执行删除时重新检查包所在目录。取消收藏重新进入保留策略。保留显式手动删除。切换共享文件夹同时导入收藏，支持 History 不存在而 Favorites 有内容的情况。

## 验证

- 21 项收藏及历史测试通过：包字节保持、缓存、重读播放、取消收藏、手动删除、全部自动保留模式、过期清理确认保护、完整录音发布、搜索筛选、共享目录导入。
- iPhone/iPad Simulator 最终编译成功；Mac 最终打包及 codesign 检查通过。
- 独立测试应用及测试录音实测 Mac、iPhone、iPad 列表和播放器星标、收藏筛选。播放中操作收藏保持播放，列表及播放器状态同步更新。
- 修正 iOS 收藏入口的可见“收藏夹”文字，保存 iPhone/iPad 截图。
- /Applications/Narrason.app 已备份、更新并通过应用内重启加载新版。已确认正式应用显示收藏夹入口和列表星标。
- 实体 iPhone/iPad 未连接；真机安装和真实跨设备 iCloud 同步尚未验证。

## 产物

- Mac：dist/Narrason.app；已安装到 /Applications/Narrason.app。
- iOS：clients/ios/Narrason.xcodeproj 的更新源码；模拟器产物位于 /private/tmp/narrason-favorites-ios-build。
- 旧 Mac 安装备份：本目录 Narrason-before.app。
- 测试、编译和打包日志：core-tests.log、ios-build.log、mac-package.log。

本轮实现工作完成后结束，没有恢复原来未保存的预约。
