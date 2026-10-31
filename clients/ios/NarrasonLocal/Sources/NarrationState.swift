import Foundation

enum NarrationState: Equatable, Sendable {
    case idle
    case connecting
    case submitted
    case processing
    case generatingAudio
    case audioReady
    case playing
    case finished
    case failed(String)

    var label: String {
        switch self {
        case .idle: "等待讲述"
        case .connecting: "正在连接…"
        case .submitted, .processing: "正在准备口播稿…"
        case .generatingAudio: "正在生成语音…"
        case .audioReady: "等待音频…"
        case .playing: "播放中"
        case .finished: "已完成"
        case .failed: "生成失败"
        }
    }
}
