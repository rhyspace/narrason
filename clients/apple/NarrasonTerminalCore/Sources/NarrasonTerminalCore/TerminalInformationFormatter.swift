import Foundation

public enum TerminalInformationFormatter {
    public static func characterCounts(
        statistics: TerminalTextStatistics?,
        pendingInputChars: Int?
    ) -> String {
        if let statistics, statistics.inputChars > 0 {
            return "\(statistics.inputChars) → \(statistics.oralizedChars) 字"
        }
        if let pendingInputChars, pendingInputChars > 0 {
            return "\(pendingInputChars) → — 字"
        }
        return "— → — 字"
    }

    public static func text(
        progress: TerminalProgress?,
        statistics: TerminalTextStatistics?,
        pendingInputChars: Int?,
        isGenerating: Bool
    ) -> String {
        let state: String
        if isGenerating, progress?.stage == "oralizing", let progress {
            state = "改写 \(progress.current)/\(progress.total)"
        } else if isGenerating {
            state = "等待改写"
        } else {
            state = "已完成"
        }
        guard let statistics, statistics.inputChars > 0 else {
            return "\(state) · " + (pendingInputChars.map { "原文 \($0) 字 · 等待口播稿" } ?? "等待文字")
        }
        let ratio = Double(statistics.oralizedChars) / Double(statistics.inputChars)
        return "\(state) · \(statistics.inputChars) → \(statistics.oralizedChars) 字 · 实际 \(String(format: "%.2f", ratio))×"
    }

    public static func voice(
        progress: TerminalProgress?,
        firstAudioMs: Int?,
        timings: TerminalTimings?,
        audioDuration: TimeInterval,
        isGenerating: Bool,
        isPlaying: Bool
    ) -> String {
        let state: String
        if isGenerating, let progress, progress.stage == "synthesizing" || progress.stage == "downloading" {
            state = progress.stage == "downloading" ? "接收 \(progress.current)/\(progress.total)" : "合成 \(progress.current)/\(progress.total)"
        } else if isGenerating {
            state = "等待语音"
        } else {
            state = isPlaying ? "播放中" : "已完成"
        }

        var parts: [String] = []
        if let firstAudioMs { parts.append("TTFA \(duration(firstAudioMs))") }
        else if isGenerating { parts.append("TTFA 等待中") }
        if let timings {
            if audioDuration > 0, timings.ttsMs > 0 {
                parts.append("RTF \(String(format: "%.2f", (Double(timings.ttsMs) / 1_000) / audioDuration))")
            }
            parts.append("总 \(duration(timings.totalMs))")
        } else if isGenerating, let elapsedMs = progress?.elapsedMs {
            parts.append("已用 \(duration(elapsedMs))")
        }
        return "\(state) · " + (parts.isEmpty ? "等待语音" : parts.joined(separator: " · "))
    }

    public static func duration(_ milliseconds: Int) -> String {
        if milliseconds < 1_000 { return "\(milliseconds)ms" }
        return String(format: "%.1fs", Double(milliseconds) / 1_000)
    }
}
