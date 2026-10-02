import {
  choiceLabel,
  COMPRESSION_OPTIONS,
  nearestChoice,
  SPEED_OPTIONS,
  TERMINAL_CONTRACT,
} from "./terminal-contract.generated";

export { choiceLabel, COMPRESSION_OPTIONS, nearestChoice, SPEED_OPTIONS, TERMINAL_CONTRACT };

export interface TerminalPersonaChoice {
  id: string;
  name: string;
}

export interface TerminalPersonaConfiguration extends TerminalPersonaChoice {
  avatar?: string;
  tags?: string[];
  language?: { targetRatio?: number };
  voice?: { speed?: number; activeIdentityId?: string; identities?: { id: string; name: string }[] };
}

export function personaSummary(persona: TerminalPersonaConfiguration, activePersonaId: string) {
  return {
    id: persona.id,
    name: persona.name,
    avatar: persona.avatar,
    isDefault: persona.id === activePersonaId,
    tags: persona.tags ?? [],
    compression: persona.language?.targetRatio,
    speed: persona.voice?.speed,
    voiceName: persona.voice?.identities?.find(identity => identity.id === persona.voice?.activeIdentityId)?.name,
  };
}

export const DEFAULT_COMPRESSION_RATIO = TERMINAL_CONTRACT.defaultRequest.compression;
export const DEFAULT_SPEED = TERMINAL_CONTRACT.defaultRequest.speed;
export const AUTO_PERSONA_ID = TERMINAL_CONTRACT.autoPersona.id;
export const AUTO_PERSONA_NAME = TERMINAL_CONTRACT.autoPersona.name;
export const DEFAULT_PERSONA_ID = TERMINAL_CONTRACT.defaultSelection.persona;
export const DEFAULT_SELECTED_COMPRESSION: number | null = TERMINAL_CONTRACT.defaultSelection.compression === "auto" ? null : Number(TERMINAL_CONTRACT.defaultSelection.compression);
export const DEFAULT_SELECTED_SPEED: number | null = TERMINAL_CONTRACT.defaultSelection.speed === "auto" ? null : Number(TERMINAL_CONTRACT.defaultSelection.speed);

export function defaultPersonaID(personas: readonly TerminalPersonaChoice[], activePersonaId: string | undefined): string {
  const preferred = personas.find((persona) => persona.name.trim() === TERMINAL_CONTRACT.defaultRequest.personaName);
  if (preferred) return preferred.id;
  const active = personas.find((persona) => persona.id === activePersonaId);
  return active?.id ?? personas[0]?.id ?? "";
}

export interface TerminalTextStatistics {
  inputChars: number;
  oralizedChars: number;
  targetRatio: number;
}

export interface TerminalTimings {
  queueWaitMs: number;
  prepareMs: number;
  oralizeMs: number;
  ttsMs: number;
  downloadMs: number;
  mergeMs: number;
  totalMs: number;
  segments: number;
}

export interface TerminalProgress {
  stage: string;
  current: number;
  total: number;
  elapsedMs: number;
  textStats?: TerminalTextStatistics;
}

export interface TerminalStreamMessage {
  type?: string;
  format?: string;
  sample_rate?: number;
  stage?: string;
  current?: number;
  total?: number;
  elapsedMs?: number;
  textStats?: TerminalTextStatistics;
  text_stats?: TerminalTextStatistics;
  display_title?: string;
  persona?: string;
  effective_speed?: number;
  effective_compression?: number;
  timings?: TerminalTimings;
  text?: string;
  error?: { message?: string };
}

export function buildSpeechRequest(input: string, personaId: string, speed: number | null, ratio: number | null) {
  return {
    model: TERMINAL_CONTRACT.model,
    input,
    voice: personaId,
    response_format: TERMINAL_CONTRACT.audio.format,
    ...(speed === null ? {} : { speed }),
    ...(ratio === null ? {} : { oralization_ratio: ratio }),
    terminal_id: TERMINAL_CONTRACT.terminals.obsidian,
  };
}

export function streamURL(serviceAddress: string): string {
  const url = new URL(serviceAddress);
  url.protocol = url.protocol === "https:" || url.protocol === "wss:" ? "wss:" : "ws:";
  url.pathname = TERMINAL_CONTRACT.streamPath;
  url.search = "";
  url.hash = "";
  return url.toString();
}

