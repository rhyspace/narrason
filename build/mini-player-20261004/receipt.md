# Apple mini-player visibility — 2026-10-04

Started at the requested 03:00 Asia/Shanghai appointment.

Implemented one shared `TerminalMiniPlayerHost` in NarrasonTerminalCore. Both Apple application shells and the Mac popover use actual playback state. Paused, idle, stopped, finished, cancelled and failed playback hides the mini-player even if audio remains loaded. Hiding views does not stop or unload the platform-owned playback manager.

The Mac popover retains its app/start/resume/cancel action row without the character/time or seek rows while inactive. Main-window floating surfaces disappear completely. iOS retains its existing keyboard suppression. The current history recording's playback action now resumes/pause-toggles without reloading, matching Mac behavior; iOS list and Continue Listening playback artwork observes playback directly so its icon updates after hiding the mini-player.

Validation:
- macOS Release build succeeded. The only build warning was the existing ineffective `@preconcurrency` conformance on AudioPlayerController, which this task did not modify.
- Existing shared TerminalPlayerTests: 8 passed, zero failures.
- iPhone 17 Pro Max / iOS 26.5 build and run succeeded. Runtime snapshots show no floating player at idle, player controls present during playback, removed after pause, restored after selecting the same recording, and removed after Stop. Screenshots confirm resumed playback keeps its position.
- iPad Pro 11-inch (M5) / iPadOS 26.5 build and run succeeded. Native Device Hub actions verified playback -> pause/hide -> resume/show at 0:09 -> Settings while still playing at 0:16 -> Stop/hide. XcodeBuildMCP semantic tap delivery did not affect this landscape device; native Device Hub accessibility actions completed the check. No user history was deleted or regenerated.
- An independent Mac smoke program linked the built shared core and the unmodified real AudioPlayerController, using four seconds of silent PCM. Its observed floating host height was 116 during playback and 0 while idle, paused, naturally finished with audio still loaded, and stopped. The popover height changed between 116 for playback and 62 for the action row. Resume preserved the paused position (1.0 -> 1.22 seconds); replay after completion also restored the player. See macos-smoke.json and PNG renders.
- Generated an ad-hoc signed and strictly verified `Narrason.app` in this directory. This is the update package; the installed App and running `dist/Narrason.app` process were not replaced or restarted. Their in-memory drafts and playback were not touched. Real Mac application end-to-end and physical iPhone/iPad acceptance remain unverified.
- Reused the existing healthy localhost service and opened its settings preview at http://127.0.0.1:17831; did not restart the service or change its configuration.
- Updated AGENTS.md with the new durable interaction rule and preserved unrelated worktree changes. Scoped whitespace verification passed.

Artifacts in this directory include macOS/iOS build logs, shared test output, simulator snapshots/screenshots, the Mac smoke fixture and its results, and the signed Mac update package.
