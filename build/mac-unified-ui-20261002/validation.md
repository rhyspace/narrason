# Native Mac application validation — 2026-10-02

The reader page is now entirely SwiftUI/AppKit. No WebKit import, WKWebView, HTML editor, JavaScript bridge or ReaderEditor bundle remains in the Mac client. Shared Swift configuration values preserve unknown service fields. The shared API service handles save, upload, template playback, separate Flash/Plus cloning, bounded clone previews and complete persona preview. Mac owns file panels, square avatar conversion, draft retention, progress/error feedback and preview playback.

The destinations are 播客库 / 朗读者 / 设置项. App restart and quit are icon-only controls at top right. The settings bottom actions and client persona summary are removed. AppKit owns one resizable, remembered window and native menus; the settings menu routes to that window rather than creating an empty SwiftUI Settings scene. The shared player floats above the page with native material/glass and a shadow; scrollable content has bottom clearance.

Verified:
- Final Mac package tests: 5/5 pass (`native-mac-tests.log`).
- Shared reader, transport and player tests: 14/14 pass (`native-core-tests.log`). These test preservation of unknown configuration fields, distinct voice IDs, ID/tag/default/numeric validation, new sound defaults, fresh-global merge, concurrent reader edit rejection, template upload/master retrieval, clone normalization and 30-second enrollment limit, and audio preview response forwarding. The API tests use an injected URLSession mock and do not create provider voices.
- TypeScript check: pass (`native-web-check.log`). Web build and Sites tests also passed during native migration; protected Sites files are unchanged.
- Final release build, signing and strict verification: pass (`native-release-build.log`).
- Installed native build opened the Narrason window with 播客库 selected and loaded existing history.
- Live native reader UI loaded all five existing readers, avatars and tags, including Mao Xiaotong's saved 助理 tag. The Li Yi temperature, speed and volume edits were saved through the old editor before the initial native update.
- Live native sound inspector showed the existing master and independent completed Flash/Plus clones, normalization switch, random sample and current-sound marker. Its accessibility tree consists of native lists, fields, buttons and checkboxes, with no HTML content node.
- A live native window screenshot confirmed the rounded player floats over the reader page rather than occupying an opaque full-width footer. Existing paused playback position survived tab navigation.

Limits:
- No existing master was replaced and no provider clone was regenerated for this UI migration. Clone and upload contracts are covered with mocks; provider behavior remains in the existing service.
- The UI automation helper itself crashed while reading the expression inspector. No complete post-update automated field/file-panel interaction pass was possible. This is separate from the passing app compilation and test results.
- The final app-menu/empty-settings fix is installed while preserving the user's running native window; it takes effect on the next App launch.
- The earlier full shared-core run had one pre-existing history-folder import failure removing a nonexistent pending directory. This task's final checks target the affected reader/transport/player APIs rather than claiming the full suite passes.
- iOS screens and the managed server lifecycle are unchanged by this native UI work.


## Menu-bar mini-player correction

The menu-bar icon, launch and Finder reopen now show/toggle a transient native NSPopover, not the full window. The popover contains only the compact shared player. Its artwork starts the latest clipboard narration or cancels generation; idle/stopped/completed artwork is the supplied App mark, while an active or paused recording uses the resolved persona avatar. The stop action resets Mac identity immediately and cancellation checks prevent late metadata/audio from restoring it. The playback/replay controls remain independent from the cover trigger. A native app-entry icon immediately right of the cover opens the main library and carries the colored server-connection dot with hover/accessibility status. Main App navigation and popover closure share the same model and do not stop playback. Shared-player customization is optional and retains the existing initializer used by iOS; no iOS screen edits were made.

Checks: Mac tests 5/5; targeted shared reader/transport/player tests 14/14; release build and signing pass. Native UI automation remains unavailable because the helper crashes before returning current app state. The updated app bundle is installed while preserving the running window/drafts; the new menu-bar behavior takes effect on the next App restart. New popover interaction/appearance has not been manually accepted during this run.


## Player metadata row

The shared Apple player now shows only reader name in the upper subtitle. The lower metadata row uses equal flexible outside columns for counts and playback time, with effective compression/speed centered between them. Mac popover, Mac floating player and iOS floating player consume the same implementation. The combined identity formatter is retained for other consumers. Seven existing player tests pass. Mac release/signature verification and generic iOS Simulator build both succeed (`metadata-row-core-tests.log`, `metadata-row-mac-build.log`, `metadata-row-ios-build.log`). Mac installed bundle was updated without forcing termination of the user's current window. Physical iPhone installation and new runtime visual acceptance were not performed.
