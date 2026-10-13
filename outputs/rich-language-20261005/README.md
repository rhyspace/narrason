# 富语言标签测试能力验收 — 2026-10-05

官方规则与来源日期：`server/qwen-rich-language-rules.ts`。

人物开关 `language.richLanguageTagsEnabled`：显式 true 开启、false 关闭；旧配置未设置时，非空 `richLanguageTags` 提示视为开启。规则仅对已有 `performance.synthesisMode: "single-input"` 人物注入，不会自动切换其他人物的合成方式。关闭并保存即可停止这次官方标签提示注入，用户倾向保留。

标题生成约束为启用路径单独允许官方正文标签；标题本身不加标签。完整口播稿中的标签和段落一次送入 TTS，不增加拆分、转码或第二轮改写。

验证：服务回归 54/54，共享 Apple 测试 51/51，Sites 4/4，构建和类型检查通过。安装服务已备份后空闲重启，配置文件逐字节保持不变。浏览器确认风中狼测试开关为开、用户填写的倾向保持原样。Apple 共享开关源代码已编译测试，未重新安装原生 App。

两次实际短文验证见 `live-results.json`：风中狼测试、卓克测试都生成 `[serious]`，各返回 39 个 PCM 帧；首次音频约 1.65 秒、1.34 秒。本次只是短文验证，不代表长文延迟或主观情绪质量。

运行时回退备份：`~/.narrason/migration-backups/rich-language-20261005-1791137223584`。恢复其 dist 后重启原有 launchd 服务即可恢复部署前版本；不要恢复 config.json 覆盖后续用户修改。
