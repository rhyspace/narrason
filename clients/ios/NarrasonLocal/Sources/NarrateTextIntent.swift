import AppIntents

struct NarrateTextIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "现在读"
    static let description = IntentDescription("在本设备生成讲述并开始播放，无需打开 App。")
    static let openAppWhenRun = false

    @Parameter(title: "Text", description: "Text provided by Get Clipboard or another Shortcuts action.")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("现在读 \(\.$text)")
    }

    init() {}

    init(text: String) {
        self.text = text
    }

    func perform() async throws -> some IntentResult {
        // Returns once PCM playback starts; the manager owns the remaining stream.
        try await NarrationManager.shared.start(text: text)
        return .result()
    }
}
