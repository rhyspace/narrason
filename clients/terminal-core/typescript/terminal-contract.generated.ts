// Generated from clients/terminal-core/terminal-contract.json. Do not edit.
export interface TerminalChoice { readonly value: number; readonly label: string }

export const TERMINAL_CONTRACT = {
  "name": "NarrasonTerminalCore",
  "protocolVersion": "terminal-v1",
  "model": "narrason-auto",
  "autoPersona": {
    "id": "auto",
    "name": "自动"
  },
  "defaultSelection": {
    "persona": "auto",
    "compression": "auto",
    "speed": "auto"
  },
  "streamPath": "/v1/audio/speech/ws",
  "configurationPath": "/api/config",
  "healthPath": "/health",
  "pauseTimeoutMs": 300000,
  "cancellationReasons": [
    "user_cancelled",
    "pause_timeout",
    "superseded",
    "client_disconnected"
  ],
  "audio": {
    "format": "pcm",
    "sampleType": "int16-le",
    "channels": 1,
    "bytesPerSample": 2
  },
  "defaultRequest": {
    "personaName": "李易",
    "compression": 0.6,
    "speed": 1.1
  },
  "compressionOptions": [
    {
      "value": 0.2,
      "label": "0.2"
    },
    {
      "value": 0.4,
      "label": "0.4"
    },
    {
      "value": 0.6,
      "label": "0.6"
    },
    {
      "value": 0.8,
      "label": "0.8"
    },
    {
      "value": 1,
      "label": "1.0"
    },
    {
      "value": 1.2,
      "label": "1.2"
    }
  ],
  "speedOptions": [
    {
      "value": 0.8,
      "label": "0.8"
    },
    {
      "value": 1,
      "label": "1"
    },
    {
      "value": 1.1,
      "label": "1.1"
    },
    {
      "value": 1.2,
      "label": "1.2"
    },
    {
      "value": 1.3,
      "label": "1.3"
    },
    {
      "value": 1.5,
      "label": "1.5"
    },
    {
      "value": 2,
      "label": "2.0"
    }
  ],
  "terminals": {
    "macOS": "macos-menubar",
    "iOS": "ios-app",
    "obsidian": "obsidian-plugin"
  },
  "personaAvatar": {
    "field": "avatar",
    "encoding": "data-uri",
    "formats": [
      "jpeg",
      "png",
      "webp"
    ],
    "maxCharacters": 2000000,
    "fallback": "persona-initial",
    "historyResolution": "record.voice -> configuration.personas.id",
    "maxDimension": 1024,
    "jpegQuality": 0.95
  },
  "playbackIdentity": {
    "event": "metadata",
    "fields": [
      "persona",
      "effective_compression",
      "effective_speed"
    ],
    "timing": "after persona resolution, before the first binary audio frame",
    "pendingArtwork": "app-icon",
    "resolution": "persona -> configuration.personas.id"
  },
  "history": {
    "schemaVersion": 1,
    "timeZone": "Asia/Shanghai",
    "dateFormat": "yyyy-MM-dd_HH-mm-ss",
    "packageNaming": "date_time_uuid"
  }
} as const;
export const COMPRESSION_OPTIONS: readonly TerminalChoice[] = TERMINAL_CONTRACT.compressionOptions;
export const SPEED_OPTIONS: readonly TerminalChoice[] = TERMINAL_CONTRACT.speedOptions;

export function nearestChoice(value: number | undefined, options: readonly TerminalChoice[], fallback: number): number {
  if (value === undefined || !Number.isFinite(value)) return fallback;
  return options.reduce((closest, candidate) => Math.abs(candidate.value - value) < Math.abs(closest - value) ? candidate.value : closest, fallback);
}

export function choiceLabel(value: number, options: readonly TerminalChoice[]): string {
  return options.find((option) => Math.abs(option.value - value) < 0.0001)?.label ?? value.toFixed(1);
}
