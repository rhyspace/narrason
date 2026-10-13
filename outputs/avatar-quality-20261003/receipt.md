# Avatar quality upload — 2026-10-03

Six active avatars were saved through the live service with a revision check. Only avatar/avatarFile changed; persona order, default, prompts, sound identities and Voice IDs were verified unchanged. No cloud voices were deleted.

| Persona | Resolution | Encoding | Bytes |
|---|---|---|---|
| 毛晓彤 (`maoxt`) | 256 × 256 | PNG lossless from current JPEG pixels | 59827 |
| 李易 (`liyi`) | 1024 × 1024 | JPEG quality 95, chroma 4:4:4 | 223993 |
| 风中狼 (`wolfi`) | 256 × 256 | PNG lossless from current JPEG pixels | 65166 |
| 卓克 (`zhuoke`) | 1024 × 1024 | JPEG quality 95, chroma 4:4:4 | 228139 |
| 小Lin (`xiaolinshuo`) | 1024 × 1024 | JPEG quality 95, chroma 4:4:4 | 263686 |
| 罗振宇 (`luozhenyu`) | 1024 × 1024 | JPEG quality 95, chroma 4:4:4 | 250209 |

The four 1024-pixel avatars came from matched 1254-pixel approved source artwork. Mao Xiaotong and Wolfi had only their current 256-pixel JPEGs; these were decoded once and saved as PNG without enlargement or additional loss. Missing source detail cannot be recovered this way.

Previous artwork, live configuration snapshots, upload manifest and web screenshot are retained here. New avatars are immutable content-addressed files under the service-managed iCloud Narrason/Avatars/<persona ID>/avatar/ directories. Matching workspace copies were saved.

Web and Apple imports now use the shared 1024-pixel / JPEG 0.95 settings and 2,000,000-character data-URI limit. Configuration PUT permits up to 32 MiB; speech requests keep the previous limit. Older Apple binaries impose a 100,000-character limit, so they must be updated before displaying the four larger avatars. The currently running Mac App was left open to preserve an unrelated unsaved Xiaolin sound draft.


Validation: TypeScript check and production build passed; persona-asset/Sites checks passed (7 tests), targeted Apple player tests passed (8 tests), Mac release build/signature verification passed, and iOS Simulator generic build passed. The installed Mac binary matches the newly built version. The running Mac process was intentionally not restarted to preserve its unsaved draft; iOS was built but not installed on a physical device.


Follow-up: The user resent both missing originals. `source-reupload/receipt.md` records the second upload; both are now 1024 × 1024 JPEG quality 95. The earlier missing-source limitation is resolved. All six current avatars now derive from high-resolution originals.
