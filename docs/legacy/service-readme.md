> 历史参考：旧中央服务架构，已退出当前产品方向。

# Narrason

Narrason 是运行在 Mac 上的完整讲述链路服务。它负责文本规范化、口播稿生成、人物化表达、Qwen Audio TTS、音频流传输和本地配置持久化。

浏览器界面是 Service 自带的 Web Settings，只负责配置，不提供自由输入的播放工作台。macOS 菜单栏、未来的 iOS App 和 Obsidian 插件通过客户端 SDK/ClientKit 使用 Narrason 的播放能力。

更完整的边界说明见 [ARCHITECTURE.md](./ARCHITECTURE.md)，图形版本见：

- [Mermaid 源图](./narrason-architecture.mmd)
- [SVG 架构图](./narrason-architecture.svg)
- [PNG 架构图](./narrason-architecture.png)

## 启动

开发运行需要 Node.js 22+；连续 WebSocket 合成不依赖 FFmpeg。

```bash
npm install
npm run build
npm start
```

本地 Service 默认监听 `127.0.0.1:17831`，打开 `http://127.0.0.1:17831/` 会直接进入设置页面，不需要登录或访问令牌。远程访问应通过 Tailnet-only Tailscale Serve HTTPS 转发，不要把未鉴权的 HTTP Service 暴露到公网。

开发模式需要两个终端：

```bash
npm run dev:api
npm run dev
```

## 配置范围

在 Web Settings 中配置：

1. 阿里云百炼按量付费和 Token Plan API Key，以及口播语言模型。
2. 全局的模型档位、口播化规则、输出格式、分块和服务设置。
3. 人物 ID、语言提示词、表演指令、语速、音高、音量和声音身份。
4. 每个声音身份的本地母本，以及分别绑定的 Flash/Plus Voice ID。

声音母本保存在 Mac 本地；云端复刻通过百炼支持的 Base64 Data URI 临时提交，并把返回的模型绑定 Voice ID 保存到本地配置。

## 服务接口

新客户端默认使用原生 WebSocket：

```text
ws://127.0.0.1:17831/v1/audio/speech/ws
```

它使用 JSON 控制和状态事件传输请求、进度、完成状态与错误，使用二进制帧传输音频。支持一次性请求，也支持 `session-v1` 的 `start`、重复 `append` 和 `finish` 会话。

继续保留 OpenAI-compatible HTTP 接口，供 Hermes 和其他兼容客户端使用：

```bash
curl http://127.0.0.1:17831/v1/audio/speech \
  -H "Content-Type: application/json" \
  --data '{
    "model": "narrason-auto",
    "voice": "default",
    "input": "# 今日摘要\n\n这是一段需要转换为自然讲述的内容。",
    "response_format": "mp3"
  }' \
  --output narration.mp3
```

支持的模型别名：

- `narrason-auto`：按当前配置选择 Token Plan Plus 或按量付费 Flash。
- `narrason-flash`：强制使用 Qwen Audio Flash。
- `narrason-plus`：强制使用 Qwen Audio Plus。

`voice` 对应一个完整人物，而不只是一个裸 Provider Voice ID。输入支持 Markdown、HTML、结构化 JSON 和普通文本。输出支持 Qwen 原生的 `mp3`、`pcm`、`wav` 和 `opus`。

## 独立安装的服务

发布目录包含相互独立的 `Narrason.app` 和 `NarrasonServer/`。后者自带当前 CPU 架构对应的 Node.js、服务程序、网页与 `install.command`，无需源码目录或预先安装 Node.js。将两者放在同一目录时，App 可以安装服务；也可以直接运行独立安装包的 `install.command`。默认安装只写入当前用户的注册文件，不自动启动服务。

每台 Mac 都使用当前用户的 `~/.narrason`：

```text
~/.narrason/
  server/            独立运行环境、服务及网页
  config.json        业务配置
  .env               本机密钥与资源位置
  request-log.json   调用记录
  voice-deletions.json
  voice-masters/     保留的本地母本
  logs/              stdout / stderr
  tmp/               临时文件
```

launchd 的工作目录为 `~/.narrason/server`，并通过 `NARRASON_HOME` 指定配置目录。App 的服务管理使用这一固定的用户目录；远程客户端继续通过 HTTP/HTTPS 服务地址连接。iCloud `Narrason` 用户资料目录保持独立。

迁移已有源码目录部署时，安装器支持 `--migrate-from <原项目目录> --start`：先检查队列空闲并停止旧服务，再复制配置、密钥及运行状态，替换注册并验证健康；失败时恢复旧注册。旧源码和旧注册备份均保留。不要把带有本机密钥的安装结果作为分发包。

## 开发模式本地状态

- `.env`：百炼 API Key，不包含在配置导出中。
- `.narrason/config.json`：版本化业务配置，采用临时文件加原子替换保存。
- 人物资源统一在 `Avatars/<人物ID>/`：`persona.json` 是服务维护的人物设置快照，`avatar/` 保存头像，`voices/<声音身份ID>/identity.json` 保存 Flash/Plus 克隆配置，`masters/` 保存不可覆盖的声音母本。服务仍以 `.narrason/config.json` 为配置提交边界；请通过 App 或网页保存设置。
- `NARRASON_PERSONA_ASSETS_DIR`（进程环境或 `.env`）指定 Avatars 的物理目录，例如用户的 `iCloud Drive/Narrason/Avatars`；未指定时使用 `.narrason/Avatars`。保存的引用始终是 `Avatars/<人物ID>/...`，不包含机器绝对路径。API 从文件读取头像并提供兼容的 Data URI，各平台无需猜测本地路径。旧内嵌头像和声音母本会在启动时迁移，旧母本保留。
- Apple 历史直接放在所选 `Narrason/History/日期_时间_UUID/`，例如 `2026-10-02_22-36-58_f2f8df3d-2a61-4b31-8d99-92fc325b4dc4`。命名使用北京时间，UUID 保持不变；格式版本在 `record.json` 中。旧 `History/v1/<UUID>` 与直接 UUID 目录在读取时整包迁移，不改写文件内容。
- `.narrason/tmp/`：合成过程的临时文件。

这些本地状态路径不会提交到项目源代码。

## 项目结构

```text
server/                  Mac Narrason Service
src/                     Web Settings UI
public/                  Web 静态资源
clients/macos/           macOS 菜单栏客户端
worker/                  Sites Worker 入口
scripts/                 构建和打包脚本
tests/                   Service 与 Sites 测试
docs/design/             设计审查资料
```

## 验证

```bash
npm run check
npm test
npm run build
npm run test:sites
npm run build:menubar
```
