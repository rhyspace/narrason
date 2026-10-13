# 罗振宇 20 秒左右清晰原音重做

用户指出首次短片段咬字和相似度不理想，要求重新选约 20 秒的声音并重做；本次保留旧声音组，只将新组设为当前使用。

## 原音和样本

来源为罗振宇官方《文明之旅》[公元1126年完整版正片：皇帝为什么不负责？](https://www.xiaoyuzhoufm.com/episode/6abb67ca195d838e2aeb800c)。完整下载文件 `../original-1126.m4a` 保持未裁剪且 SHA-256 未变。

新母本 `../master-20s.wav` 为原音 34.45–56.95 秒，精确 22.500 秒，按自然完整句群保留首尾边界。PCM16、单声道、24kHz；无归一化、降噪、拼接、加速或声音增强。峰值 -3.64dBFS、无满幅样本；本地 Whisper small 逐词均值 0.902、中位 0.989。详细来源、时间窗、原始转写、低置信词和信号诊断保存在 `../master-20s-source.json` 等证据文件。

## 通过 Narrason 完成生成

Narrason 原克隆接口没有发送参考时长参数，百炼默认最大只用 10 秒。因此添加了可选 `maxPromptAudioLength`（3–30 秒），省略仍保持原行为。已编译服务端并通过两个克隆接口测试；空队列时仅重载 Narrason 相关服务，新接口在实际端口验证完成。

两次新克隆均调用 `POST /api/personas/luozhenyu/voices/voice_2/clone`，传 `maxPromptAudioLength:23`，使百炼允许使用完整 22.5 秒母本。录音由 Narrason 从本地 master 读取为 Base64 Data URI 后传给已获用户授权的阿里云百炼，未绕过软件直连供应商。母本上传的回读字节及 SHA-256 与本地文件相等。

- 外部人物 ID：`luozhenyu`
- 当前身份：`voice_2`，文明之旅清晰原音 · 约20秒
- Flash：`qwen-audio-3.0-tts-flash-luozhenyuv-7612166f1d1d4a62b080fac77a77b313`
- Plus：`qwen-audio-3.0-tts-plus-luozhenyuv-5ccc21840f7e47a79f3f4e815e79c25b`
- 保存 master：`.narrason/voice-masters/luozhenyu-voice_2-ec198ab4-5fed-473e-8daf-15963e50991b.wav`

当前 Token Plan 的 Plus 访问限制仍存在。本次在无其他口播时使用 Narrason 已有按量路由完成双引擎生成和试听，以 `try/finally` 恢复原自动模式；恢复后所有全局配置逐项一致。

## 验证及试听

- [Flash 试听](qwen-audio-3.0-tts-flash-preview.mp3)：12.936 秒。
- [Plus 试听（按量路由）](qwen-audio-3.0-tts-plus-preview.mp3)：11.736 秒。
- [完整 Narrason 自动流程](narrason-auto-pipeline.mp3)：响应指定 `luozhenyu`，请求记录确认实际使用 `voice_2`。Token Plan 返回未购权限后按既有规则从头回退按量 Flash。
- [质量检查](preview-quality-report.md)：两试听均可完整解码；正文除姓名的 ASR 异字外全部匹配，无漏句、重复或异常长静音。Plus 无满幅样本；Flash 只有一个孤立 MP3 解码过冲/PCM16 满幅样本（0.0417ms），未发现持续削波。技术检查不等同于主观相似度评价。
- 实际 Tailnet 网页新声音组显示“当前使用”、Flash/Plus“已复刻”；master 播放 duration 为 22.5 秒、readyState 为 4，Flash 网页试听成功。
- [最终声音配置核验](voice-final-verification.json)：旧身份、卓克和既有三个人物、默认人物及全局配置均保留；磁盘、localhost 和 Tailnet 配置相等。

两张头像在以上声音步骤完成后才开始生成，并已经保存到各自人物配置。头像原图与可编辑提示词保存于工作区 `avatars/2026-10-02/`，另有 iCloud Drive/Narrason/Avatars/2026-10-02 归档。
