# 共享运行记录 v1

独立于录音 History，各端使用用户选择的同一个 iCloud Drive/Narrason 文件夹。当前仅 Narrason Local Mac 接入，其他客户端后续实现此契约。

## 文件与提交

路径为 `RunLogs/<deviceUUID>/<requestUUID>.json`，两个 ID 均为 UUID。设备 UUID 在 App 安装偏好中生成，不含硬件标识；请求 UUID 由引擎生成。每请求结束后一次发布（succeeded / failed / cancelled），已存在文件不重写。JSON 外层为 `schemaVersion: 1`、`deviceID`、`record`；record 复用 `server/request-log.ts` 的 RequestLogRecord 数据结构。读取跨设备目录，以 record.id 去重，按 requestedAt 倒序。未知版本跳过。

写入通过 NSFileCoordinator 协调与原子提交，读取同样协调；iCloud 占位文件按需请求下载。离线或云目录不可用时保留私有本机记录，刷新时补发。同步速度、上传完成及下载由系统决定，界面不能把本机写成功冒充其他设备已收到。每十秒刷新以及请求结束刷新。

## 内容与隐私

记录包含时间、来源客户端、请求字符数/哈希、选定/解析人物、模型/路由、阶段、用量、延迟、音频字节、成功/失败/取消状态等；不含真实 API Key、输入正文或完整口播稿。错误在持久化记录中使用固定摘要，详细错误仅返回当前请求界面。原文、口播与 PCM 仍保存在独立录音包中。

私有源日志沿用 RequestLogStore 的 5000 条 / 180 天保留上限。云端已发布记录本轮不自动删除；长期保留/跨端删除协议后续设计。运行中记录暂不发布，意外崩溃可能留下仅本机的未结束项。旧历史不补造运行指标。

## 验证边界

App 的 `--run-log-self-test` 使用临时目录和模拟元数据，覆盖两个设备目录发布、跨设备读取聚合、重复读取去重、既有记录字节保持不变，不读写真实 iCloud 或凭据。真实 iCloud 目录选择需通过 App 的系统文件选择器。另一设备可见性须实际设备验证。
