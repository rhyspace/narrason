# 小Lin正式播客音色重新制作

制作日期：2026-10-03。外部人物 ID：`xiaolinshuo`。

## 来源与选择

本人公开发布的正式财经播客：[【硬核】一口气了解外汇](https://www.xiaoyuzhoufm.com/episode/66a8bd6a33ddcbb53c213652)。公开节目说明写明播客版降低语速、减少音效并降低背景音乐；原音并非完全无配乐。

保留完整原音 `original.m4a`。选择约 **18:06.00–18:26.84** 的连续正式概念讲解，内容为货币标尺、利率曲线、时间与坐标平面。选段独立留存为 `selected-original.wav`。

使用本地 Demucs htdemucs 分离残余配乐，生成 `master-clean.wav`：20.84 秒、24 kHz、单声道、16-bit PCM，无变速、无变调，仅 8ms 边缘淡入淡出。`master-quality.json` 保存技术指标和转写；转写有同音字错误，不能视为逐字人工校对文本。ASR 估算约 5.2 字/秒，旧模板约 6.4 字/秒。处理后低能量帧底噪明显下降，无削波；这些指标不代替听感评估，也不能保证完全无分离伪影。

## App 操作及结果

通过新版 Narrason App 原生「朗读者 → 小Lin → 声音」新增、上传、Flash/Plus 复刻、试听、设为当前声音并保存。

新模块：`外汇正式播客 · 干净讲解版` / `voice_0D8D98AD0DE0`。克隆时保持 App 默认音量归一化。`new-sound.json` 保存两个独立 provider Voice ID。

Plus 首次使用 Token Plan 复刻返回 404 Model not exist；临时通过现有服务配置 API 切换按量端点，仍通过 App 完成 Plus 复刻。两种试听成功后恢复原 provider 配置。没有重启服务。

`flash-preview.mp3` 与 `plus-preview.mp3` 为服务原生返回音频；API 误标 WAV，但探测为 MP3，文件已按实际编码命名，没有转码。完整原生人物预览已生成并播放至 19 秒结束。

旧 `公开节目` 模块的模板及两个 Voice ID 完整保留。人物 ID、名称、标签、表达参数、速度、音高、音量及其他朗读者非头像配置保持不变。初始和最终快照的头像文件表示发生变化（部分256px升级为1024px），图像缩放对比仍是同一作品；本任务未生成或选择头像，详见 `avatar-comparison.json`。

## 归档

依照本会话明确授权，将原音、选段、净化模板、试听、来源与验证记录归档到 iCloud Drive/Narrason/Avatars/xiaolinshuo/voice-sources/formal-podcast，并保留服务声音模块资源。iCloud 文件写入及哈希核对不等同于远端设备同步验收。