export class PCM16StreamModel {
  private pendingByte: number | null = null;
  private totalSamples = 0;

  constructor(readonly sampleRate: number) {
    if (!Number.isFinite(sampleRate) || sampleRate <= 0) throw new Error("PCM 采样率无效。");
  }

  append(bytes: ArrayBuffer): Float32Array {
    const incoming = new Uint8Array(bytes);
    const combined = new Uint8Array(incoming.byteLength + (this.pendingByte === null ? 0 : 1));
    let offset = 0;
    if (this.pendingByte !== null) {
      combined[0] = this.pendingByte;
      this.pendingByte = null;
      offset = 1;
    }
    combined.set(incoming, offset);
    const usableLength = combined.byteLength - (combined.byteLength % TERMINAL_CONTRACT.audio.bytesPerSample);
    if (usableLength < combined.byteLength) this.pendingByte = combined[combined.byteLength - 1];
    const view = new DataView(combined.buffer, combined.byteOffset, usableLength);
    const samples = new Float32Array(usableLength / TERMINAL_CONTRACT.audio.bytesPerSample);
    for (let index = 0; index < samples.length; index += 1) samples[index] = view.getInt16(index * 2, true) / 32768;
    this.totalSamples += samples.length;
    return samples;
  }

  finish(): void {
    this.pendingByte = null;
  }

  get duration(): number {
    return this.totalSamples / this.sampleRate;
  }

  get samples(): number {
    return this.totalSamples;
  }
}

export class TerminalRunInformation {
  inputChars: number | undefined;
  displayTitle: string | undefined;
  progress: TerminalProgress | undefined;
  statistics: TerminalTextStatistics | undefined;

  begin(inputChars: number): void {
    this.inputChars = inputChars;
    this.progress = undefined;
    this.statistics = undefined;
    this.displayTitle = undefined;
  }

  complete(message: TerminalStreamMessage): void {
    this.statistics = message.text_stats ?? message.textStats ?? this.progress?.textStats;
    this.displayTitle = message.display_title;
  }

  characterCounts(): string {
    const stats = this.statistics ?? this.progress?.textStats;
    if (stats?.inputChars) return `${stats.inputChars} → ${stats.oralizedChars} 字`;
    if (this.inputChars) return `${this.inputChars} → — 字`;
    return "— → — 字";
  }
}

/** Local history stores the received PCM unchanged, with a separate script. */
export interface TerminalHistoryEntry {
  formatVersion?: number;
  id: string;
  createdAt: string;
  title: string;
  script: string;
  sampleRate: number;
  voice: string;
  speed: number;
  compression: number;
  inputChars: number;
  statistics?: TerminalTextStatistics;
}

export class TerminalHistoryCapture {
  sampleRate = 0;
  script = "";
  title = "";
  private chunks: Uint8Array[] = [];
  append(data: ArrayBuffer): void { this.chunks.push(new Uint8Array(data.slice(0))); }
  finish(): ArrayBuffer {
    const count = this.chunks.reduce((sum, chunk) => sum + chunk.length, 0);
    if (this.sampleRate <= 0 || count === 0 || count % 2 !== 0) throw new Error("历史音频不完整");
    const pcm = new Uint8Array(count);
    let offset = 0;
    for (const chunk of this.chunks) { pcm.set(chunk, offset); offset += chunk.length; }
    this.chunks = [];
    return pcm.buffer;
  }
}

/** Stable Beijing-time names; the UUID remains the recording identity. */
export function historyPackageName(entry: TerminalHistoryEntry): string {
  if (!/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(entry.id)) throw new Error("非法历史 ID");
  const date = new Date(entry.createdAt);
  if (!Number.isFinite(date.getTime())) throw new Error("非法历史日期");
  const formatter = new Intl.DateTimeFormat("en-GB", {
    timeZone: TERMINAL_CONTRACT.history.timeZone, year: "numeric", month: "2-digit", day: "2-digit",
    hour: "2-digit", minute: "2-digit", second: "2-digit", hourCycle: "h23",
  });
  const parts = Object.fromEntries(formatter.formatToParts(date).map(part => [part.type, part.value]));
  return `${parts.year}-${parts.month}-${parts.day}_${parts.hour}-${parts.minute}-${parts.second}_${entry.id.toLowerCase()}`;
}
