# macOS avatar clarity — 2026-10-03

> Follow-up: the first explanation was incomplete. After restart, the user still saw soft avatars. The confirmed Laser Proj display is 1280×960 at 1×; see `recheck/README.md` for current display, cache and AppKit-render evidence. The interpolation change does not overcome low pixel density.

The shared `TerminalPersonaAvatar` decoded the full avatar data, but macOS used SwiftUI's default image interpolation while reducing the NSImage to list sizes. The same 1024×1024 source rendered visibly softer with that default than with `.interpolation(.high)`. The reader's enlarged preview uses the same original data at 480pt, where the reduction is much smaller. iOS uses its separate UIImage branch.

Fix: specify high-quality interpolation for macOS persona avatars and the small App mark in the shared component. Preserve data, layout, circular clipping, and the iOS branch. This covers the reader directory/editor, history rows, Continue Listening, recording details, and player artwork through their existing shared component.

Validation:

- `npm run build:menubar`: release build and package signature verification passed.
- `TerminalPlayerTests`: 8 passed.
- `verify-render.swift` links the actual compiled `NarrasonTerminalCore`, verifies original bytes survive decoding, and renders 36/40/52/64/104pt at 1×/2×. All 10 match high-quality reference pixels exactly; 9 differ from the old interpolation, with 64pt at 2× already identical. See `render-verification.log` and `verified-*.png`.
- Full core suite: 33 of 35 passed. Existing history/cache changes leave two failures: statistics creates `.client-cache`, and selected-folder import attempts to remove an absent `.pending-*` path. Neither failure touches avatar rendering.
- Build also required assigning the already-declared `cacheRoot` argument to its stored property in `TerminalReaderEditorModel`; its initializer was otherwise uncompilable in the current workspace. Other existing edits were preserved.

The updated application was copied to `/Applications/Narrason.app`. Installed and built executables have SHA-256 `1c12593c4d788f840b34bffe7f7f1b15dc3fdaaadb4dc79e195d7de7ca0f3478`; installed signature verification passed. Previous bundle retained as `Narrason-before.app` in this directory.

The existing App process was left running. Native UI automation initially captured the library, then lost its connection (`Sky Computer Use native pipe closed before response`) even after resetting the session. Unsaved reader draft status could therefore not be checked; no forced quit, draft save/discard, or server restart was performed. The fix takes effect after the next normal App restart. A live after-update screenshot is unverified; the after images are offscreen renders of the actual component.

API reference: [Apple Image interpolation](https://developer.apple.com/documentation/swiftui/image/interpolation(_:)).
