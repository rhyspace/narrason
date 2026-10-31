import { mkdir, readFile, writeFile } from "node:fs/promises";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const contract = JSON.parse(await readFile(resolve(root, "terminal-contract.json"), "utf8"));
await mkdir(resolve(root, "../apple/NarrasonTerminalCore/Sources/NarrasonTerminalCore"), { recursive: true });
await mkdir(resolve(root, "typescript"), { recursive: true });

const swiftOptions = (options) => options
  .map(({ value, label }) => `TerminalChoice(value: ${Number(value).toFixed(1)}, label: "${label}")`)
  .join(", ");

const swift = `// Generated from clients/terminal-core/terminal-contract.json. Do not edit.
import Foundation

public struct TerminalChoice: Hashable, Sendable {
    public let value: Double
    public let label: String

    public init(value: Double, label: String) {
        self.value = value
        self.label = label
    }
}

public enum NarrasonTerminalContract {
    public static let protocolVersion = "${contract.protocolVersion}"
    public static let model = "${contract.model}"
    public static let streamPath = "${contract.streamPath}"
    public static let configurationPath = "${contract.configurationPath}"
    public static let healthPath = "${contract.healthPath}"
    public static let pauseTimeoutMs = ${contract.pauseTimeoutMs}
    public static let historySchemaVersion = ${contract.history.schemaVersion}
    public static let historyTimeZone = "${contract.history.timeZone}"
    public static let historyDateFormat = "${contract.history.dateFormat}"
    public static let avatarMaxCharacters = ${contract.personaAvatar.maxCharacters}
    public static let avatarMaxDimension = ${contract.personaAvatar.maxDimension}
    public static let avatarJPEGQuality = ${contract.personaAvatar.jpegQuality}
    public static let audioFormat = "${contract.audio.format}"
    public static let pcmChannels = ${contract.audio.channels}
    public static let pcmBytesPerSample = ${contract.audio.bytesPerSample}
    public static let defaultPersonaName = "${contract.defaultRequest.personaName}"
    public static let autoPersonaID = "${contract.autoPersona.id}"
    public static let autoPersonaName = "${contract.autoPersona.name}"
    public static let defaultSelectedPersonaID = "${contract.defaultSelection.persona}"
    public static let defaultSelectedCompression: Double? = ${contract.defaultSelection.compression === "auto" ? "nil" : Number(contract.defaultSelection.compression).toFixed(1)}
    public static let defaultSelectedSpeed: Double? = ${contract.defaultSelection.speed === "auto" ? "nil" : Number(contract.defaultSelection.speed).toFixed(1)}
    public static let automaticSettingName = "${contract.autoPersona.name}"
    public static let defaultCompression = ${Number(contract.defaultRequest.compression).toFixed(1)}
    public static let defaultSpeed = ${Number(contract.defaultRequest.speed).toFixed(1)}
    public static let compressionOptions = [${swiftOptions(contract.compressionOptions)}]
    public static let speedOptions = [${swiftOptions(contract.speedOptions)}]
    public static let macOSTerminalID = "${contract.terminals.macOS}"
    public static let iOSTerminalID = "${contract.terminals.iOS}"

    public static func nearestCompression(to value: Double) -> Double {
        nearest(to: value, in: compressionOptions, fallback: defaultCompression)
    }

    public static func nearestSpeed(to value: Double) -> Double {
        nearest(to: value, in: speedOptions, fallback: defaultSpeed)
    }

    public static func compressionLabel(_ value: Double) -> String {
        optionLabel(value, in: compressionOptions) ?? String(format: "%.1f", value)
    }

    public static func speedLabel(_ value: Double) -> String {
        optionLabel(value, in: speedOptions) ?? String(format: "%.1f", value)
    }

    private static func nearest(to value: Double, in options: [TerminalChoice], fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return options.min(by: { abs($0.value - value) < abs($1.value - value) })?.value ?? fallback
    }

    private static func optionLabel(_ value: Double, in options: [TerminalChoice]) -> String? {
        options.first(where: { abs($0.value - value) < 0.000_1 })?.label
    }
}
`;

const typescript = `// Generated from clients/terminal-core/terminal-contract.json. Do not edit.
export interface TerminalChoice { readonly value: number; readonly label: string }

export const TERMINAL_CONTRACT = ${JSON.stringify(contract, null, 2)} as const;
export const COMPRESSION_OPTIONS: readonly TerminalChoice[] = TERMINAL_CONTRACT.compressionOptions;
export const SPEED_OPTIONS: readonly TerminalChoice[] = TERMINAL_CONTRACT.speedOptions;

export function nearestChoice(value: number | undefined, options: readonly TerminalChoice[], fallback: number): number {
  if (value === undefined || !Number.isFinite(value)) return fallback;
  return options.reduce((closest, candidate) => Math.abs(candidate.value - value) < Math.abs(closest - value) ? candidate.value : closest, fallback);
}

export function choiceLabel(value: number, options: readonly TerminalChoice[]): string {
  return options.find((option) => Math.abs(option.value - value) < 0.0001)?.label ?? value.toFixed(1);
}
`;

await writeFile(resolve(root, "../apple/NarrasonTerminalCore/Sources/NarrasonTerminalCore/TerminalContract.generated.swift"), swift);
await writeFile(resolve(root, "typescript/terminal-contract.generated.ts"), typescript);

await writeFile(resolve(root, "../../engine/terminal-avatar-contract.generated.ts"), `// Generated from clients/terminal-core/terminal-contract.json. Do not edit.\nexport const PERSONA_AVATAR_CONTRACT = ${JSON.stringify(contract.personaAvatar, null, 2)} as const;\n`);
