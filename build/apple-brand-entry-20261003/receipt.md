# Apple brand and player entry — 2026-10-03

The Mac player uses the fixed Narrason App mark to open the main window. The separate macwindow button is removed. Idle Play starts clipboard narration; loaded Play pauses/resumes; Stop stops playback or cancels generation. The mark is 38pt, Play is 34pt and Stop has a 28×34pt hit area with a 12pt glyph. Both Mac player hosts are 320pt wide.

A shared 9pt bottom-right App-mark badge maps configured connections to green, checking/connecting/restarting/incomplete configuration to orange, and disconnected/unavailable/disabled to red. iOS takes configuration readiness from the existing health response. The iOS narrow-window brand and three 15pt navigation items now share one row; the existing wide iPad sidebar remains.

Validation:
- Mac Release build completed. Packaged, ad-hoc signed and verified the app; installed at /Applications/Narrason.app. Installed executable SHA-256 matches the staged executable: dc0213a607371d97f86fde2ecf84a578debf2e3dd61dfc959a79df3a76f8645d.
- Checked the old reader editor's disabled 已保存 control before exiting the old app; did not save or discard any reader draft. Previous app is retained as Narrason-before.app.
- Native Mac player screenshot verified the fixed brand mark, enlarged green badge, larger controls and narrower player. Clicking its brand mark opens the library window. No narration was generated from the user's clipboard during verification.
- iOS XcodeBuildMCP build and run passed on the already booted iOS 26.5 iPhone 17 Pro Max. Native Device Hub interactions verified 设置项 and 朗读者 navigation, and a successful connection test changed the brand status to 已连接/green. ios-readers.jpg captures the result.
- iOS build products moved to /private/tmp/narrason-brand-entry-ios to avoid iCloud metadata interfering with simulator codesigning. iOS build passed without compiler errors or warnings. Physical-device installation and acceptance remain outstanding.
- Existing managed service stayed on 127.0.0.1:17831 and was not restarted. An isolated local preview was started on 127.0.0.1:17832 for the simulator's pre-existing preview address and opened in the in-app browser.
- Design requirements appended to AGENTS.md. Targeted source diff whitespace check passed. Existing unrelated workspace changes preserved.
