# Narrason Apple 导航与标题调整

按约定于 2026-10-03 04:30（Asia/Shanghai）开始，修改与验证已完成。

## 实现

- 共享顶部导航使用 square.stack / person.2 / gearshape 对应播客库、朗读者、设置项；iOS 字号从 14pt 增至 15pt，三个标签始终同排。
- iOS 三个根页面去掉重复标题和空导航栏；朗读者目录移除搜索区域，保留列表、排序、添加、重新载入、保存及进入编辑器。
- iOS 库搜索与继续收听、最近讲述、排序行都置于普通滚动内容，取消系统 Section 标题吸顶。详情和人物编辑保留系统返回导航。
- Mac 删除独立播客库标题行，将搜索与刷新整合在继续收听所在的顶部区域，分栏时搜索宽度自适应；空库或无结果仍可搜索。
- 持久设计要求已追加到 AGENTS.md；本次相对开工前的精确变更保存于 changes.patch。

## 验证

- iOS XcodeBuildMCP Simulator build：通过，无编译警告或错误，见 ios-build.log。
- iOS 26.5 / iPhone 17 Pro Max 模拟器：检查三个根页面、六位朗读者目录、进入人物编辑和返回、打开讲述详情和返回；用 12 条独立静音样本确认向下滚动后顶部无跟随标题。未修改人物配置、声音或真实 iCloud 历史。
- Mac Release 打包：通过，见 mac-package.log；签名验证通过。已备份旧 App 并更新 /Applications/Narrason.app，安装版本与 dist/Narrason.app 的二进制 SHA-256 完全一致。
- Mac 实际界面：验证三项导航图标、无重复播客库标题、搜索与继续收听同一区域、800pt 窗口内左右详情分栏、无搜索结果和清除搜索。保留共享播放器。
- 现有 NarrasonTerminalCore 测试：34 项全部通过，见 core-tests.log。iCloud 构建目录附加元数据影响测试包签名后，改用独立临时构建目录完成测试。
- 本次源文件 git diff --check：通过。
- 启动并打开 127.0.0.1:17832 的独立本机开发配置预览。现有托管服务未重启。

## 验证边界

iOS 新版已在模拟器安装运行，未安装到实体 iPhone；真实设备的尺寸、触摸手感及系统集成未做本次验收。此次不涉及播放、克隆、同步或 API 协议变更。

## 模拟器截图

![播客库](ios-library.jpg)
![向下滚动后](ios-library-scrolled.jpg)
![朗读者目录](ios-readers.jpg)
![设置项](ios-settings.jpg)
![详情返回导航](ios-recording-detail.jpg)
