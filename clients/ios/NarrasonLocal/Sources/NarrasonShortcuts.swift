import AppIntents

struct NarrasonShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NarrateTextIntent(),
            phrases: [
                "Narrate with \(.applicationName)",
                "Read this with \(.applicationName)",
            ],
            shortTitle: "Narrate with Narrason",
            systemImageName: "waveform"
        )
    }
}
