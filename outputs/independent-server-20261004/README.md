# 独立服务安装与目录迁移

执行日期：2026-10-04，Asia/Shanghai。

正式服务已迁移到 `/Users/caoyunyu/.narrason` 并启动。`/Applications/Narrason.app` 已替换为新的签名版本；旧 App 进程仍打开，等待确认未保存草稿后完成重启。

## 最终目录约定

```text
~/源码/Narrason/       源码、开发依赖、构建和分发产物
~/.narrason/
  server/             自带 Node、打包服务、网页和独立安装器
  config.json         全局配置与人物资源引用
  .env                本机密钥与人物资源位置
  request-log.json    服务调用记录
  voice-deletions.json
  voice-masters/      完整保留的本地母本
  migration-backups/  完整保留的既有配置迁移备份
  logs/               服务标准输出和错误日志
  tmp/                合成临时文件
```

每台 Mac 根据当前用户主目录安装；App 和分发包不写入开发机器用户名或源码绝对路径。独立服务分发包自带当前构建 CPU 架构的 Node，无需源码或另行安装 Node。平台服务注册继续使用当前用户的 launchd。

iCloud `~/Library/Mobile Documents/com~apple~CloudDocs/Narrason` 保持原位，继续保存头像、人物音色资源、History 和 Favorites；运行环境安装和卸载不会清理该独立库。

## 本机执行结果

- 新服务的启动文件为 `~/Library/LaunchAgents/com.openai.rarrason.prototype.plist`，Node 为 `~/.narrason/server/bin/node`，入口为 `~/.narrason/server/dist/node/index.js`，工作目录为 `~/.narrason/server`，`NARRASON_HOME` 为 `~/.narrason`。
- 正式服务 PID 在迁移后为 23388，只监听 `127.0.0.1:17831`。配置和调用数据在停止旧服务后从其实际工作目录复制，避免从开发副本导入旧状态。
- 迁移前后配置 revision 同为 `85b0d3424b8dadcde04b17c7ca21f45511acaa1eea065f129490e69648be99d3`；人物 ID 和旧 `.narrason` 内所有文件内容校验一致，差异列表为空。安装目录权限 0700，密钥权限 0600。详见 `migration-before.json`、`migration-after.json`。
- 本机 `/health`、`/api/config` 正常，六位人物的母本接口均返回 200；原生 `/v1/audio/speech/ws` 成功升级连接，没有发送合成请求。Tailscale HTTPS 健康接口返回正常，后端地址与终端地址无需调整。
- 已打开正式服务网页，模型配置正常、六位人物正常显示，浏览器无 warn/error。
- App 发布和正式安装版本只保存相对安装包名 `NarrasonServer`，不再包含 `NarrasonServiceRoot` 或旧 `NarrasonServerPayload` 源码路径。
- 当前旧 App 进程的未保存草稿状态无法通过原生检查通道可靠读取，因此保留其内存状态；App 磁盘更新已完成。App 正常重启后，新安装、启停与卸载逻辑使用 `~/.narrason`。

## 实现及验证

- `ConfigStore` 与服务 runtime 支持独立 state home：安装模式将 `.env`、配置、请求记录、删除队列和本地资源放在该 home；开发和原有测试保持仓库本地默认路径。合成临时目录也使用同一 state home，网页仍从程序目录加载。
- 独立安装器支持默认新安装及明确的 `--migrate-from ... --start` 迁移：拒绝覆盖已有未知目录；检查旧服务队列空闲；停止旧服务后复制数据；保留旧注册；验证新服务恢复健康，失败则恢复旧注册。源码内的独立人物资源会复制到安装 home，外部 iCloud 资源继续沿用。
- App 从同目录的独立服务安装包安装，安装默认不开启服务；开启、关闭和卸载都使用当前用户的固定安装目录，卸载保护符号链接并保留 App、源码和外部 iCloud 数据。
- 开发网页默认监听已改为 127.0.0.1，符合项目约束。
- `npm run check`、`npm run build` 通过；服务测试 46/46（包含新增安装及数据迁移测试）；Sites 4/4；Mac 生命周期和安装边界测试 12/12；Mac release 打包和 codesign 严格验证通过。
- 新增迁移测试实际删除临时源码与安装媒体后再加载已安装配置，确认人物、密钥、母本和配置仍可使用；另验证缺失旧配置不会静默创建默认状态、资源相对路径能从独立 home 正确解析。

没有发起付费模型合成、声音复刻、物理 iPhone/iPad 或第二台 Mac 验收。现有流式合成契约由服务测试覆盖。

## 回退与收尾

- 旧 App 和启动文件完整备份保存在 `/private/tmp/narrason-independent-backup-20261004`。
- 原启动文件另保留在 `~/Library/LaunchAgents/com.openai.rarrason.prototype.plist.before-migration-1791116392285`。
- 两个源码目录均保留；原目录不会再被正式后台服务使用。旧 App 进程完成重启与检查后，再删除原源码目录。
- 上次 `outputs/migration-audit-20261004/prepared` 中的源码路径修正版已被本次独立安装方案替代，不应再作为安装包使用。
- 已暂停的历史定时任务提示词、历史日志、素材来源记录及旧构建 App 仍保留历史路径，它们不是正式运行依赖；重新启用旧任务前需要更新工作目录。Codex 项目附加 rootPaths 的旧目录也应在删除源码目录时移除。
