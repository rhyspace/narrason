# Recheck after user restarted — 2026-10-03

The previous report overstated the default-interpolation change as the complete explanation. The user restarted and still saw soft avatars. The application process now runs `/Applications/Narrason.app/Contents/MacOS/NarrasonMenuBar`, and its binary matches the prior fix (`1c12593c4d788f840b34bffe7f7f1b15dc3fdaaadb4dc79e195d7de7ca0f3478`).

All six current reader-cache avatars are 1024×1024. The zhuoke cached bytes match the 1024px workspace artwork. No stale 256px avatar was found in that configuration snapshot.

`system_profiler SPDisplaysDataType -json` reports one current display:

- Name: Laser Proj
- Main display: yes
- Logical resolution: 1280×960 @ 50Hz
- Physical pixel resolution: 1280×960
- Mirroring: off

The user explicitly confirmed the observed soft avatars are on Laser Proj. Equal logical and physical resolution indicates the current 1× display path. The Mac reader directory uses 36pt avatars and compact history rows use 54pt avatars: they have just 36×36 and 54×54 backing pixels here. The enlarged preview has 480×480 pixels. The full-body portrait's face occupies only part of each small avatar, further limiting facial detail. Retina iOS devices render a point with a 2× or 3× linear pixel scale.

Native AppKit `NSHostingView` bitmap renders at 36/54/104pt were compared using the same cached avatar. High-quality NSImage and direct full-resolution CGImage render paths produced identical PNG hashes at each size. Switching the decoder to CGImage did not reveal a lost-resolution bug in this reproduction. Explicit pre-downsampling produces a slightly different filter result but cannot restore detail beyond the output pixel grid; no speculative renderer replacement was made.

Conclusion: the confirmed low-resolution 1× display is a substantial, directly supported explanation for the Mac/iOS difference. The previous interpolation patch improves some reductions, but cannot overcome the available pixel grid. There is no evidence here of screen damage, and optical focus/physical projection quality was not tested. A live window screenshot remains unavailable because Computer Use reports `Sky Computer Use native pipe closed before response`.

[Apple UIScreen scale documentation](https://developer.apple.com/documentation/uikit/uiscreen/scale) and [NSScreen backing scale documentation](https://developer.apple.com/documentation/appkit/nsscreen/backingscalefactor).
