import { randomUUID } from "node:crypto";
import { readFile, rename, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { z } from "zod";
import type { NarrasonConfig, SecretState } from "./config.js";

const entrySchema = z.object({
  voiceId: z.string().min(1).max(256),
  state: z.enum(["pending", "deleted"]),
  attempts: z.number().int().nonnegative(),
  error: z.string().optional(),
});
type Entry = z.infer<typeof entrySchema>;

export function referencedVoiceIds(config: NarrasonConfig): Set<string> {
  return new Set(config.personas.flatMap((person) => person.voice.identities.flatMap((sound) =>
    [sound.flashVoiceId.trim(), sound.plusVoiceId.trim()].filter(Boolean))));
}

/** Only removal of a person/sound schedules deletion; recloning retains the old clone. */
export function removedVoiceIds(previous: NarrasonConfig, next: NarrasonConfig): string[] {
  const retained = referencedVoiceIds(next);
  const removed = previous.personas.flatMap((person) => {
    const survivor = next.personas.find((entry) => entry.id === person.id);
    return person.voice.identities.filter((sound) => !survivor?.voice.identities.some((entry) => entry.id === sound.id))
      .flatMap((sound) => [sound.flashVoiceId.trim(), sound.plusVoiceId.trim()]);
  });
  return [...new Set(removed.filter((id) => id && !retained.has(id)))];
}

export class VoiceDeletionConflict extends Error {}

/** Durable outbox and completed-ID tombstones. All methods run under ConfigStore's mutation lock. */
export class VoiceDeletionStore {
  private entries: Entry[] = [];
  readonly path: string;
  constructor(stateDir: string) { this.path = join(stateDir, "voice-deletions.json"); }

  async init() {
    try { this.entries = z.array(entrySchema).parse(JSON.parse(await readFile(this.path, "utf8"))); }
    catch (error) { if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error; }
  }

  summary(config?: NarrasonConfig) {
    const references = config ? referencedVoiceIds(config) : new Set<string>();
    const pending = this.entries.filter((entry) => entry.state === "pending" && !references.has(entry.voiceId));
    const error = pending.find((entry) => entry.error)?.error;
    return {
      pendingCount: pending.length,
      pending: structuredClone(pending),
      message: pending.length ? `配置已保存，但还有 ${pending.length} 个百炼音色尚未删除。待删 ID 已保留，请重试云端删除。${error ? ` ${error}` : ""}` : "",
    };
  }

  assertNoResurrection(previous: NarrasonConfig, next: NarrasonConfig) {
    const oldReferences = referencedVoiceIds(previous);
    for (const id of referencedVoiceIds(next)) {
      if (!oldReferences.has(id) && this.entries.some((entry) => entry.voiceId === id)) {
        throw new VoiceDeletionConflict("配置包含已删除或正在删除的百炼音色，请重新载入朗读者后再编辑。");
      }
    }
  }

  async stage(ids: string[]) {
    const additions = ids.filter((id) => !this.entries.some((entry) => entry.voiceId === id));
    if (!additions.length) return;
    const staged = [...this.entries, ...additions.map((voiceId): Entry => ({ voiceId, state: "pending", attempts: 0 }))];
    // Persist BEFORE config removal, so a crash can never lose the IDs to clean up.
    await this.persist(staged);
    this.entries = staged;
  }

  async flush(config: NarrasonConfig, secrets: SecretState) {
    const references = referencedVoiceIds(config);
    const deadline = Date.now() + 60_000;
    for (const entry of [...this.entries]) {
      if (entry.state !== "pending") continue;
      if (references.has(entry.voiceId)) {
        // Config commit may have failed after staging; a currently used voice always wins.
        this.entries = this.entries.filter((candidate) => candidate !== entry);
        await this.persist();
        continue;
      }
      if (Date.now() >= deadline) break;
      entry.attempts += 1;
      try {
        if (!secrets.dashscopeApiKey) throw new Error("请配置按量付费 API Key 以管理百炼音色。");
        const response = await fetch("https://dashscope.aliyuncs.com/api/v1/services/audio/tts/customization", {
          method: "POST",
          headers: { authorization: `Bearer ${secrets.dashscopeApiKey}`, "content-type": "application/json" },
          signal: AbortSignal.timeout(Math.min(15_000, Math.max(1, deadline - Date.now()))),
          body: JSON.stringify({ model: "voice-enrollment", input: { action: "delete_voice", voice_id: entry.voiceId } }),
        });
        const payload = await response.json() as { output?: unknown; code?: string; message?: string };
        // Do not treat a missing model/endpoint, authentication error, or a generic 404 as a deleted voice.
        const voiceAbsent = [400, 404].includes(response.status) && (
          ["VoiceNotFound", "InvalidParameter.VoiceNotFound", "ResourceNotFound.Voice"].includes(payload.code ?? "") ||
          /(?:voice(?:_id| id)?|音色).{0,40}(?:does not exist|not found|不存在)/iu.test(payload.message ?? "")
        );
        if (!voiceAbsent && (!response.ok || payload.code || payload.output === undefined)) {
          throw new Error(`百炼删除失败（${response.status}）：${payload.message ?? payload.code ?? "未返回删除确认"}`);
        }
        entry.state = "deleted";
        delete entry.error;
      } catch (error) {
        entry.error = (error instanceof Error ? error.message : String(error)).replace(/sk-[\w-]+/gu, "[hidden]").slice(0, 500);
      }
      // Record each individual success; retries never repeat completed deletions.
      await this.persist();
    }
    return this.summary(config);
  }

  private async persist(entries = this.entries) {
    const temporary = `${this.path}.${randomUUID()}.tmp`;
    await writeFile(temporary, `${JSON.stringify(entries, null, 2)}\n`, { mode: 0o600 });
    await rename(temporary, this.path);
  }
}
