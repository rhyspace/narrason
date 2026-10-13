#!/usr/bin/env node
import { cp, mkdir, readFile, rename, rm, chmod, lstat, writeFile } from "node:fs/promises";
import { homedir } from "node:os";
import { dirname, join, resolve, sep } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { spawnSync } from "node:child_process";
import { randomUUID } from "node:crypto";

export const SERVICE_LABEL = "com.openai.rarrason.prototype";
const marker = ".narrason-server-installation";
const requiredFiles = ["bin/node", "dist/node/index.js", "dist/client/index.html", marker];
const escapeXML = (text) => text.replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;").replaceAll('"', "&quot;").replaceAll("'", "&apos;");

export function registration(home, enabled = false) {
  const runtime = join(home, "server");
  const string = (value) => `<string>${escapeXML(value)}</string>`;
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key>${string(SERVICE_LABEL)}
<key>ProgramArguments</key><array>${string(join(runtime, "bin/node"))}${string(join(runtime, "dist/node/index.js"))}</array>
<key>WorkingDirectory</key>${string(runtime)}
<key>RunAtLoad</key><${enabled}/><key>KeepAlive</key><${enabled}/>
<key>StandardOutPath</key>${string(join(home, "logs/stdout.log"))}
<key>StandardErrorPath</key>${string(join(home, "logs/stderr.log"))}
<key>EnvironmentVariables</key><dict>
<key>NARRASON_HOME</key>${string(home)}
<key>NARRASON_HOST</key><string>127.0.0.1</string>
<key>NARRASON_PORT</key><string>17831</string>
</dict></dict></plist>\n`;
}

async function exists(path) {
  try { await lstat(path); return true; }
  catch (error) { if (error.code === "ENOENT") return false; throw error; }
}

/** Copy into a fresh destination only. Never link runtime/data to installer media. */
export async function installFiles({ payload, home, migrateFrom }) {
  payload = resolve(payload); home = resolve(home);
  if (await exists(home)) throw new Error(`安装目录已存在，未覆盖：${home}`);
  for (const file of requiredFiles) {
    if (!(await lstat(join(payload, file))).isFile()) throw new Error(`安装包不完整：${file}`);
  }
  if (migrateFrom) {
    migrateFrom = resolve(migrateFrom);
    // Missing current configuration must never silently create a default install.
    JSON.parse(await readFile(join(migrateFrom, ".narrason/config.json"), "utf8"));
    await readFile(join(migrateFrom, ".env"));
  }
  await mkdir(dirname(home), { recursive: true });
  const staging = `${home}.install-${randomUUID()}`;
  try {
    await mkdir(staging, { mode: 0o700 });
    await cp(payload, join(staging, "server"), { recursive: true, dereference: true });
    if (migrateFrom) {
      await cp(join(migrateFrom, ".narrason"), staging, { recursive: true, dereference: true });
      await cp(join(migrateFrom, ".env"), join(staging, ".env"));
      const env = await readFile(join(staging, ".env"), "utf8");
      const assetSetting = /^(?:export\s+)?NARRASON_PERSONA_ASSETS_DIR\s*=\s*(.+)$/m.exec(env);
      if (assetSetting) {
        const raw = assetSetting[1].trim();
        const value = raw.startsWith('"') ? JSON.parse(raw) : raw.startsWith("'") ? raw.slice(1, -1) : raw.split(/\s+#/)[0];
        const assets = resolve(migrateFrom, value);
        let reference = assets;
        if (assets === migrateFrom || assets.startsWith(`${migrateFrom}${sep}`)) {
          if (assets === migrateFrom) throw new Error("人物资源目录不能是整个源码根目录。");
          await cp(assets, join(staging, "Avatars"), { recursive: true, dereference: true });
          reference = "Avatars";
        }
        await writeFile(join(staging, ".env"), env.replace(assetSetting[0], `NARRASON_PERSONA_ASSETS_DIR=${JSON.stringify(reference)}`), { mode: 0o600 });
      }
      await chmod(join(staging, "config.json"), 0o600);
      await chmod(join(staging, ".env"), 0o600);
    }
    for (const area of ["logs", "tmp"]) await mkdir(join(staging, area), { recursive: true, mode: 0o700 });
    await chmod(staging, 0o700);
    await rename(staging, home);
  } finally {
    await rm(staging, { recursive: true, force: true });
  }
  return home;
}

async function main() {
  if (process.platform !== "darwin") throw new Error("此安装包使用 macOS launchd，请在 Mac 上安装。");
  const args = process.argv.slice(2);
  const options = {};
  for (let i = 0; i < args.length; i += 1) {
    if (args[i] === "--start") options.start = true;
    else if (["--payload", "--home", "--migrate-from"].includes(args[i]) && args[i + 1] && !args[i + 1].startsWith("--")) {
      options[args[i].slice(2)] = args[++i];
    } else throw new Error(`无法识别的安装参数：${args[i]}`);
  }
  const scriptDirectory = dirname(fileURLToPath(import.meta.url));
  const payload = resolve(options.payload ?? (await exists(join(scriptDirectory, marker)) ? scriptDirectory : join(scriptDirectory, "../dist/NarrasonServer")));
  const home = resolve(options.home ?? join(homedir(), ".narrason"));
  const plist = join(homedir(), "Library/LaunchAgents", `${SERVICE_LABEL}.plist`);
  const domain = `gui/${process.getuid()}`;
  const target = `${domain}/${SERVICE_LABEL}`;
  const run = (args) => {
    const result = spawnSync("/bin/launchctl", args, { encoding: "utf8" });
    if (result.error) throw result.error;
    if (result.status !== 0) throw new Error(result.stderr || result.stdout || "launchctl 操作失败");
  };
  // Explicit migration stops only this owned service before its final data copy.
  let previousRegistration;
  try { previousRegistration = await readFile(plist); }
  catch (error) { if (error.code !== "ENOENT") throw error; }
  const wasLoaded = spawnSync("/bin/launchctl", ["print", target], { stdio: "ignore" }).status === 0;
  if (wasLoaded && !options["migrate-from"]) throw new Error("已有服务注册，未自动停止。请明确指定 --migrate-from 迁移来源。");
  if (await exists(home)) throw new Error(`安装目录已存在，未覆盖：${home}`);
  if (options["migrate-from"] && !previousRegistration) throw new Error("旧服务缺少启动文件，请先保留其注册文件再迁移。");
  if (previousRegistration && !options["migrate-from"]) throw new Error("已有服务启动文件，未覆盖。");
  const backup = previousRegistration ? `${plist}.before-migration-${Date.now()}` : undefined;
  if (wasLoaded) {
    const response = await fetch("http://127.0.0.1:17831/health", { signal: AbortSignal.timeout(3000) });
    if (!response.ok) throw new Error("旧服务健康检查失败，未执行迁移。");
    const health = await response.json();
    if (health.queue?.active || health.queue?.queued) throw new Error("服务仍有正在进行或排队的讲述，请完成后再迁移。");
  }
  if (backup) await writeFile(backup, previousRegistration, { mode: 0o600 });
  if (wasLoaded) run(["bootout", target]);
  try {
    await installFiles({ payload, home, migrateFrom: options["migrate-from"] });
    await mkdir(dirname(plist), { recursive: true });
    const temp = `${plist}.${randomUUID()}.tmp`;
    await writeFile(temp, registration(home, options.start === true), { mode: 0o600 });
    await rename(temp, plist);
    if (options.start) {
      run(["bootstrap", domain, plist]);
      let healthy = false;
      for (let attempt = 0; attempt < 24; attempt += 1) {
        try {
          const response = await fetch("http://127.0.0.1:17831/health", { signal: AbortSignal.timeout(1000) });
          if (response.ok && (await response.json()).status === "ok") { healthy = true; break; }
        } catch {}
        await new Promise((done) => setTimeout(done, 500));
      }
      if (!healthy) throw new Error("独立服务未恢复健康，已回退旧注册。新安装文件保留以便检查日志。");
    }
  } catch (error) {
    if (options.start) spawnSync("/bin/launchctl", ["bootout", target], { stdio: "ignore" });
    if (previousRegistration) {
      await writeFile(plist, previousRegistration, { mode: 0o600 });
      if (wasLoaded) run(["bootstrap", domain, plist]);
    } else await rm(plist, { force: true });
    throw error;
  }
  console.log(`Narrason 服务安装完成：${home}${options.start ? "（已启动）" : "（尚未启动）"}`);
  if (backup) console.log(`旧启动文件备份：${backup}`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  main().catch((error) => { console.error(error.message); process.exitCode = 1; });
}
