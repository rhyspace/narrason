# 音色生成列表 · 2026-10-05

每个声音模板按3.1 Flash、3.0 Flash、3.0 Plus保存生成列表，现有scalar Voice ID字段保留为所选音色，兼容现有合成链路。再次生成追加并选中新结果。每个音色单独删除，保存后仅删除无其他引用的云端资源。本地模板保留；替换模板不会丢失以前的生成结果。

Web及共享Apple界面保持已有结构，多项时增添单选行；剩一个时自动收回紧凑展示。Web隔离预览验证单选、删除草稿、回到单项；试听修正为所点声音组的所选结果，防止错误使用activeIdentity。

验证：TypeScript检查通过；59个服务端测试、52个Apple共享core测试、4个Sites测试通过；Web、macOS、iOS模拟器构建通过。测试使用模拟provider与假音色，不生成或删除真实云端资源。iPhone/iPad未安装真机。

已部署独立服务 ~/.narrason/server 并验证人物/音色/全局配置与密钥保留，健康检查恢复正常。已更新 /Applications/Narrason.app，二进制与构建一致、签名检查通过，重启后进程正常。实际服务8个人物、22个音色引用，均与所选字段一致。

原生界面自动化工具在重新启动之后发生native pipe closed，未完成原生多项视觉验收。共享界面构建及配置测试通过；Web截图已保存，不代表原生或真机视觉验证。

服务端备份：~/.narrason/update-backups/2026-10-05T07-08-00-945Z；App备份：~/.narrason/update-backups/app-2026-10-05_15-08-44/Narrason.app。
