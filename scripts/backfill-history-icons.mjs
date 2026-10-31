import { readFile, readdir, mkdir, writeFile } from "node:fs/promises";
import { resolve, join } from "node:path";
import { createHash } from "node:crypto";
import { ConfigStore } from "../dist/engine/config.js";
import { NarrationPipeline } from "../dist/engine/pipeline.js";
import { lucideIconNames } from "../dist/engine/lucide-icon-names.js";

// Prepare a repair plan only. Actual iCloud changes use NSFileCoordinator and
// compare the original metadata hash before replacing exactly iconName.
const [library, output] = process.argv.slice(2);
if (!library || !output) throw new Error("Usage: node scripts/backfill-history-icons.mjs <library> <output>");
const root = resolve(library);
const destination = resolve(output);
const store = new ConfigStore(process.cwd());
await store.init();
await mkdir(destination, { recursive: true });
const plan = [];
const previous = JSON.parse(await readFile(join(destination, "plan.json"), "utf8").catch(() => "[]"));
for (const name of await readdir(root)) {
  if (!/^[a-f0-9-]{36}$/i.test(name)) continue;
  const path = join(root, name, "record.json");
  let bytes, record;
  try { bytes = await readFile(path); record = JSON.parse(bytes); } catch { continue; }
  if (record.iconName && record.iconName !== "book-open" && lucideIconNames.has(record.iconName)) continue;
  const original = await readFile(join(root, name, "original.txt"), "utf8").catch(() => "");
  const source = original.trim() ? original : record.script;
  if (!source?.trim()) continue;
  const hash = createHash("sha256").update(bytes).digest("hex");
  const ready = previous.find(value => value.id === name && value.originalHash === hash && value.status === "ready");
  if (ready) { plan.push(ready); continue; }
  plan.push({ path, id: name, title: record.title, previousIcon: record.iconName ?? null,
    originalHash: hash, originalBase64: bytes.toString("base64"),
    source, sourceType: original.trim() ? "original" : "script" });
}
let next = 0, completed = 0;
const pending = plan.filter(value => value.status !== "ready");
async function worker() {
  while (next < pending.length) {
    const item = pending[next++];
    let fallbackReason;
    let suggestions = [];
    for (let attempt = 0; attempt < 4; attempt++) {
      let validResponse = false;
      const pipeline = new NarrationPipeline(process.cwd(), { fetchImpl: async (...args) => {
        if (suggestions.length) {
          const body = JSON.parse(args[1].body);
          body.instructions += ` 上次图标名不存在。请从这些实际存在的相关 Lucide 图标中选一个：${suggestions.join(", ")}。`;
          args[1] = { ...args[1], body: JSON.stringify(body) };
        }
        const response = await fetch(...args);
        if (!response.ok) item.failure = `HTTP ${response.status}`;
        if (response.status === 403) {
          const error = await response.clone().json().catch(() => ({}));
          if ((error.error?.code ?? error.code) === "AccessDenied.Unpurchased") fallbackReason = "token-plan-unpurchased";
        }
        if (response.ok) {
          try {
            const payload = await response.clone().json();
            const text = payload.output?.flatMap(value => value.content ?? []).filter(value => value.type === "output_text").map(value => value.text ?? "").join("");
            item.failure = text?.slice(0, 120) ?? "no output";
            const icon = JSON.parse(text).icon?.trim().toLowerCase();
            validResponse = lucideIconNames.has(icon);
            if (icon && !validResponse) suggestions = [...lucideIconNames].filter(name => icon.split("-").some(word => name.split("-").includes(word))).slice(0, 30);
          } catch {}
        }
        return response;
      }});
      const icon = await pipeline.selectHistoryIcon(item.source, "narrason-auto", store.config, store.secrets,
        { providerModel: store.config.engine.defaultModel, fallbackReason });
      if (validResponse) { item.iconName = icon; break; }
    }
    delete item.source;
    item.status = item.iconName ? "ready" : "failed";
    if (item.iconName) delete item.failure;
    console.log(`${++completed}/${pending.length} ${item.status} ${item.iconName ?? "unchanged"}`);
  }
}
await Promise.all([worker(), worker()]);
await writeFile(join(destination, "plan.json"), JSON.stringify(plan, null, 2));
console.log(JSON.stringify({total: plan.length, ready: plan.filter(value => value.status === "ready").length, failed: plan.filter(value => value.status === "failed").length}));
