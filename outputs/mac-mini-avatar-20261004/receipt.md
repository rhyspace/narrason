# Mac mini-player reader avatar fix — 2026-10-04

Final behavior: the main artwork slot shows the Narrason App mark while inactive or awaiting reader selection, switches to the resolved reader avatar during narration/history replay, and returns to the App mark after stop/completion even when a recording remains loaded. No avatar appears beside the reader name. The connection badge remains at the same bottom-right position for both artwork types. Both Mac hosts reuse `MacNarrationPlayer` and the shared identity/avatar resolver.

Validation:
- 9 `TerminalPlayerTests` passed, including inactive retained identity and replay coverage.
- Mac release build passed.
- Eight native SwiftUI render cases passed; manually inspected primary-slot avatar and idle App mark, both with the green badge.
- Updated and verified `/Applications/Narrason.app` and `dist/Narrason.app`. Installed executable matches the verified package: SHA-256 `42c046b2a7ecba76ed0b36756d00ebb1a3c68a9f3e93e81142a1a41bdf33ccee`.
- Restarted via the normal App quit/reopen path; the new process began at 21:15:48 Asia/Shanghai.
- Live desktop inspection confirmed the idle popover App mark with green badge, then history playback confirmed the main-window mini-player's resolved reader avatar in the primary artwork slot, with green badge and no duplicate avatar beside the name.
- Subsequent desktop state changed through user interaction and showed inactive playback with the floating player hidden; further UI actions were stopped to avoid interfering with the user.

Preserved the pre-task bundle as `Narrason-before.app`. No service restart or service configuration change occurred.
