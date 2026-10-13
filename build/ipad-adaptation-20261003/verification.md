# Narrason iPad adaptation

2026-10-03. The existing universal Narrason target remains `com.narrason.ios`, with iPhone and iPad device families. No changes to narration generation, storage or the Obsidian client.

## Implementation

- Shared application shell: sidebar when horizontal size class is regular and available width is at least 1,000 points; top navigation otherwise.
- Podcast library: list/detail when its available width is at least 900 points in regular size class. Smaller widths use a navigation stack. Selected recording and original/script selection survive rotation; explicit Back clears the open detail.
- Shared reader editor: directory/editor panes when available width is at least 720 points in regular size class; native directory-to-editor navigation otherwise. The existing reader model and drafts are reused.
- Settings content is limited to 820 points, reading content to 760 points. The floating player remains owned by the shared shell.
- `project.yml` now matches the existing Xcode device-family setting (`1,2`), so regenerating the project retains iPad support.

Adaptation uses the actual window width in addition to [SwiftUI's horizontal size class](https://developer.apple.com/documentation/swiftui/environmentvalues/horizontalsizeclass), which also reflects iPad multitasking layouts.

## Verified

- iPad Pro 11-inch (M5), iOS 26.5: final build, install and launch succeeded, without compiler warnings or errors.
- Landscape: application sidebar, selectable podcast list and adjacent Markdown/oralized-text detail. Selected-row highlight appears.
- Portrait: top navigation, stack recording detail and side-by-side reader directory/editor.
- Opened a test recording, played its silent PCM, and switched to readers: playback time continued advancing from 0:02 to 0:15 with the floating player visible.
- Switched original/script, rotated landscape to portrait: same recording and script selection were retained. Rechecked after final navigation cleanup.
- iPhone 17 Pro Max, iOS 26.5: build/install/launch and screenshot check succeeded; compact single-column library and three top destinations retained.
- macOS companion build succeeded with writable temporary Swift/Clang caches, confirming shared shell/editor changes compile on Mac. Existing AVAudioPlayerDelegate warning remains.
- `git diff --check` passed.

Screenshots: `ipad-landscape-library.jpg`, `ipad-portrait-script.jpg`. Three synthetic, silent test records were created only inside the dedicated iPad simulator's Application Support directory. No real recording library was cleaned or rewritten; no reader configuration was saved.

## Limits

No physical iPad installation or touch/audio acceptance was performed. Real Stage Manager/Split View window resizing and cross-device iCloud synchronization were not exercised. The layout responds to available width and size class; those real-device scenarios remain separate acceptance checks.

The simulator initially had its touch input shadowed by Xcode Device Hub. `serve-sim repair-input` restored that dedicated simulator's legacy input channel; 150 ms touch down/up events then verified interactions. The native App is mirrored by serve-sim at http://localhost:3200.
