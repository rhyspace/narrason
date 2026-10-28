# Mac Control Center verification

- Installed host and extension build: 6.
- Labels: 现在听 / 稍后听. Existing control kind identifiers retained.
- Native rendering at 24-point font: both custom glyphs have 24×24 visible pixels; the system timer has 24×24 visible pixels. No forced image frame is used.
- `tests/apple-control-symbol-size.swift` and packaged control/action/asset/signature checks passed against `/Applications/Narrason.app`.
- After unregistering the old extension and restarting WidgetKit's directory service, the Control Center host requested a fresh descriptor query at 2026-10-22 09:06:17. The system returned 2 controls, including `narrateClipboard` and `saveClipboardForLater`. See system-discovery.txt.
- iOS full unsigned compilation passed with the same symbol assets and labels; no device installation in this revision.
