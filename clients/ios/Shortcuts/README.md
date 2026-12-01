# 共享快捷指令

现在读文件 / 稍后读文件各只有一个 AppIntent 操作，接收共享输入并在 Narrason 中执行。支持一个 PDF、文本/Markdown、静态图片，或可转换为文字文件的共享文本/URL。URL 仍走正文提取；稍后读不播放。

先安装 build 6 或更新的 Narrason，再添加对应 `.shortcut`。Mac 用户资料库启用 iCloud 同步后，可同步到同一账号的 iPhone；若未同步，在 iPhone 单独打开签名文件添加。首次系统授权由系统控制。这里的流程没有应用自建确认页或二次分享。

生成：`python3 scripts/generate-ios-share-shortcuts.py`。签名前将 XML plist 复制为 `.shortcut` 扩展名，再使用 `shortcuts sign --mode anyone --input <unsigned.shortcut> --output <signed.shortcut>`。Apple 服务偶尔返回 502，可重试。原生扩展不再嵌入 App。

验证范围：App 真机签名构建、工作流与提取后的 AppIntent ID/参数/前台模式一致、Apple 签名、Mac 资料库添加。iPhone 分享执行/输入类型转换及后台播放仍需实际验证。Mac 上显示未知操作是因为 iOS 包 `com.narrason.ios.local` 未安装于 Mac；不代表 iOS 上已验证成功。

命名统一（2026-11-04）：剪贴板/文字入口现在读、稍后读；本目录的共享文件入口现在读文件、稍后读文件。快捷指令类型标识保持不变。
