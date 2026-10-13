> 此准备阶段说明已由后续完成记录 supersede；音色和头像现已生成并配置，见上一级 README.md。

# 小Lin说本地素材准备 — 2026-10-02

用户要求提前执行，原 2026-10-03 03:00 的一次性自动化 `lin` 已暂停，避免重复执行。

- 本人 B 站主页：https://space.bilibili.com/520819684
- 本人节目：《500万粉丝大揭秘，我是如何赚钱的～》
- 来源：https://www.bilibili.com/video/BV1zhNceuEXY/
- 核验：B 站节目作者及下载元数据均为“小Lin说”，uploader_id 为 `520819684`。
- `original.m4a`：未经裁剪的公开原始音频流，约 15 分 30 秒；未使用登录凭据或付费清晰度。
- `original.info.json`：下载元数据，包含来源和公开媒体地址。
- `master-candidate-22s.wav`：来源 12.30–34.34 秒，22.04 秒，单声道 24 kHz 16-bit PCM；按本地 Whisper 句子边界选择的候选模板，尚需实际试听确认背景音乐、边界及主观质量。
- `opening-asr.json`：前 90 秒的本地 Whisper small 识别，用于定位句子，未调用云端识别。
- `master-quality.json`：候选的解码、信号和识别结果。
- 头像参考与提示词：项目 `avatars/xiaolinshuo/2026-10-02/preparation/`。

## App 入口与状态
已通过原生自动化读取 Narrason 设置项页面，确认其提示“人物与声音在顶部朗读者中管理”。进入朗读者时原生自动化返回 `Sky Computer Use native pipe closed before response`，重连与重置后仍失败。仅使用服务的只读 `/api/config` 导出当前头像作为风格参考；没有使用旧网页编辑，没有上传、复刻、新增人物或改写配置。

## 待完成
1. 用户具体确认：将录音模板发送至阿里云百炼 Qwen 进行 Flash/Plus 克隆；将当前头像及公开本人肖像发送至 OpenAI 图像生成服务；保存结果到 Narrason 小Lin说人物配置。
2. 恢复 App 原生操作，优先通过朗读者页新增/配置、上传 master、复刻、试听、导入头像和保存。
3. 当前文件仅本地准备材料。尚未生成新音色或头像。
