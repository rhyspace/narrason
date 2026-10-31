import AppIntents

struct NarrateTextIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "Narrate with Narrason Local"
    static let description = IntentDescription("在本设备生成讲述并开始播放，无需打开 App。")
    static let openAppWhenRun = false

    @Parameter(title: "Text", description: "Text provided by Get Clipboard or another Shortcuts action.")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Narrate \(\.$text) with Narrason Local")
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
