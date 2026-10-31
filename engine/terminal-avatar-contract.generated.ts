// Generated from clients/terminal-core/terminal-contract.json. Do not edit.
export const PERSONA_AVATAR_CONTRACT = {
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
} as const;
