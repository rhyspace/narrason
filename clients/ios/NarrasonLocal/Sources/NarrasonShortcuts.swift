import AppIntents

struct NarrasonShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NarrateTextIntent(),
            phrases: [
                "Narrate with \(.applicationName)",
                "Read this with \(.applicationName)",
            ],
            shortTitle: "现在读",
            systemImageName: "waveform"
        )
    }
}
