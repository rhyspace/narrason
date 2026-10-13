import { createHash, randomUUID } from "node:crypto";
import { lstat, mkdir, readFile, readdir, rename, rm, writeFile, copyFile } from "node:fs/promises";
import { dirname, extname, resolve, sep } from "node:path";
import type { NarrasonConfig, Persona } from "./config.js";

const idPattern = /^[A-Za-z][A-Za-z0-9_-]{0,63}$/u;

/** Logical references are portable; only the service knows the physical asset root. */
export class PersonaAssetStore {
  readonly directory: string;

  constructor(private readonly stateDir: string, directory?: string) {
    this.directory = resolve(directory || resolve(stateDir, "Avatars"));
  }

  path(reference: string): string {
    if (reference.startsWith("Avatars/")) {
      const relative = reference.slice("Avatars/".length);
      if (!relative.split("/").every((part) => /^[A-Za-z0-9_.-]+$/u.test(part) && part !== "." && part !== "..")) {
        throw new Error("非法人物资源路径。");
      }
      return this.within(this.directory, relative);
    }
    // Read old masters during migration, without allowing arbitrary absolute paths.
    if (!reference.startsWith(".narrason/")) throw new Error("非法母本路径。");
    return this.within(this.stateDir, reference.slice(".narrason/".length));
  }

  private within(root: string, relative: string): string {
    const target = resolve(root, relative);
    if (!target.startsWith(`${root}${sep}`)) throw new Error("非法人物资源路径。");
    return target;
  }

  async hydrate(config: NarrasonConfig): Promise<void> {
    for (const persona of config.personas) {
      if (!persona.avatar && persona.avatarFile) {
        const bytes = await readFile(this.path(persona.avatarFile));
        const extension = extname(persona.avatarFile).slice(1);
        const mime = extension === "jpg" ? "jpeg" : extension;
        persona.avatar = `data:image/${mime};base64,${bytes.toString("base64")}`;
      }
    }
  }

  async prepare(config: NarrasonConfig): Promise<void> {
    for (const persona of config.personas) {
      if (!idPattern.test(persona.id)) throw new Error("非法人物 ID。");
      if (persona.avatar) {
        const match = persona.avatar.match(/^data:image\/(png|jpeg|webp);base64,(.+)$/u)!;
        persona.avatarFile = await this.put(persona.id, "avatar", match[1] === "jpeg" ? "jpg" : match[1], Buffer.from(match[2], "base64"));
      } else {
        delete persona.avatarFile;
      }
      for (const identity of persona.voice.identities) {
        if (!identity.masterFile) continue;
        const prefix = `Avatars/${persona.id}/voices/${identity.id}/masters/`;
        if (identity.masterFile.startsWith(prefix)) continue;
        try {
          const bytes = await readFile(this.path(identity.masterFile));
          identity.masterFile = await this.put(persona.id, `voices/${identity.id}/masters`, extname(identity.masterFile).slice(1), bytes);
        } catch (error) {
          // Legacy exports may contain a master reference without its audio payload.
          // Preserve that reference instead of silently losing the user's clone settings.
          if ((error as NodeJS.ErrnoException).code !== "ENOENT" || identity.masterFile.startsWith("Avatars/")) throw error;
        }
      }
    }
  }

