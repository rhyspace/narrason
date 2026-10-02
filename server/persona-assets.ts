import { createHash, randomUUID } from "node:crypto";
import { mkdir, readFile, rename, writeFile } from "node:fs/promises";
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

  private async atomicWrite(target: string, data: string | Buffer): Promise<void> {
    await mkdir(dirname(target), { recursive: true });
    const temporary = `${target}.${randomUUID()}.tmp`;
    await writeFile(temporary, data, { mode: 0o600 });
    await rename(temporary, target);
  }
}
