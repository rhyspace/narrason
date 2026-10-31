> 历史参考：旧中央服务架构，已退出当前产品方向。

# Narrason 项目结构

Narrason 是一个运行在 Mac 上的讲述服务。模型、文本处理、人物、语言特征、音色身份、音色克隆、Provider 路由和音频生成都属于 Mac Service；macOS、iOS 和 Obsidian 是消费这个服务的客户端。

## 当前结构

```text
Rarrason/
├── server/                 Mac Narrason Service 的业务核心和 API
├── src/                    Service 自带的 Web Settings 配置界面
├── public/                 Web Settings 使用的静态资源
├── clients/
│   └── macos/              macOS 菜单栏播放客户端
├── worker/                 Sites 部署用的 Worker 入口
├── scripts/                构建和打包脚本
├── tests/                  Service 与 Sites 测试
├── docs/design/            设计审查和视觉 QA 资料
├── .narrason/              Mac Service 本地配置、声音母本和临时数据
├── .openai/                Sites 托管配置
└── dist/                   构建产物，不手工编辑
```

根目录的 `package.json`、`vite.config.mjs`、`tsconfig.json`、`tsconfig.server.json` 和 `index.html` 是整个单仓项目的开发、检查、构建和 Web 入口配置。

## Service 与客户端边界

```text
Mac Narrason Service
  ├── Service Core
  │   ├── 模型与 Provider 路由
  │   ├── 文本规范化与口播化
  │   ├── 人物与语言特征
  │   ├── 音色身份与音色克隆
  │   └── Qwen TTS、队列、持久化、观测
  ├── Web Settings UI       只负责配置，不负责播放
  ├── Native WebSocket      新客户端默认使用，状态 JSON + 二进制音频
  └── OpenAI-compatible HTTP 保留给兼容客户端，返回完整音频

ClientKit / Client SDK
  ├── 连接和服务状态
  ├── 流式会话与事件解析
  ├── 人物、语速、压缩率等请求参数
  ├── 音频帧交付
  └── 取消、暂停、停止等客户端播放控制
```

## NarrasonTerminalCore

跨终端共享层统一命名为 `NarrasonTerminalCore`，源头是 `clients/terminal-core/terminal-contract.json`。构建前生成 Swift 与 TypeScript 常量；Apple 两端通过 `clients/apple/NarrasonTerminalCore` 共用请求模型、WebSocket PCM 客户端、运行信息格式和 PCM 字节模型，Obsidian 使用对应 TypeScript Runtime。

共享层负责：

- `/v1/audio/speech/ws`、`narrason-auto`、PCM 请求与事件协议；
- 人物配置快照和人物/压缩/语速请求参数；
- Int16 little-endian 单声道 PCM 的奇数字节拼接、时长、归档和 WAV 包装；
- 文字（阶段、输入/输出字数、实际压缩率）与语音（阶段、TTFA、RTF、总耗时）两行信息。

终端适配层只负责不同的触发和平台能力：macOS 剪贴板及本地服务操作、iOS App Intent/Latest Request Wins/Live Activity、Obsidian 笔记标题栏及右键/长按。修改选项或协议时先改共享契约并执行 `npm run generate:terminal-core`。

Web Settings UI 由 Mac Service 提供，但不属于播放客户端。未来的 iOS App 和 Obsidian 插件只通过 ClientKit/Client SDK 使用服务，不复制 Service Core。

## 口语化改造流水线

普通文档在标准化后作为一个完整上下文，通过一次 Chat Completions SSE 请求流式生成口播稿；服务按完整句提交给同一个 Qwen Audio TTS WebSocket 任务，PCM 音频随生成立即交付终端。服务不再为了首音频延迟把普通文档固定拆成约 500 字的多次 LLM 请求。

超过 12,000 字符的超长文档才进入章节级处理：优先沿用 Markdown 或 HTML 标题，其次按自然段组合，只有单个无结构长段超过上限时才按句子和字符兜底。每个章节单元独立流式改写，但沿用上一单元末尾作为衔接上下文；所有单元仍进入同一个连续 TTS 任务。

## 构建产物

```text
dist/client/               Vite 生成的 Web Settings 静态前端
dist/node/                 TypeScript 编译出的本地 Node Service
dist/server/index.js       Sites Worker 部署入口
dist/.openai/hosting.json  Sites 托管配置副本
dist/Narrason.app          macOS 菜单栏 App
```

## 相关说明

- `README.md`：安装、启动、配置和 API 使用说明。
- `AGENTS.md`：Codex/开发代理执行项目任务时必须遵守的产品与工程约束。
- `narrason-architecture.mmd`：架构图的可编辑、机器可读源文件。
- `narrason-architecture.svg`：可缩放的确定性架构图。
- `narrason-architecture.png`：适合汇报和普通文档的图片版本。