  /**
   * Stage persona-folder renames before committing config.json. When the new
   * folder does not exist, rename the directory itself so iCloud sees a move.
   * If a previous rename already left a destination behind, merge the old
   * content-addressed assets into it and remove the duplicate only after the
   * config commit succeeds.
   */
  async beginPersonaRenames(renames: Array<{
    from: string;
    to: string;
    createdAt: string;
    lineageNames: string[];
    lineageSignatures: string[];
  }>): Promise<{
    commit: () => Promise<void>;
    rollback: () => Promise<void>;
  }> {
    const moved: Array<{ source: string; destination: string }> = [];
    const copiedFiles: string[] = [];
    const createdDirectories: string[] = [];
    const removeAfterCommit = new Set<string>();
    const historyEdits: Array<{ path: string; bytes: Buffer; mode: number }> = [];

    const exists = async (path: string) => {
      try { await lstat(path); return true; }
      catch (error) { if ((error as NodeJS.ErrnoException).code === "ENOENT") return false; throw error; }
    };

    const directoryExists = async (path: string) => {
      try {
        const info = await lstat(path);
        if (!info.isDirectory() || info.isSymbolicLink()) throw new Error(`人物资源路径不是安全目录：${path}`);
        return true;
      } catch (error) {
        if ((error as NodeJS.ErrnoException).code === "ENOENT") return false;
        throw error;
      }
    };

    const mergeDirectory = async (source: string, destination: string): Promise<void> => {
      if (!(await directoryExists(source))) return;
      if (!(await directoryExists(destination))) {
        await mkdir(destination, { recursive: true });
        createdDirectories.push(destination);
      }
      for (const entry of await readdir(source, { withFileTypes: true })) {
        const sourcePath = resolve(source, entry.name);
        const destinationPath = resolve(destination, entry.name);
        if (entry.isSymbolicLink()) throw new Error("人物资源目录包含不支持的符号链接，已停止合并以保护文件。 ");
        if (entry.isDirectory()) {
          if (!(await directoryExists(destinationPath))) {
            await mkdir(destinationPath, { recursive: true });
            createdDirectories.push(destinationPath);
          }
          await mergeDirectory(sourcePath, destinationPath);
          continue;
        }
        if (!entry.isFile()) continue;
        if (!(await exists(destinationPath))) {
          await copyFile(sourcePath, destinationPath);
          copiedFiles.push(destinationPath);
          continue;
        }
        // These readable snapshots are regenerated from the committed config.
        if (entry.name === "persona.json" || entry.name === "identity.json") continue;
        const [sourceBytes, destinationBytes] = await Promise.all([readFile(sourcePath), readFile(destinationPath)]);
        if (!sourceBytes.equals(destinationBytes)) throw new Error(`人物资源冲突：${destinationPath}`);
      }
    };

    const updateHistoryPersonaIDs = async (ids: Set<string>, newID: string, personaCreatedAt: string): Promise<void> => {
      const oldIDs = new Set([...ids].filter((id) => id !== newID));
      if (oldIDs.size === 0) return;
      const roots = [resolve(dirname(this.directory), "History"), resolve(dirname(this.directory), "Favorites")];
      const personaCreatedAtMs = Date.parse(personaCreatedAt);
      const scan = async (folder: string, depth: number): Promise<void> => {
        if (depth > 4 || !(await directoryExists(folder))) return;
        for (const entry of await readdir(folder, { withFileTypes: true })) {
          if (entry.isSymbolicLink()) continue;
          const item = resolve(folder, entry.name);
          if (entry.isDirectory()) {
            await scan(item, depth + 1);
            continue;
          }
          if (!entry.isFile() || entry.name !== "record.json") continue;
          const bytes = await readFile(item);
          let record: { voice?: unknown; createdAt?: unknown } & Record<string, unknown>;
          try { record = JSON.parse(bytes.toString("utf8")); }
          catch { continue; }
          if (typeof record.voice !== "string" || !oldIDs.has(record.voice)) continue;
          const recordCreatedAtMs = typeof record.createdAt === "string" ? Date.parse(record.createdAt) : Number.NaN;
          // History has no immutable persona lineage key yet. Only migrate a
          // record when its timestamp proves it could belong to this persona;
          // this avoids rewriting recordings that predate a reused ID.
          if (!Number.isFinite(recordCreatedAtMs) || !Number.isFinite(personaCreatedAtMs) || recordCreatedAtMs < personaCreatedAtMs) continue;
          const previousVoice = record.voice;
          record.voice = newID;
          const info = await lstat(item);
          const temporary = item + "." + randomUUID() + ".tmp";
          await writeFile(temporary, JSON.stringify(record) + "\n", { mode: info.mode & 0o777 });
          try { await rename(temporary, item); }
          catch (error) { await rm(temporary, { force: true }); throw error; }
          // Keep audio, scripts, original text and all other metadata intact.
          record.voice = previousVoice;
          historyEdits.push({ path: item, bytes, mode: info.mode & 0o777 });
        }
      };
      for (const root of roots) await scan(root, 0);
    };

    const rollback = async () => {
      for (const edit of historyEdits.reverse()) {
        const temporary = edit.path + "." + randomUUID() + ".tmp";
        await writeFile(temporary, edit.bytes, { mode: edit.mode });
        try { await rename(temporary, edit.path); }
        catch (error) { await rm(temporary, { force: true }); throw error; }
      }
      for (const file of copiedFiles.reverse()) await rm(file, { force: true });
      for (const directory of createdDirectories.reverse()) await rm(directory, { recursive: true, force: true });
      for (const item of moved.reverse()) {
        if (await exists(item.destination) && !(await exists(item.source))) await rename(item.destination, item.source);
      }
    };

    try {
      for (const item of renames) {
        const destination = this.path(`Avatars/${item.to}`);
        const destinationExists = await directoryExists(destination);
        const candidates = new Set<string>([item.from]);

        // Earlier versions copied assets on every rename. A timestamp alone
        // is not unique (different readers can share an imported timestamp),
        // so also require matching persona evidence before folding a folder in.
        for (const entry of await readdir(this.directory, { withFileTypes: true }).catch((error) => {
          if ((error as NodeJS.ErrnoException).code === "ENOENT") return [];
          throw error;
        })) {
          if (!entry.isDirectory() || !idPattern.test(entry.name) || entry.name === item.to || entry.name === item.from) continue;
          const manifestPath = this.path(`Avatars/${entry.name}/persona.json`);
          try {
            const manifest = JSON.parse(await readFile(manifestPath, "utf8")) as {
              id?: unknown;
              name?: unknown;
              createdAt?: unknown;
              avatarFile?: unknown;
              voice?: { identities?: Array<Record<string, unknown>> };
            };
            if (manifest.id !== entry.name || manifest.createdAt !== item.createdAt) continue;
            const signatures = new Set<string>();
            if (typeof manifest.avatarFile === "string") signatures.add(`avatar:${manifest.avatarFile.split("/").at(-1)}`);
            for (const identity of manifest.voice?.identities ?? []) {
              if (typeof identity.masterFile === "string") signatures.add(`master:${identity.masterFile.split("/").at(-1)}`);
              for (const key of ["flash31VoiceId", "flashVoiceId", "plusVoiceId"]) {
                if (typeof identity[key] === "string" && identity[key]) signatures.add(`provider:${identity[key]}`);
              }
              for (const key of ["flash31Voices", "flashVoices", "plusVoices"]) {
                const voices = identity[key];
                if (Array.isArray(voices)) for (const voice of voices) {
                  if (voice && typeof voice === "object" && "voiceId" in voice && typeof voice.voiceId === "string") signatures.add(`provider:${voice.voiceId}`);
                }
              }
            }
            const hasStrongIdentity = [...signatures].some((signature) =>
              (signature.startsWith("master:") || signature.startsWith("provider:")) && item.lineageSignatures.includes(signature));
            const matchingAvatarAndName = typeof manifest.name === "string" && item.lineageNames.includes(manifest.name)
              && [...signatures].some((signature) => signature.startsWith("avatar:") && item.lineageSignatures.includes(signature));
            if (hasStrongIdentity || matchingAvatarAndName) candidates.add(entry.name);
          } catch { /* A folder without a readable persona manifest is not an alias. */ }
        }

        const available = [] as string[];
        for (const id of candidates) {
          const source = this.path(`Avatars/${id}`);
          if (id !== item.to && await directoryExists(source)) available.push(source);
        }
        await updateHistoryPersonaIDs(candidates, item.to, item.createdAt);
        if (!destinationExists && available.length > 0) {
          const source = available.shift()!;
          await rename(source, destination);
          moved.push({ source, destination });
        }
        if (await directoryExists(destination)) {
          for (const source of available) {
            await mergeDirectory(source, destination);
            removeAfterCommit.add(source);
          }
        } else if (available.length > 0) {
          throw new Error(`无法准备人物资源目录：${destination}`);
        }
      }
    } catch (error) {
      await rollback();
      throw error;
    }

    return {
      commit: async () => {
        for (const source of removeAfterCommit) await rm(source, { recursive: true, force: true });
      },
      rollback,
    };
  }

