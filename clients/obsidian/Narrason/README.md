# Narrason for Obsidian

Narrason 的 Obsidian 薄客户端。插件不保存模型、供应商、API Key、口语化规则或音色配置；它只保存 Narrason 服务地址，并通过可取消的 `/v1/audio/speech/ws` 把当前 Markdown 笔记交给 Narrason 的完整语音管线。插件请求 PCM，并从收到的第一个二进制音频帧开始播放，不等待整段生成完成。

## 使用方式

- 单击笔记标题栏的声波按钮开始朗读；生成中再次单击会取消服务端正在执行或排队的请求。
- 播放中单击声波按钮或播放器中部可暂停/继续。
- 右键或长按声波按钮，可为下一次请求选择讲述人格、压缩比例和语速。这些值不会写回 Narrason。
- 设置页只配置服务访问地址并测试连接。本机默认地址是 `http://127.0.0.1:17831`；移动设备应使用 Tailnet 内的 Tailscale Serve HTTPS 地址。

## 构建

```sh
npm install
npm run build
```

将 `manifest.json`、`main.js` 和 `styles.css` 放入库内 `.obsidian/plugins/narrason/` 后重新加载插件。