  /** Immutable content names keep failed saves and older history references safe. */
  async put(personaId: string, area: string, extension: string, bytes: Buffer): Promise<string> {
    if (!idPattern.test(personaId)) throw new Error("非法人物 ID。");
    const digest = createHash("sha256").update(bytes).digest("hex");
    const reference = `Avatars/${personaId}/${area}/${digest}.${extension}`;
    const target = this.path(reference);
    try {
      const existing = await readFile(target);
      if (!existing.equals(bytes)) throw new Error("人物资源校验失败。");
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== "ENOENT") throw error;
      await this.atomicWrite(target, bytes);
    }
    return reference;
  }

  diskPersona(persona: Persona): Omit<Persona, "avatar"> {
    const { avatar: _inlineAvatar, ...saved } = structuredClone(persona);
    return saved;
  }

  /** Service-maintained readable snapshots; config.json remains the commit boundary. */
  async writeManifests(config: NarrasonConfig): Promise<void> {
    for (const persona of config.personas) {
      await this.atomicWrite(this.path(`Avatars/${persona.id}/persona.json`), `${JSON.stringify(this.diskPersona(persona), null, 2)}\n`);
      for (const identity of persona.voice.identities) {
        await this.atomicWrite(this.path(`Avatars/${persona.id}/voices/${identity.id}/identity.json`), `${JSON.stringify(identity, null, 2)}\n`);
      }
    }
  }

  static previewRevision(config: NarrasonConfig): string {
    return createHash("sha256").update(JSON.stringify({
      engine: config.engine, provider: config.provider, oralization: config.oralization,
      output: config.output, chunking: config.chunking,
    })).digest("hex");
  }

  /** Read-only Apple catalog. Publish only after config.json has committed. */
  async writeCatalog(config: NarrasonConfig): Promise<string> {
    const updatedAt = new Date().toISOString();
    await this.atomicWrite(resolve(this.directory, "catalog.json"), `${JSON.stringify({
      schemaVersion: 1,
      updatedAt,
      previewRevision: PersonaAssetStore.previewRevision(config),
      activePersonaId: config.activePersonaId,
      enabledModels: config.provider.enabledModels,
      personas: config.personas.map((persona) => this.diskPersona(persona)),
    }, null, 2)}\n`);
    return updatedAt;
  }

  private async atomicWrite(target: string, data: string | Buffer): Promise<void> {
    await mkdir(dirname(target), { recursive: true });
    const temporary = `${target}.${randomUUID()}.tmp`;
    await writeFile(temporary, data, { mode: 0o600 });
    await rename(temporary, target);
  }
}
