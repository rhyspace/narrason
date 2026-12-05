# Prototype Instructions

## iOS vertical navigation feedback (2026-12-04)
- Use one continuous capsule-shaped Liquid Glass container for the system-style vertical navigation, following App Store tab/toolbar anatomy. Keep all buttons inside that shared pill; animate one internal selection highlight between items. Use the native interactive clear Liquid Glass variant on the shared container to keep the optical edges and backdrop visible. Never give each item its own Circle/glassEffect bezel or rely on separate circles merging when pressed. Keep iOS navigation targets at the HIG default 44 x 44 points, and let Control Center own ControlWidget sizing and resize presentation.

## Service streaming-mode selection (2026-10-05)
- The global `server.synthesisMode` defaults to `duplex`: submit complete oralized sentences as they are ready. `single-input` waits for the whole oralized script and submits it once; returned provider audio still streams continuously.
- A persona with emotion-control or paralinguistic tags enabled automatically uses `single-input`, regardless of the global default, because Qwen Audio rich-language tags require one text submission. Disabling both tag categories returns that persona to the global choice.
- In single-input mode preserve paragraphs and tags, set provider `enable_ssml: true` without generating SSML markup, submit text once, and enforce the 20,000-character script limit. The Qwen WebSocket protocol header remains `streaming: "duplex"`; the mode changes input submission behavior and `enable_ssml`, not the shared PCM output, terminal contract, queue, cancellation, or billing fallback.

## Per-reader single-input experiment (2026-10-04)
- Add 风中狼测试 (`wolfi-test`) and 卓克测试 (`zhuoke-test`) as independent copies using the existing paired Flash/Plus voice IDs and original language/performance settings; do not create new provider voices. Leave classification tags and rich-language tag prompts empty for now. Preserve existing readers, their tags/order/default and all global settings.
- Preserve `performance.synthesisMode` from existing test-reader configurations, but use the global service mode for normal readers. Rich-language-tag category switches automatically force single-input mode; this rule supersedes the earlier per-reader-only experiment boundary.
- Match official DashScope `SpeechSynthesizer.call`: `enable_ssml: true` selects the single-submission path even for plain text; do not generate SSML markup. Preserve paragraphs and future rich-language tags in that complete text. Enforce its 20,000-character script limit without silently changing mode, splitting audio or transcoding. This narrow experiment supersedes the universal duplex constraint only for explicitly opted-in readers.

Run the local server yourself and open the preview in the browser available to this environment. Do not give the user server-start instructions when you can run it.

Before making substantial visual changes, use the Product Design plugin's `get-context` skill when the visual source is unclear or no longer matches the current goal. When the user gives durable prototype-specific design feedback, preferences, or decisions, record them in `AGENTS.md`.

When implementing from a selected generated mock, treat that image as the source of truth for layout, component anatomy, density, spacing, color, typography, visible content, and hierarchy.

## Narrason product constraints

- Narrason is a LAN-hosted narration service. Its browser surface is configuration-only; do not add a freeform input/output workbench.
- Keep Narrason's application listener on `127.0.0.1` using HTTP and publish remote access through Tailnet-only Tailscale Serve HTTPS; do not expose the unauthenticated service on `0.0.0.0` or through Funnel.
- `/v1/audio/speech` always runs the complete narration pipeline. `voice` selects a complete persona rather than a bare provider voice.
- Qwen Audio Flash is the default engine and Plus is the optional quality engine. Keep their Voice IDs separate.
- Store a reusable local master recording separately from provider-side cloning. Automatic Qwen Audio cloning is deferred until an OSS/public-URL transport is approved.
- Match the supplied settings screenshot: white and pale-violet surfaces, compact left navigation, thin lavender borders, grouped cards, and preview/save actions at top right.
- Settings use four separate page states rather than anchor-scrolling through one long form: 模型与引擎, 口语化规则, 讲述人格化, 输出与合成. 口语化规则只处理所有人物共用的硬格式转换；每个人格拥有自己的压缩率和 temperature.
- 讲述人格化 is an expandable left-nav group: show all personas as directly clickable child items, keep add-persona in that group, do not use a persona-selection dropdown, and provide protected persona deletion while retaining at least one persona.
- Core engine, oralization, output, chunking, and service settings are global. Persona selection and persona-owned language, performance, voice, and voice identity must appear only on 讲述人格化.
- A user-defined persona ID is the external OpenAI-compatible `voice` value. Keep it distinct from the display name and the provider-specific Flash/Plus Voice IDs; validate uniqueness and warn that changing it invalidates the old API ID.
- Each persona has one language-style prompt for the oralization LLM and one performance `instructions` prompt for TTS. Keep speed, pitch, and volume beside those persona controls; OpenAI-compatible request `speed` overrides only the current request, while request `instructions` supplements the persona instructions.
- Sound identity is a repeatable, vertically stacked module: each module keeps one local template recording visibly paired with its own Flash/Plus cloned results. Both the template and every completed clone are previewable; clone previews use a bounded random sample prompt. Allow adding more sound modules and choosing which module the persona currently uses. Do not expose system preset voices or a manual existing-Voice-ID entry flow.
- The oralization page may expose global rewrite rules and the fixed pipeline, but it must remain configuration-only and must not reproduce Exploud's freeform test workbench.
- On 模型与引擎, order content as 阿里云百炼服务 -> 模型配置 (语言模型 / 语音模型). Move 服务与配置 to the bottom of 输出与合成. Do not expose Workspace ID for now; use the public Beijing pay-as-you-go endpoints and keep all endpoint fields read-only.
- The oralization language model defaults to non-thinking mode for low latency. Keep an explicit thinking toggle beside the text Model ID and serialize its value as top-level `enable_thinking` on every Responses API request.
- Present Token Plan fallback as one checkbox within the shared Alibaba Cloud service settings, not as provider-mode cards or tabs. The checkbox controls routing only and must not change the visible field layout.
- Always show a stable two-column access layout: pay-as-you-go on the left and Token Plan on the right. Each column contains its own API Key plus four full-width, read-only rows for text, SpeechSynthesizer, customization, and WebSocket endpoints, regardless of whether automatic fallback is checked.
- Use one bidirectional Qwen Audio TTS WebSocket task for Narrason's internal synthesis: send each completed oralization sentence through `continue-task` and collect one continuous provider-native audio stream. Keep semantic oralization chunking, but do not split TTS into independent files or locally merge/transcode them. Preserve `/v1/audio/speech` as the unchanged OpenAI-compatible HTTP entrypoint for Hermes and other clients.
- Expose `/v1/audio/speech/ws` for native streaming clients. Preserve the legacy one-shot first-frame OpenAI-compatible request, and also support `session-v1`: `start` fixes request metadata, repeated `append` frames add text to the same Narrason/Qwen task, and `finish` closes input while binary provider audio continues immediately. The companion requests PCM and begins playback from incoming frames; do not wait for complete narration. Keep the HTTP speech route buffered and unchanged for compatibility.
- Treat PCM-over-WebSocket as the shared real-time playback contract for every Narrason terminal, including macOS, Obsidian, iOS, and future clients: request PCM, start playback from incoming binary frames, and never buffer the complete response before playing. Keep encoded formats and buffered HTTP only for compatibility or explicit complete-file export workflows.
- Keep cross-terminal playback behavior in `NarrasonTerminalCore`: the `/v1/audio/speech/ws` request/event contract, PCM Int16 little-endian stream model, configuration/persona snapshots, run-information formatting, and request option catalog must change from the shared core/contract rather than being edited independently in each terminal. Platform adapters retain only triggers, playback-system bridges, and lifecycle behavior.
- Terminal UI has no separate run-information panel. The shared terminal information surface is only input/output character counts, formatted as `输入 → 口播 字`; macOS and Obsidian show it on the lower line of the progress area, with playback time on the upper line. All terminal request settings use one horizontal row for dynamic personas, compression, and speed.
- Shared request choices are compression `0.2 / 0.4 / 0.6 / 0.8 / 1.0 / 1.2` (always one decimal) and speed `0.8 / 1 / 1.1 / 1.2 / 1.3 / 1.5 / 2.0`. Keep persona choices service-driven with no fixed client-side limit.
- Terminal-wide request defaults belong to `NarrasonTerminalCore`: persona, compression, and speed all start as “自动”. The service selects the persona, then applies that persona's compression and speed when those request fields are omitted. Platform adapters may stage only a one-request override and reset it after the request.
- Keep terminal triggers intentionally distinct. Preserve macOS-only local-service configuration, restart, status, and quit operations outside the shared terminal core; iOS keeps App Intent/Latest Request Wins/Live Activity, and Obsidian keeps note-header click plus right-click/long-press.
- The checked automatic mode makes `narrason-auto` first run the complete request through the Token Plan endpoint with Plus, and only an explicit upstream `Allocated quota exceeded` or `AccessDenied.Unpurchased` response restarts the complete request through the pay-as-you-go endpoint with Flash. The complete language-model and TTS pipeline must restart together, and only before any audio has reached the client. Ordinary rate limits, other credential failures, and network errors must not trigger paid fallback. Explicit `narrason-flash` and `narrason-plus` requests keep their requested model.
- Do not show the inline API Key / 口播模型 / 人物音色 / FFmpeg readiness strip. Server-side left-nav categories do not show green configured checkmarks.
- Global oralization prompt settings use the existing full rule text as the initial value in one directly editable field; do not mention Exploud, make the rules read-only, or add default/custom modes.
- Keep hard-format oralization and fact-preservation rules global. Keep audio output settings global. Do not make Qwen emotion / rich-language labels a global persona policy: a persona owns its emotional and paralinguistic-label tendency, while the LLM emits any allowed labels within its one integrated rewrite. Do not add SSML.
- `temperature` is the oralization LLM sampling parameter, but remains a persona default because it contributes to that persona's expression; a request-level override, when supported, is temporary and never rewrites the saved persona.
- Settings-architecture visuals keep the primary left-to-right narration pipeline as the dominant frame: original content -> one integrated LLM rewrite -> Qwen Audio TTS -> continuous playback. Show global, persona-owned, and per-request settings as a second horizontal/vertical ownership dimension inside or across that frame; do not replace the workflow with three disconnected ownership cards.
- The oralization settings page is named 口语化改造. Its first section documents the actual processing strategy (whole-document or chapter-level LLM SSE streaming into sentence-level TTS commits), and its second section is the editable shared 口语化规则. Ordinary documents are not split into fixed 500-character LLM calls; documents over 12,000 characters use heading-first, paragraph-aware chapter units with sentence/character fallback.
- On 口语化改造, use 处理流程与逻辑 (never “处理打法”) as a non-numbered top-level section. The first shared oralization rule is an editable 基本规则, which carries the important prerequisites rather than using a separate prerequisite panel. All shared rules are compact repeatable “内容 / 处理” entries (including tables, links, code and similar structural content), with add/delete and an explicit edit mode: saved rules are view-only until 编辑 is clicked. Rules are the only source of truth: the bottom unified LLM document is a read-only, live execution preview derived from them; never add a manual regeneration action or a separate editable prompt.
- Narrason is single-user and has no first-run login or access-token authentication; opening the browser goes directly to settings, and its local `/api/*` and `/v1/*` routes do not require a Bearer token.
- Audio output exposes only Qwen-native `mp3`, `pcm`, `wav`, and `opus`. Request the continuous WebSocket audio stream directly in the selected format and preserve that encoding without local merge or transcoding. Expose bitrate only for Opus, and do not expose a channel setting that the provider API cannot honor. FFmpeg availability is informational and must not gate readiness for the WebSocket path.
- The native companion is a macOS menu-bar utility, not a second settings surface. It monitors the local service, opens the existing web configuration, keeps an in-memory cache of the five most recently copied unique text items, sends the selected item through the complete `/v1/audio/speech` pipeline, and provides a compact player for the returned narration. New clipboard text moves to the front and becomes selected by default; selecting an older cached item affects only the next request. Never persist cached clipboard text to disk.
- Left-clicking the menu-bar item opens or closes its popover. Right-clicking triggers the same clipboard narration action as the global narration shortcut without opening the popover. The popover has four compact sections: service identity/status on the left plus a centered brand-icon narration control and recent-clipboard selector on the right, mini player with the generated oralization subtitle plus two-line progress metadata, per-request voice/compression/speed controls, and web configuration/restart/quit actions. The centered icon visibly stays pressed while narration is generating or playing.
- Keep the companion popover narrow. Put Narrason and the service-status dot/text together on the left of the centered narration icon, with the recent-clipboard selector on the right. The centered narration icon always starts the selected cached text (or cancels an active generation); only the mini-player controls pause, resume, seek, or replay the last generated audio. At the progress control's trailing edge, show time above and only input/output characters below; do not show stage, TTFA, RTF, total duration, or a separate information panel.
- Every per-request setting control must visibly state its current selected value as plain inline text, for example `音色：李易` followed only by a trailing downward chevron; do not add leading icons or “当前” labels.
- In the macOS menu-bar popover, the persona/compression/speed dropdowns must stay compact: size each menu to its visible content (with a reasonable persona-name cap), show a selected-menu hover inversion, and make the whole highlighted option row clickable.
- Use the Narrason brand purple `#6756E8` for the menu-bar popover's primary clipboard narration button; do not use the system purple/pink tint.
- Keep service lifecycle controls conservative in the menu-bar utility: status refresh, configuration access, clipboard narration, playback, and app quit are in scope; do not silently restart or stop the managed Narrason service.
- A user-clicked service restart must visibly enter an orange “正在重启” state, rotate the restart icon and show “重启中”; poll for up to 12 seconds, then return to the normal green state only after health and configuration recover, or show a red “重启失败” state.
- Narration scheduling treats each client software surface as its own terminal: the macOS menu-bar utility and the Obsidian plugin are separate terminals even on the same Mac. Serialize requests within each terminal, permit fair parallel synthesis across terminals up to a configurable global concurrency limit, and let each terminal cancel both its queued and active requests without affecting other terminals.
- During clipboard narration, show privacy-safe live pipeline progress from the service (stage and semantic-chunk index only, never input text). Preserve the last successful breakdown for queue wait, preparation, oralization, TTS activity, audio reception, merge, and total duration in the menu-bar popover; the WebSocket path reports merge as zero and its overlapping stage durations need not sum to total duration.
- In the menu-bar popover, allow a per-request choice of configured persona/voice and oralization text compression ratio without changing the saved web defaults. Show privacy-safe input and completed oralized character counts for the current or last clipboard narration; never expose the text itself in progress state.
- Keep Narrason branding shape-consistent across surfaces. The App icon, browser favicon, and status icon inside the menu-bar popover use the transparent-background color artwork in `public/assets/narrason-mark.png`, tightly cropped so the purple rounded-square mark has no white surround or oversized transparent padding. The macOS menu-bar item uses the exact waveform as a transparent cutout inside a filled rounded-square system template, matching the automatic light/dark inversion logic of native menu-bar icons such as Doubao; do not use fixed black/white colors or an approximate SF Symbol. Express service state separately through the popover status dot/text; the menu-bar copy may vary only in opacity while retaining the same artwork.
- The macOS companion uses an AppKit `NSStatusItem` with `NarrasonMenuBarTemplate.png` rendered as a template image so macOS automatically inverts the filled ground and cutout waveform with the menu bar; do not move the status item back to SwiftUI `MenuBarExtra`. Launch and Finder reopen should visibly present the existing popover.
- The iOS client is a thin system-capability surface: the primary flow is `Copy -> Action Button -> Shortcut Get Clipboard -> Narrate with Narrason`; the App Intent receives text and must not read or monitor the clipboard, open the app, or reproduce prompts, personas, voices, models, history, queues, or narration editing UI.
- Keep iOS narration WebSocket-first over Tailnet-only Tailscale Serve HTTPS. iOS uses the shared `/v1/audio/speech/ws` terminal contract and opens a request-scoped socket on demand; binary PCM begins playback immediately. Latest Request Wins is enforced in the iOS lifecycle adapter by cancelling the previous shared-core task and filtering stale callbacks, not by maintaining a second `/ws` protocol.
- iOS uses Latest Request Wins: a new request cancels or ignores the previous request, stops old playback, and filters all old control/audio results. The main app remains a minimal settings tool for Server Address, connection test, stop playback, and version only.
- iOS 服务设置在 Server Address 下方同一行放置“测试连接”和“前往配置”：测试连接只给出连接反馈并不打开网页，前往配置才用系统浏览器打开当前服务网页；紧凑播放器位于服务设置上方，沿用桌面 menu 的口播状态/字幕、时间与字数、进度轴、前后 15 秒、播放暂停和停止控制。顶部品牌区不使用卡片框，直接显示图标、Narrason 名称和连接状态；讲述设置的三项当前值使用固定可读字号，不使用自动缩放。
- iOS 灵动岛采用已确认的方向 2 收窄版：启动 Live Activity 后，紧凑态显示真实 Narrason mark 的白色 N/波形 glyph，外圈为深灰未完成轨道和 `#6756E8` 顺时针完成弧，不显示完整紫色方形图标。生成阶段只显示活动状态，不伪造播放百分比；播放阶段环形进度使用真实 `当前播放时间 / 音频时长`，暂停时冻结。展开态不显示正在朗读的正文，`Narrason` 与 `播放中` 同一行，下一行显示 `输入 → 口播 字` 和播放时间，下面以收窄后的进度轴和前后 15 秒、播放/暂停、停止控制组成 mini-player；不显示固定宣传标语或原始输入文本。
- The iOS App Intent runs in the background and starts a Live Activity immediately; Dynamic Island covers Connecting, Processing, Generating, Playing, and Failed, while standard background audio and Now Playing own playback controls. Do not use URL schemes, deep links, or `openAppWhenRun` as the normal narration path.
- The Obsidian client lives under `clients/obsidian/Narrason` and reuses Exploud's compact note-header narration control, inline player, and right-click/long-press request menu. It is a thin Narrason client: send the whole Markdown note through `/v1/audio/speech`, keep persona/compression/speed as per-request overrides, and keep the settings page limited to the Narrason service address and connection test. Do not add provider, model, API key, local oralization, chunking, voice-cloning, or cache configuration to the plugin.
- Every Obsidian plugin surface, including the macOS desktop plugin, uses the same high-contrast non-purple note-header control: idle is a larger, slightly thicker transparent waveform (white in dark mode, black in light mode); connecting, generating, and playing invert it into a white rounded-square with a cutout waveform in dark mode, or a black rounded-square with a white waveform in light mode. The separate macOS menu-bar app keeps its own icon treatment. Keep Lucide only as an asset-loading fallback.
- The Obsidian inline playback progress bar uses Obsidian's system accent color (`--interactive-accent`) for its active fill/thumb; Narrason brand purple remains reserved for the companion's primary clipboard narration control and other explicitly branded actions.
- The Obsidian inline player presents only per-request persona/compression/speed controls in its bounded panel. Its width is constrained to the active note header's bounds; request controls stay in one horizontal row and use truncation rather than overflowing a narrow Obsidian pane. Its mini player places input/output characters left and playback time right on one line above the progress axis, with small back/pause/forward controls below.
- The Obsidian note-header Narrason mark is a start/terminate control for its own note, never a pause control. A click on another note first terminates any active old-note run and immediately starts narration of the newly clicked note; only the inline player's time control pauses or resumes playback.
- Keep the Obsidian inline player panel compact: omit explanatory footer copy; show only persona display name, speed as `1.1x`, and compression as `0.6c`, with hover labels for their meanings. Do not show a compression ratio in the playback metadata.
- The Obsidian per-request settings surface is a narrow vertical context menu, anchored beneath the Narrason mark and opened only by right-click or long-press. It contains exactly the three stacked current values and dismisses on an outside click; it never remains expanded during ordinary playback.
- The approved Obsidian mini-player direction is the selected compact capsule treatment: idle collapses to the approved Narrason mark, while active playback expands into mark + character/time metadata + thin progress axis + transport controls. The generated concept's generic waveform/icons are reference-only; production must keep the supplied Narrason mark assets and Obsidian-native transport/header actions.
- The option 3 capsule implementation was rejected after live mobile inspection and has been rolled back to the pre-option3 player. Do not treat the capsule direction as production-approved again until its real Obsidian mobile header layout is revalidated against the live host.

Build app UI in `src/`. Keep `.openai/hosting.json`, `worker/index.js`, `scripts/prepare-sites-build.mjs`, and `tests/sites-worker.test.mjs` intact so the same local prototype can be handed to Sites. Before a Sites handoff, run `npm run build` and `npm run test:sites`; the build must leave `dist/client/index.html`, `dist/server/index.js`, and `dist/.openai/hosting.json`.


## macOS dual-module architecture (2026-09-06)
- The native macOS settings window must be resizable and remember its size. Keep the 服务端 / 客户端 switch visible above a scrollable settings body, so long client content never hides navigation.
- The menu-bar app is a persistent shell with a native settings window containing 服务端 and 客户端 tabs. Both modules support independent installation, enable/disable, and uninstallation; either or both may run.
- Opening the app must never implicitly restart the service. Server installation copies a self-contained server payload into ~/Library/Application Support/Narrason/Server and creates the current user's launchd registration without starting it. Uninstall removes the owned server directory including configuration, secrets, recordings and logs plus its registration; never delete the client app or development source tree.
- Client disable stops narration, playback, clipboard monitoring, and global hotkeys. Client uninstall additionally clears client connection and shortcut preferences; the shell stays available for reinstallation.
- Put one settings gear in the popover's first-row identity/status area. Move web configuration and shortcut management into native settings, removing duplicate bottom actions. Server pipeline settings remain web-based.
- Client connection address is independent of local server management and may target a remote Tailnet server.

- Server settings use 安装服务端 / 卸载服务端 selected by installation state and a top-row 开启服务端 switch matching the client switch. Disable the switch when uninstalled or while a lifecycle operation is pending. Display installation and running states separately.
- Keep 卸载客户端 beside the top-row client switch and show it only after the client is disabled, so the sequence is close then uninstall. Put 重启服务 on the server settings page and 重启 Narrason App beside the bottom exit action. App restart relaunches only the shell and must not restart the managed server.
- Keep server and client settings headers structurally aligned: title and live status at left, restart beside server status, and a fixed right-side install/uninstall slot followed by the enable/disable switch. Show uninstall only when that module is off.
- A loaded legacy service counts as installed, even without a plist. Legacy stop preserves a disabled registration so it can be started again; legacy uninstall removes the service registration, never the development checkout. New server runtime files and Node binary are packaged separately from the client App in dist/NarrasonServer.

## Local narration history (2026-09-07)
- All three clients persist completed narration scripts and received PCM locally for replay without regeneration. This supersedes the older prohibition on an iOS history surface. Unused clipboard text remains memory-only.
- macOS replaces the recent-clipboard dropdown with history playback; the central narration action continues to use the latest clipboard. iOS exposes history in the main app; Obsidian exposes a history ribbon/command picker.
- Keep initial generation streaming. Only complete recordings enter history; cancelled and failed runs do not. iCloud sharing is a future sync layer, not enabled by this change.

## Apple shared narration library (2026-09-18)
- iPhone, iPad, and the macOS menu-bar app share completed narration history through one iCloud Documents container. The Apple clients retain a local fallback only when the container is unavailable; Obsidian remains unchanged and is not part of this first sync phase.
- Treat each completed UUID recording package as immutable except that an explicit persona-ID rename may update only the `voice` field in `record.json`. Stage incoming PCM locally, then publish audio, script, and `record.json` last through coordinated iCloud file access; incomplete packages must remain invisible.

## iOS listening library (2026-09-08)
- iOS has two tabs: a podcast-style history library and a separate settings page. History is the default page, with recent narration, search, and a complete recording list.
- Keep a floating mini-player above the tab bar visible on both pages, including when idle. Navigation must not interrupt playback. Retain the supplied Narrason mark, purple accent, soft backgrounds, and rounded surfaces.
- Completed history rows support left-swipe deletion. Opening a row presents a recording detail page with a bottom text tab bar for 原文 and 口播稿; newly completed recordings persist both texts, while older packages truthfully state when no original was retained.
- Service connection and per-request narration settings belong only on the settings page. This supersedes the older single settings-page/player layout.
- The history library should follow Apple Podcasts' browsing hierarchy: one compact “继续收听” episode at the top, then a flat recent-episode list with a dedicated play button. Opening text must not turn the library into a wall of large gradient cards; title/content opens detail while direct playback remains visible in the list.
- The recording-detail 原文 tab is a Markdown reading surface: render headings, inline emphasis/links, block quotes, lists, fenced code, separators, and tables. Keep 口播稿 as a plain, selection-enabled reading view so its generated text is never interpreted as Markdown.
- Bundle the complete Lucide icon font and codepoint map with iOS for offline history artwork. After a narration completes, select one icon from the whole article, validate its Lucide name, and persist that name with the immutable history package; older recordings use a stable book icon.
- Show the actual recording duration beside the oralized character count in iOS history rows and the Continue Listening summary; keep the recording date/time separately visible.

## iOS podcast row controls (2026-12-05)
- In the iOS podcast list, use the narrator avatar as the play/pause target with the same lower-right badge as Continue Listening. Tapping the text opens the recording detail. Give the row's remaining width to the title and metadata and omit individual article covers and standalone playback and favorite buttons.
- Put favorite and unfavorite on the leading swipe action and retain delete on the trailing swipe action.

## Obsidian mini-player restoration (2026-09-09)
- The note-header mini-player uses a compact single line with character/time metadata and background accent fill for playback progress. Clicking the time toggles pause/resume. Do not replace it with native range inputs, system audio controls, a separate progress axis, or a three-button transport row; those overflow the header. This supersedes the older axis/transport layout instructions. Keep the Narrason mark independent and the three request options in the right-click/long-press menu. Ensure player DOM and CSS are changed together.


## iOS shortcut scope (2026-09-10)
- Keep Narrason as the formal app name and 娓娓 as its alternative app name. The new clipboard-reading intent and its 道来 / 讲讲剪贴板 Siri phrases have been removed at the user's request; do not restore them without authorization.
- Preserve the original text-input intent and Get Clipboard -> Narrate with Narrason workflow. Preserve the verified fix that returns when playback starts while the manager continues generation.

## Automatic persona selection (2026-09-25)
- Every terminal may offer “自动” as a per-request persona choice. When no explicit alias marker is found, the service classifies the entire input against only the user-managed persona tags before applying persona-owned oralization and voice settings. An unmatched input has no tag and uses the explicitly selected default persona; do not create an “其他” fallback category.
- Keep the default persona separate from whichever persona is open for editing. Show a default marker beside its name in the left persona list, and show each persona's tags below its name. Replace the visible 人物说明 editor with addable/removable tag chips; reveal each chip's delete control on hover.
- Tags are unique across personas; “自动” is reserved. Direct persona IDs still bypass classification. The initial classifier uses the configured LLM; Jev is a candidate for a later measured comparison, not an implicit provider switch.
- All terminal request controls default to “自动” for persona, compression, and speed. Explicit compression or speed applies only to that request, whether the persona is automatic or selected directly. Completed history records the resolved persona and actual numeric settings.
- Use Alibaba's Responses API for text generation. Automatic persona selection sends the complete original once, stores the classification response, then streams persona-specific oralization with `previous_response_id`, without resending the original. Keep the top-level instructions stable so session caching can reuse the prior context; add persona rules in the second round and set that persona's temperature on the second request. Record actual cached input tokens and do not assume a cache hit for short input. Jev remains a later measured alternative.
- Continuation recovery (2026-10-28): keep that normal cached path. If its oralization continuation ends prematurely before any text, or produces no text within 12 seconds, cancel it and retry the current unit once with its source text and without `previous_response_id`. Keep the resolved persona, model, billing route and instructions. Never regenerate after any text/audio, retry explicit provider rejections this way, or retry after client cancellation. Failure logs must retain the resolved persona; before resolution show 自动 rather than the default persona.

## Persona alias selection (2026-10-08)
- Identity editors keep the avatar, vertically stacked change/remove actions, and protected ID in three adjacent columns (in that order). Center the avatar and stacked actions vertically as one group in the left half of the header; the ID fills the right half. Distribute the header evenly with balanced gaps. Mac App and iOS App are the primary use surfaces; judge spacing and alignment in native layouts, including narrow iPhone widths, rather than relying on web screenshots. The avatar is enlarged (at least 1.5× its original size on narrow screens). Locked IDs have a visibly gray background. Keep the “API 的 Voice 值” explanation beside the ID and omit the trailing ID paragraph. Tag help explains article-based tag matching and automatic persona selection. Name help briefly explains the leading 【name or alias】 marker and direct whole-document selection. Below, “名字和别称” on the left and “自动分类标签” on the right stay parallel with vertically stacked chips. Mark the first name with the same checkmark as persona selection, without a “显示名” text badge.
- Persona name editors on Web and shared Apple clients use addable/removable, draggable chips. The first name is the display name, with the remaining names retained as aliases; at least one name remains. Classification tag chips also support drag ordering. Persona IDs are read-only until double-click/double-tap, relock when editing ends, and advise minimizing ID changes.
- Before alias selection and oralization, recover clipboard UTF-8 text misdecoded as Windows-1252 only when the conversion is lossless and has clear East Asian text evidence. Apple request serialization uses the same recovery; historical originals are recovered for display without rewriting immutable recording packages.
- During automatic persona selection, scan the opening portion of the original input (initially about 100 Unicode characters) for configured aliases written as `【别称】`. The earliest recognized alias fixes the persona for the entire narration; later aliases do not switch speakers.
- A matched alias takes precedence over persona tags and skips the LLM classification request. Resolve aliases deterministically in service code; the LLM remains responsible for oralization. An explicitly requested persona ID continues to select that persona directly.
- Consume the matched bracketed alias marker before oralization so it is not read aloud. Keep the persona ID as the stable identity; aliases are matching names. The oralization may refer naturally to the selected persona by name when context calls for it, without forcing a fixed self-introduction.

## macOS player alignment (2026-09-25)
- Align the expanded macOS menu-bar player with the iOS floating player’s visual order: identity and playback controls, character counts and time, then seek with 15-second skip controls. Adapt spacing to the narrow menu-bar popover. Leave the Obsidian player unchanged.

## Terminal persona display (2026-09-25)
- The three terminals no longer expose person, compression, or speed request menus. Narration requests use automatic persona selection and the resolved persona's saved compression and speed.
- macOS client settings, iOS settings, and Obsidian plugin settings show the service-owned persona list as a compact, read-only summary: display name, external ID, default marker, tags, compression, speed, and active sound identity. Reuse the shared terminal-core summary shape and keep editing on the service web settings page.
- The macOS client settings present personas as a full-width table with one person per row and aligned columns. Keep all current people visible without a nested scrolling card area; arrange the surrounding connection and shortcut sections with clear hierarchy and compact spacing.

## Unified Apple mini-player (2026-09-25)
- The iOS in-app floating player and macOS menu-bar mini-player show the resolved narrator, effective compression and speed, character counts, and playback time from shared terminal-core formatting. Keep the visual order aligned while adapting to each platform's width.
- Remove playback subtitles entirely, including the macOS scrolling subtitle. iOS uses system Now Playing audio metadata for its existing Dynamic Island presentation; do not add a custom Live Activity for this player.
- The iOS floating player and system Now Playing artwork use the same article-selected Lucide icon and palette as the saved history entry. During a new stream, show the Narrason mark until icon selection returns; on history replay, use the entry's saved icon immediately.

## User-selected iCloud Drive history folder (2026-09-26)
- Without paid Apple Developer Program membership, Apple clients use a user-selected iCloud Drive Narrason folder for shared completed history. iOS and macOS each select the same folder through the system folder picker and keep local access bookmarks; completed packages live directly under its `History` child, using the date/time naming rule below.
- Default both clients to `iCloud Drive/Narrason`; keep one shared `History` library across Apple terminals rather than splitting it into per-terminal directories, so iPhone and Mac continue to browse the same recordings. A first-ever iOS selection requires folder-picker authorization; when an existing bookmark points at the iCloud Drive root, narrow it to the `Narrason` child and migrate old history automatically.
- Keep the local history fallback until a folder is selected. On selection or folder change, copy complete packages from the previous history location and local fallback into the shared folder before saving the new folder choice, without deleting the originals. Preserve UUID package immutability and publish `record.json` last. A revoked or stale folder grant must surface an error rather than silently writing new recordings into a separate local library.


## Free-account history container isolation (2026-09-26)
- Keep the ordinary user-selected `iCloud Drive/Narrason` folder as the Apple shared history library. Do not switch users back to the icon-bearing app-owned container to work around duplicate folders.
- Free-account builds must not declare `NSUbiquitousContainers`, sign with app-owned iCloud entitlements, or call `url(forUbiquityContainerIdentifier:)`. The legacy paid-container code remains opt-in through `NarrasonUseAppICloudContainer = true` plus correctly provisioned entitlements.


## macOS listening library (2026-09-26)
- macOS exposes completed narration history in one independent, resizable 声音库 window. Keep its hierarchy, article artwork, purple accent, metadata, original/script reading and player closely aligned with the iOS library, adapting browsing to a desktop episode list with search, sorting and a side detail pane.
- Replace the menu-bar history dropdown with one button opening the library. The library and popover share the same player; closing or reopening the library must not interrupt playback or create a second playback instance.


## Shared history terminal provenance (2026-09-26)
- Keep one Apple history directory. Store the creation terminal in recording metadata and show its shared-core label in both Apple history lists; do not divide the shared library into terminal-specific directories.
- Old immutable recording packages may obtain verified provenance from `.terminal-origins.json` in the shared library. Never infer the origin from the current reading terminal; unverifiable old records show 来源未知.


## Apple native glass players (2026-09-26)
- Use Apple's native Liquid Glass for the iOS floating player, macOS library player, and menu-bar popover on OS 26 and later; use system material on older OS versions. Preserve shared playback behavior and information.
- The macOS library player is a centered, compact floating rounded card with a bounded suitable width, following Podcasts/Music browsing logic; do not stretch it into a full-width bottom strip.

## Persona avatars (2026-09-26)
- Web persona settings own uploaded avatars. Apple history rows resolve the saved narrator ID to its configured avatar, with an initial fallback for absent/deleted personas. Keep article Lucide artwork separately at left.
- The trailing avatar has a subtle play/pause overlay and plays the recording. Row content opens details. macOS removes trailing ellipsis/disclosure menus, retaining actions in the context menu; iOS removes row disclosure chevrons.

- Approved persona avatar direction: all three current personas use pixel-avatar style. Mao Xiaotong and Feng Zhong Lang use the user-supplied photos as identity references; Li Yi uses the approved illustrated reference. Keep cool and cute pixel treatment consistent, with distinct solid backgrounds.

## Apple avatar-led playback artwork (2026-09-27)
- In iOS and macOS history lists, place the narrator avatar in the left artwork slot and the generated Lucide article icon in the trailing play/pause control. This supersedes the earlier left-article-art/trailing-avatar arrangement.
- The iOS floating player and macOS menu-bar mini-player show the resolved narrator's avatar. While automatic persona selection is unresolved, use the configured default avatar as the temporary image; update to the resolved persona avatar when available.
- Set iOS `MPNowPlayingInfoCenter` artwork to the same persona avatar shown by the in-app player so system Now Playing surfaces, including compact and expanded Dynamic Island, receive it. Keep the existing system-owned Dynamic Island path; do not add a custom Live Activity.

## Mobile persona settings (2026-09-27)
- At phone widths, open 讲述人格化 to a searchable, vertically scrollable directory of directly selectable personas. Each row shows avatar, display name, external ID, tags, default marker, and editing state; keep 添加人物 visible in the directory. Selecting a row opens the existing editor with a clear 人物列表 return action. Support all configured personas without a fixed limit and do not use a persona-selection dropdown.
- Keep the desktop expandable left-nav persona list unchanged. On mobile, keep settings navigation compact, keep 保存配置 readily reachable, move secondary persona actions under 更多, and show tag-removal controls without hover.


## Shared Apple player structure (2026-10-01)
- macOS and iOS use `TerminalNarrationPlayer` in `NarrasonTerminalCore` for the same player anatomy: narrator avatar and identity with playback actions, character/time metadata, then seek and 15-second skip. Platform wrappers own only placement/material, density, and playback/lifecycle adapters; do not duplicate this layout in either client.
- Player imagery is always the narrator avatar. Resolve it from the shared `TerminalPlayerIdentity.personaID` against current service configuration, independently of whether a history package was saved. Pending automatic selection uses the default avatar; a removed persona keeps its own ID initial rather than borrowing another persona's image.
- Use the same shared avatar source for the in-app player and iOS system Now Playing artwork. System Now Playing receives the original square image directly, without the in-app circular avatar mask, padding or background; let the system apply its cover shape. Preserve existing App-mark/initial fallbacks when no usable image is available. Article Lucide icons remain history-specific and must not become player covers.
- Apple history lists also share `TerminalHistoryRow`: the left narrator avatar/title/metadata opens detail and the trailing article artwork plays or pauses. macOS follows the iOS ordering and metadata; keep context menus on macOS and swipe deletion/navigation on iOS in their adapters. Continue Listening uses the same narrator-avatar resolver.
- Shared history rows size the trailing article artwork to match the narrator avatar (54pt for compact macOS rows, 66pt for iOS rows). Place the play/pause badge inside its bottom-right corner, keeping the article glyph visible at center; the whole artwork remains the playback target.
- The bottom-right play/pause badge uses native circular Liquid Glass on system version 26 and later, and ultra-thin system material on older systems. Do not use an opaque white fill; let the glyph use system foreground contrast in light and dark appearances.

## Flat iOS app icon (2026-10-01)
- Keep the existing Narrason purple background and white waveform, with no white edge outline, bevel, rim highlight, or shadow. The iOS AppIcon asset must be an opaque, edge-to-edge square; let iOS apply the rounded-corner mask instead of baking rounded corners or transparent padding into it.

## Persona avatar style alignment (2026-10-01)
- Match new Li Yi artwork to the current Mao Xiaotong and Feng Zhong Lang avatars: white background, polished chibi illustration, large glossy eyes, fine dark outlines, soft shading, and consistent character proportions. This supersedes the earlier pixel-avatar direction; inspect live configured avatars as the style references.
- Preserve Li Yi's recognizable features while making his face and build slimmer and more handsome. Show the generated candidate for user review before replacing his configured avatar.
- Li Yi should have a more masculine, subtly heroic presence within that same illustration family: moderately smaller eyes, stronger brows and jaw, a natural thin uncolored mouth, and no cheek sparkle dots or glossy makeup-like lips. Retain his lean build and offer several candidates for selection before applying one.
- Match the female avatars' conspicuously oversized head and compact small body; increase Li Yi's head-to-body ratio beyond the initial candidate while keeping his eyes smaller in proportion to his face.
- The user selected final variant 3, 坚毅英雄. Its original location was `avatars/liyi/2026-10-01/refined-large-head-03/avatar.png`; after the ID-based asset migration use `Avatars/liyi/artwork/refined-large-head-03/avatar.png`. Use this masculine large-head/small-body illustration as Li Yi's approved visual reference; his configured avatar is its 256px JPEG derivative.
- Store persona artwork, editable generation prompts and review candidates under `Avatars/<persona ID>/` in the user-designated iCloud Drive/Narrason folder, with source materials retained under the workspace's matching `Avatars/<persona ID>/` directory.
- New persona avatars, including Luo Zhenyu and Zhuo Ke, must match the three currently configured personas' illustration family, head-to-body ratio, framing, character scale, outlines, shading, and background treatment. Inspect the live configured references; style consistency explicitly includes the oversized head and compact body proportions, not only color or rendering technique.
- The user requested a new 小Lin说 persona with voice generation/upload and direct avatar assignment. Her avatar must match the currently configured illustration family and oversized-head/compact-body proportions; inspect the live references rather than reusing the obsolete pixel direction. Preserve other personas and the default selection.
- On 2026-10-03 the user rejected 小Lin说's informal self-media discussion sample: delivery was too fast and background music interfered. Replacement templates must come from her formal course or substantive podcast teaching, favor measured continuous speech with clean background over casual self-description. Preserve the old template and clone IDs as a separate rollback identity when generating the replacement.
- For the scheduled 小Lin说 task, prefer the new native Narrason macOS App's 朗读者 functionality for reader management, template upload, Flash/Plus cloning, previews, avatar import and saving. Use legacy web capabilities only to cover a demonstrated native feature or automation gap; validate results in the App. This execution-entry preference does not expand pending external-upload authorization.
- On 2026-10-02, after the concrete destination/payload confirmation, the user explicitly authorized sending 小Lin说's public recording template to Alibaba Cloud Qwen for cloning, sending current avatar style references and her public portrait to OpenAI image generation, and saving the generated voices/avatar into her Narrason persona. The task starts immediately; the earlier one-time 03:00 automation is paused to avoid duplication.
- For the scheduled Luo Zhenyu and Zhuo Ke task, start avatar generation and assignment only after both original-audio archives and both persona voice-generation/configuration/preview tasks are fully complete and verified. The user authorizes direct assignment of the two new avatars after quality and style checks; this does not authorize replacing the existing three avatars.
- Luo Zhenyu voice samples should use about 20 seconds of clear, naturally articulated continuous speech with complete sentence boundaries. The user rejected the initial short sample for weak articulation and similarity; preserve prior masters and clone IDs for rollback when replacing the active sound identity. Ensure the cloning request permits the full selected reference duration rather than relying on the provider's 10-second default.


## Pending and resolved playback artwork (2026-10-01)
- Before the service resolves the narrator, show the Narrason App mark in both Apple players and iOS system Now Playing artwork. Never borrow the default persona avatar or the previous recording's avatar for a pending request. This supersedes the earlier default-avatar placeholder instructions.
- Publish resolved `persona`, `effective_compression`, and `effective_speed` in a WebSocket `metadata` event immediately after persona selection and before the first audio frame. Shared terminal core delivers the identity to both Apple adapters so player and system artwork update during generation, independently of completion and history persistence. Preserve iOS stale-request filtering.

## Voice cloning defaults (2026-10-02)
- Each sound identity exposes a sample volume normalization switch in its cloning section, enabled by default. Send `enable_volume_normalization` as the provider-required string during cloning; changing the switch requires recloning to affect the voice.
- TTS performance instructions default to empty. Never automatically insert a performance prompt; preserve explicitly saved user instructions.


## Unified Mac application (2026-10-02)
- Clicking the macOS menu-bar item toggles the compact native player popover; it must not open the full application window directly. Launch and Finder reopen present this popover. The dedicated app-entry button opens the single main window, defaulting to 播客库. Keep the top-level destinations ordered 播客库 / 朗读者 / 设置项.
- 朗读者 owns the complete persona editor: directory, avatar, external voice ID, tags/default selection, oralization and performance prompts, compression/temperature, speed/pitch/volume, multiple template recordings, independent Flash/Plus cloning, volume normalization and previews. Rebuild the editor with SwiftUI and AppKit controls, using shared Swift models and the existing service APIs. Do not embed the web editor, WKWebView, HTML, CSS or JavaScript in this page.
- Move all previous native 服务端 / 客户端 settings into the 设置项 destination; remove the redundant client persona table. Retain independent module lifecycle controls, service connection, history-folder selection, shortcuts, shell restart and quit.
- Keep playback alive across destinations and preserve reader drafts/cloning while switching tabs. The compact shared Apple player belongs to the application shell, not individual pages.
- Share the three-destination contract and configuration transport for future iOS use. Implement this window integration on Mac first; do not change iOS screens as part of this work.

- Put icon-only app restart (arrow.clockwise) and quit (power) controls at the top right of the unified window; remove the duplicate bottom settings buttons. App restart relaunches only the shell, never the server. Preserve drafts before restart/quit.
- The bottom shared player floats above page content with native translucent glass/material, a rounded outline and shadow; do not reserve an opaque full-width footer for it. Ensure the last content remains reachable by scrolling.

## Menu-bar mini-player correction (2026-10-02)
- Keep the compact player as the menu-bar popover; remove its old separate identity/status/start header. The cover itself starts the latest clipboard narration (or cancels generation). Idle/stopped cover is the real Narrason App mark, and active/paused narration uses the resolved reader avatar; stopping immediately restores the App mark. Pause/resume and stop remain separate transport controls.
- Put an icon-only entry to the main App immediately to the cover's right. Keep the service connection dot as a small badge on this app-entry button, with connection details in its hover/accessibility label; configured connection is green, incomplete/restarting orange, disconnected red, checking/disabled neutral.
- Both player surfaces use the same playback state; opening the main App or dismissing the popover does not stop narration. Keep the main App's shared floating player and native reader editor.

## Shared Apple player metadata placement (2026-10-02)
- All Apple in-app players and the macOS menu-bar player place input/output character counts at left, effective compression/speed in the center (for example `0.7c · 1.1x`), and playback time at right on the same metadata row. The upper subtitle contains the reader name only; do not repeat compression/speed there. Implement this in the shared `TerminalNarrationPlayer` so Mac and iOS stay aligned.

## Native reader directory interactions (2026-10-02)
- In the Mac main window's reader directory, use an explicit 调整顺序 button to enable native mouse drag reordering with visible handles. The user rejected 上移 / 下移 buttons; sorting must use drag gestures after entering reorder mode, without a custom long-press prerequisite. The iPhone service configuration page must support direct touch dragging through the same reorder mode. The first reader is the default; remove separate set-default buttons and toggles from this editor. Persist the order and default together through the existing save flow, retain the selected reader across moves, and preserve existing defaults by placing them first when loading older configurations.
- Clicking a reader avatar in this editor opens an uncropped large image preview with a close action.
- Sound/person deletion stays a draft until saving. Saving synchronizes deletion of unreferenced Alibaba Cloud Flash/Plus voice IDs through the shared server contract; confirmations explain cloud deletion and preserve local masters/original archives.

## Scheduled cloud voice deletion change (2026-10-02)
- The user has now explicitly requested synchronized Alibaba Cloud voice deletion when deleting a sound identity or a persona. The user advanced this development task to 2026-10-02 evening; disable the original 2026-10-03 03:30 appointment to avoid duplicate work. This supersedes the earlier prohibition on adding cloud deletion.
- Delete the affected sound identities' Flash/Plus Voice IDs only when no remaining persona or identity references them. Preserve local template recordings and original-audio archives. Report provider deletion failures accurately and retain the IDs needed for retry; update all native and web deletion confirmations to match the resulting behavior.


## Unified native Apple application migration (2026-10-02)
- iOS now follows the mature Mac main application: top-level destinations ordered 播客库 / 朗读者 / 设置项, switched at the top of the complete application surface. Remove the former iOS bottom history/settings TabView. This supersedes the Mac-first instruction to leave iOS unchanged.
- Both platforms must use `TerminalApplicationShell`, `TerminalReaderManagementView` and `TerminalReaderEditorModel` in `NarrasonTerminalCore`; share page anatomy, complete reader content, editing/save/reorder/clone/preview behavior, library browsing decisions and the existing player/history components. Do not fork these into independent Apple implementations. Phone reader navigation uses a native directory-to-inspector stack; Mac uses its native split view.
- Keep one shell-owned floating player, uninterrupted playback and retained reader drafts/operations across destinations. Platform adapters own file pickers, image decoding, playback lifecycle and platform-only settings (Mac service installation/shortcuts; iOS connection/folder authorization). The reader editor stays fully native without an embedded web page.
- Apple app versions are 2.0. Keep the established iOS Shortcut/App Intent trigger and shared streaming/history contracts.

## Synchronized cloud voice deletion (2026-10-02)
- Shared Apple reader editing (Mac/iOS) and web editing use the same service save contract. Only deleting a person or sound identity schedules its unused Voice IDs for deletion; reordering, renaming, master replacement and recloning alone must not delete rollback clones. Never scan or purge unrelated account voices.
- Stage deduplicated IDs durably before committing config removals. Serialize mutations and cloud cleanup; protect every retained voice reference, reject stale config saves and prevent resurrection of deleted IDs. Store partial results across restarts and expose 重试云端删除 without discarding later drafts. Configuration save and cloud deletion have separate outcomes; cloud failure must not appear as complete success. Local masters and original-audio archives remain intact.

## Mac draft confirmation and restart (2026-10-02)
- Restart and quit use one native draft confirmation flow, including the main-window buttons and Command-Q. Cancel dismisses the prompt and retains the draft; 不保存 dismisses it and discards the draft before continuing. A failed save keeps the app open.
- Never terminate synchronously from a dialog button callback or combine that callback with a second terminateLater prompt. Let the sheet callback unwind before saving/discarding and beginning the approved exit. Launch the single relaunch helper only after approval; cancellation must not leave a background relaunch process or create duplicate app instances. Restart affects only the App shell.

## ID-based reader assets and dated history (2026-10-02)
- Store all reader resources together under the user's `Narrason/Avatars/<external persona ID>/`: persona settings, avatars, sound identities, local masters, original audio, references and generation prompts. Do not add date directory layers to Avatars. Keep Flash/Plus IDs paired with their sound identity. Current active resources use service-owned portable file references; every client obtains them through the same persona-ID service contract.
- The workspace uses the same `Avatars/<ID>/` structure for source materials. Put multi-person task reports, retired material and migration backups outside Avatars; never use a report/date as an immediate child of Avatars. Preserve previous masters and original archives when reorganizing.
- Remove the visible History/v1 layer. Store complete recording packages directly in `History/YYYY-MM-DD_HH-mm-ss_<UUID>/`, using Asia/Shanghai time consistently across Apple clients. The UUID remains the actual identity; the date/time prefix makes folders readable. Keep format versions in record.json and support migration/read/play/delete of existing v1 and UUID-only packages in the shared core. Preserve package identity, audio, and texts; an explicit persona-ID rename may update only the `voice` field in `record.json`.

## Podcast library retention and statistics (2026-10-03)
- Retention also supports decimal GB capacity limits, using complete-package logical bytes (1 GB = 1,000,000,000 bytes). Count, age and size limits always prioritize the newest recordings and remove older ones first. Keep the newest recording even if it alone exceeds the capacity budget; explain that exception beside the setting.
- Keep the retention dropdown and Save action as independently bounded native controls; the enclosing form row must not route Save clicks back to the dropdown.
- Apple native settings expose podcast-library retention by record count or age, alongside current complete-record count, total audio duration and storage usage. Keep the retention model, cleanup rules, statistics and settings component in NarrasonTerminalCore for Mac/iOS consistency.
- Default to retaining everything. Count limits keep the newest records; age uses creation time in rolling 24-hour days. Save and explicitly confirm a limit before any automatic cleanup; protect the loaded playback recording temporarily. Library refresh and completed narrations enforce the saved policy. Never clean the user's existing library during development verification.
- Store the policy with the selected history folder so Apple clients sharing that library share its policy. Show completed-package logical file size separately from this device's allocated disk space, since iCloud-only audio may not occupy local space. State that iCloud folder deletions propagate to other devices.


## Apple navigation and library simplification (2026-10-03)
- The shared top navigation pairs 播客库 / 朗读者 / 设置项 with matching SF Symbols (square.stack / person.2 / gearshape). Increase iOS navigation text from 14pt to 15pt; keep all three labels readable in one row at phone widths.
- iOS root pages have no duplicate destination title or empty navigation-title bar below the shared shell. Keep native back navigation for recording details and individual reader editing.
- iOS library search, Continue Listening heading and 最近讲述 / sorting row scroll with the list content; none of those rows pins or follows scrolling. Preserve library search, sorting, record selection and swipe deletion.
- The native iOS reader directory has no 朗读者 title or 搜索朗读者或标签 search area. Retain the reader list, default-order note, reorder/save/add/reload controls and directory-to-editor navigation. Mac directory search remains available.
- macOS library has no separate 播客库 title row. Integrate search and refresh beside 继续收听 in the library's scrolling top region, with a flexible search width that also fits the side-detail layout. Keep search available for empty libraries and zero-result searches.

## Native iPad adaptation (2026-10-03)
- Adapt the existing Narrason iOS App for iPad in the same universal iPhone/iPad target; keep `project.yml` and Xcode's device-family settings consistent. Retain shared Apple reader editing, player, streaming, history and the existing Shortcut trigger.
- Use the actual available window width and horizontal size class for adaptive navigation. Wide iPad windows use a compact application sidebar and list/detail browsing; narrower windows retain readable top navigation and stack-based recording details. Reader directory/editor panes appear together only when both fit. Preserve the selected recording, original/script tab, reader drafts and playback across rotation and destination changes.
- Bound settings and article reading widths on large screens, while preserving scrolling, native file pickers, keyboard access and a shell-owned floating player.

## iOS and iPadOS foreground connection check (2026-10-03)
- Every initial App opening and return to the foreground automatically runs the existing health/configuration connection test and updates the visible service status. Keep this in the iOS lifecycle adapter so both iPhone and iPad use it.
- Coalesce overlapping automatic/manual checks. Automatic failures update the status quietly; manual connection tests retain explicit error feedback. Do not interrupt narration or playback for a connection check.

## Avatar clarity (2026-10-03)
- Keep the currently approved avatar artwork; use its retained high-resolution source when reuploading. Avoid aggressive image reduction: imports use up to 1024 pixels and JPEG quality 0.95, without enlarging low-resolution sources. Define dimension, quality and data-URI limits in the shared terminal contract for web, server and Apple clients. Preserve original artwork and previous configured avatars for rollback.


## Apple brand entry and connection badge (2026-10-03)
- The Mac player's main artwork slot shows the Narrason App mark while inactive or awaiting reader selection, then replaces it with the resolved reader's avatar during narration, including history replay. Stopping or finishing restores the App mark even if a recording remains loaded. Do not add a second avatar beside the reader name. Both the menu-bar and main-window mini-player use this behavior. The artwork opens the main App/podcast library; it never starts or cancels narration. Idle play starts the latest clipboard narration, loaded play pauses/resumes, and Stop cancels generation or stops playback. Keep other narration triggers intact.
- Both Apple platforms place the service connection dot at the App mark's bottom-right corner, using a shared 9px badge with a separating border. On the Mac mini-player, keep that badge in the same position when the artwork switches to the reader's avatar; it must remain visible on both. Use exactly three colors: green for connected/configured, orange for checking/connecting/restarting or incomplete configuration, red for unavailable/disconnected/disabled. Keep detailed status in accessibility and hover descriptions.
- iOS narrow-window navigation shares the first brand row: App mark/name on the left, 播客库 / 朗读者 / 设置项 on the right. Preserve the three readable 15pt labels and their icons; omit the brand name at especially narrow widths before compressing navigation. Wide iPad retains its existing sidebar.
- Slightly enlarge the Mac player's App mark and play/stop controls. Remove the redundant app-entry width and keep the popover and main-window floating player at 320px, with the shared metadata/seek layout intact. These rules supersede the cover-as-narration and separate-window-button instructions above.


## Apple client data locality (2026-10-03)
- Current implementation scope: persistent local caches for immediate display, refresh existing reader resources and completed history from the authorized shared iCloud Narrason folder, then use the server when shared data is unavailable or the user explicitly reloads. Offline relaunch retains cached reader details, avatars, history metadata/text and previously cached audio.
- Keep the current service-owned persona configuration and server-side save/conflict checking, cloning, deletion retries, automatic persona selection and synthesis. Apply Apple cache/file access consistently through NarrasonTerminalCore; do not change the speech request protocol for this stage.
- Publish an explicit read-only iCloud reader catalog containing membership, ordering, default reader and portable resource references. Never discover current readers by scanning archived persona folders.
- Do not overwrite unsaved reader drafts during background file refresh. Cache isolation includes the selected library and service address; changing either must not reuse unrelated reader data. Authoritative scans, not cached history lists, determine retention cleanup.
- The larger client-owned-persona architecture is deferred research, not an active implementation requirement. See docs/architecture/client-owned-personas-feasibility-2026-10-03.md. It does not authorize removal of existing server configurations or resources.

## Apple library text details (2026-10-03)
- iOS/iPadOS and macOS recording text details use a single top row: a left-facing back button at the left, the 原文 / 口播稿 segmented control in the middle, and a simple play/pause icon button at the right. Omit 讲述详情 / 文字详情 titles and the visible 文字 picker label; macOS uses back instead of a close cross. Back returns to the library or clears the wide-window detail selection without stopping playback. Remove the large iOS 播放这段讲述 button.
- iOS article titles, metadata and text sit directly on the reading surface with ordinary margins, matching macOS; remove rounded title/text cards, the repeated text-tab heading and the bottom text switcher. Keep original Markdown rendering, selectable plain oralized scripts and the shell-owned player.

## Apple mini-player visibility (2026-10-04)
- macOS and iOS/iPadOS mini-players show only during actual playback. Hide them while idle, generating without playback, paused, stopped, finished, cancelled or failed, even if an audio recording remains loaded. This supersedes the earlier always-visible idle player rule.
- Apply one shared `TerminalMiniPlayerHost` in `NarrasonTerminalCore` to both application shells and the macOS menu-bar popover. Platform adapters observe their playback manager directly; hiding the view must never stop generation, unload audio or discard playback position.
- Keep the macOS popover's compact app/start/resume/cancel action row available without character/time metadata or seek controls when playback is inactive. Library/detail playback actions and system controls remain usable; selecting the currently paused recording resumes it rather than reloading it from the beginning.


## Apple favorites (2026-10-04)
- Both macOS and iOS/iPadOS provide stars on podcast-library rows and the shared mini-player, plus a 收藏夹 option in the library collection selector. Star state is shared across these two Apple terminals.
- Store favorite recording packages in `Favorites/YYYY-MM-DD_HH-mm-ss_UUID/` beside `History` within the selected Narrason iCloud folder. Move the complete package without rewriting its audio or scripts; an explicit persona-ID rename may update only the `voice` field in `record.json`. Unstar moves it back to History. Selected-folder changes import both collections.
- Favorites are excluded from every automatic retention policy (count, age and GB capacity). Recheck the actual folder under file coordination before deletion so a stale cleanup plan cannot delete a newly starred package. Manual deletion remains explicit.
- A star during streaming is request-scoped and publishes directly to Favorites only on successful completion. Failed or cancelled streams never create favorite packages. Keep logic, controls and filtering in NarrasonTerminalCore.


## Apple library collection switch (2026-10-04)
- Place 最近讲述 and 收藏夹 side by side as one native segmented selector above the existing recording list on macOS and iOS/iPadOS. Remove the standalone Favorites button beside search. The selection filters that list in place, with shared search and sorting; it never opens a separate page.
- Keep the selector available in empty and zero-result states so the user can always switch back. Keep the separate Continue Listening section stable while switching collections; the collection selector changes the list below it. Use the existing 最近讲述 name because ordering is based on recording creation, not last-played time.

## iOS / iPadOS Control Center narration (2026-10-04)
- Provide a native control named 朗读剪贴板 on both iPhone and iPad (iOS/iPadOS 18+), backed by an embedded WidgetKit ControlWidgetButton extension. Clicking it opens Narrason, reads the current clipboard once after the App becomes active, and starts the same streaming narration manager as the existing text intent. System paste authorization and device unlock remain required when applicable.
- This explicit control is authorized to read copied text; it supersedes the earlier blanket prohibition only for this user-triggered action. Never monitor the clipboard or add a separate persisted clipboard cache. Empty/unavailable text gives visible feedback without stopping existing playback.
- Preserve the original non-opening Get Clipboard -> Narrate with Narrason shortcut and Action Button behavior. Reuse automatic persona selection, Latest Request Wins, immediate PCM playback and completed-library persistence; do not create a second narration pipeline or restore removed Siri phrases.
## Apple reader directory actions (2026-10-04)
- Place 新建朗读者 on the left of the same row as 调整顺序, above the reader list; do not keep an add-reader action at the bottom.
- Show 第一位为默认朗读者 only during reordering, replacing the new-reader action in that row. Hide the default-order explanation during ordinary browsing and editing.
- Place the reader reload icon immediately to the right of 新建朗读者 in the top action row, removing the bottom reload action. Reload explicitly fetches service configuration and confirms discarding unsaved edits.
- Use the same small borderless button style for 新建朗读者, 调整顺序, and its 完成 state.
- Remove the iOS reader-directory footer with 保存修改 / 已保存, its separator and fixed bottom padding so the list fills the available screen height. Keep save in the reader editor; finishing reordering saves pending changes before leaving reorder mode.
- Omit the bottom drag-to-reorder instruction on both Apple platforms; retain only the top default-reader explanation during reordering.

## Independent installed service (2026-10-04)
- Keep development source in the new primary checkout `/Users/caoyunyu/源码/Narrason`. Installed services must never run from or locate resources through a development checkout.
- Every Mac installs the self-contained service to the current user's `~/.narrason/server/`; configuration, `.env` secrets, request logs, local master archives, migration backups, `logs/` and `tmp/` live directly under `~/.narrason/`. Resolve the user's home at installation time, never bake a username or checkout path into an App or distributable.
- Set `NARRASON_HOME` in the owned launchd registration. The service program and static web assets use the runtime root, while all persistent state and temporary synthesis files use that explicit home. Preserve the existing repository-local layout only for development and isolated tests.
- Keep the existing independent iCloud `Narrason` directory for personas, avatars, voice resources, History and Favorites. A service migration preserves its configured resource location and never copies, purges or moves that shared library as part of runtime installation/uninstallation.
- Distribute `Narrason.app` and the self-contained `NarrasonServer` installer separately. The App locates installer media as a relative sibling and manages the installed home; neither stores developer absolute paths. Fresh installation stays disabled until explicitly started. Explicit migration copies the latest stopped-service state and retains the previous startup registration for rollback.
- An explicit service uninstall removes only the owned `~/.narrason` installation and its launchd registration, preserving the App, development source and separately located iCloud library. Refuse unknown pre-existing install roots and symbolic-link installation roots.

## Rich-language tag experiment (2026-10-05)
- Keep the official supported catalog and scope rules in `server/qwen-rich-language-rules.ts` with source date. Inject only when the persona enables rich-language tags and explicitly uses single-input synthesis; never switch other personas to single-input automatically.
- `language.richLanguageTagsEnabled` overrides the legacy nonempty-prompt enable convention. Turning it off retains the user tendency and restores ordinary prompt behavior. Preserve the custom tendency when adding official rules; title metadata must not forbid supported tags in the narration body.
- Control tags affect subsequent text until another control or provider long-sentence split; effect tags insert sound at their current position. Do not invent labels or use effects as timed silent pauses.

## Persona expression controls (2026-10-05)
- Keep the Narrason external persona `voice` ID editable in web and Apple reader editors. Validate uniqueness and the API ID format, and warn that changing it invalidates the old API ID. This is distinct from provider-cloned Flash / Plus voice IDs. New personas receive an ID automatically.
- Language style is enabled by default. When disabled, skip LLM rewriting and send the original input verbatim to TTS; hide the style prompt while disabled.
- Split rich-language controls into `情绪控制` and `表情拟声`, both off for new readers. Show the shared tendency prompt only while at least one is enabled, and send only the enabled tag category to the LLM in supported single-input readers.
- Put the `Instructions` toggle after speed, pitch, and volume. It defaults off and only reveals the TTS performance prompt while enabled; request-level instructions remain independent.
- Compression, Temperature, speed, pitch, and volume are controlled only by sliders. Show their current values beside the slider without an editable numeric text field or preset buttons.
- Apple reader controls use explicit native switch toggles, including template normalization. Apply the switch style directly to each control and preserve its intrinsic size in compact iPhone layouts; do not rely only on an ancestor style across navigation destinations. Place 情绪控制 and 表情拟声 side by side in equal-width columns. Parameter sliders use the native Settings appearance without dense ticks on iOS/macOS 26+, preserving the existing discrete steps (0.05 for compression/Temperature/speed/pitch and 1 for volume); older systems retain native stepped sliders.


## Qwen Audio 3.1 Flash (2026-10-05)
- Web default model is a dropdown: 3.1 Flash, 3.0 Flash, 3.0 Plus, 自动. Automatic without Token Plan remains 3.0 Flash; do not silently upgrade it.
- Token Plan has an explicit enable switch and currently supports only 3.0 Plus. Disabled means all text, synthesis, cloning and previews use pay-as-you-go. Preserve stored Token Plan credentials.
- Retain web reader/client configuration at `/client`, linked from server settings and opened separately; omit its expanded reader navigation from the normal server page.
- Put the 客户端配置 entry at the bottom of the server settings sidebar in place of 运行记录; keep only 模型与引擎, 口语化改造, and 输出与合成 in the server navigation, without configured checkmarks. `/client` is a standalone persona workspace: show the persona list directly in its left sidebar, with only 返回服务器端 at the bottom; omit server navigation, service status, and server-side guidance.
- Each sound identity offers independent 3.1 Flash, 3.0 Flash and 3.0 Plus cloning/preview. Store 3.1 as `flash31VoiceId`; preserve existing `flashVoiceId` and `plusVoiceId`. Do not generate new voices until the user does so.


## Run-record usage (2026-10-05)
- Show original input characters with LLM input Token, intermediate LLM output / TTS input characters with each model's Token, and TTS audio duration with output Token, separated by a dash. LLM input usage includes prompts/context.
- Add TTS input/output Token to the overview. Persist official provider usage snapshots without summing sentence/final events. Reuse reliable historical statistics; missing Token stays unknown, never estimate it from characters or duration.

- Run-record usage must be visible directly in each request list row: original input, LLM output / TTS input, and audio output. Do not confine these statistics to the detail panel below the full list. The TTS overview explicitly labels input and output even when unknown.

## Model-specific voice generations (2026-10-05)
- Each reader sound module retains every generated voice separately under 3.1 Flash, 3.0 Flash, and 3.0 Plus. Each model has exactly one selected generation for preview and synthesis; generating again appends and selects the new voice without losing old generations.
- Multiple generations use a compact single-choice list with individual deletion. Zero/one generation keeps the compact model row without a redundant selection list. Deletions become effective on save, protect references from other readers/modules, and retain local master recordings.

## Run-record information hierarchy (2026-10-05, final clarification)
- A request is one compact list band, with primary and secondary information stacked within each column. Primary information is larger and bold; related secondary information is smaller and muted. This supersedes the earlier requirement to flatten every field into one physical text line.
- Never add a second full-width statistics strip beneath the metadata row. Pair time/date, terminal/protocol, persona/speed and target compression, input characters/LLM input Token, oralized characters/LLM output and TTS input Token, audio duration/TTS output Token and format, LLM/TTS runtime, and status/cost/request elapsed time.
- Keep date and time once, abbreviated terminal names, and deduplicated requested/actual model information. All usage is visible in the list; missing usage stays —. Narrow panes scroll columns instead of hiding fields. Full names/protocols remain available on hover and in details.
- Use one narrower persona/settings column and one aligned three-stage usage column: LLM input Token above original characters, LLM output/TTS input Tokens above oralized characters, and TTS output Token above audio duration. Remove the model/route column from the list; provide model and status as dropdown filters at the request-list top right. In the LLM runtime column show first-token time and actual compression prominently, with segment count below. In the TTS runtime column show TTFA and RTF prominently, with generation time and file size below. Keep output format and total request duration together in the output column, and the final fee column shows LLM and TTS estimates with status below.
- Estimate Beijing pay-as-you-go LLM cost only for qwen3.7-flash from its recorded input/output Tokens, and TTS cost only for qwen-audio-3.1-tts-flash from its recorded input/output Tokens. Display estimates in fen to two decimals. Leave other model and Token Plan costs blank as requested; do not backfill estimates for unrelated legacy models. Show — when usage is missing.

## Run-log navigation and ending column (2026-10-05, latest correction)
- Keep 运行记录 visible in the server sidebar so it remains reachable from the homepage. This supersedes the earlier direction to replace it with 客户端配置.
- Remove the 输出 column from the request list. The final column header is 状态/费用(LLM+TTS); show the full status as the prominent colored status badge, then show only two numeric fee values separated by ` + ` with 分 as the unit, without LLM/TTS labels on that smaller line. Preserve unknown values as —.

## Persona ID rename and asset folders (2026-10-06)
- A saved public persona ID rename must move the corresponding `Avatars/<old-id>` folder to `Avatars/<new-id>` in the configured shared asset location, including iCloud-backed locations. Preserve avatar/master bytes and provider voice IDs. Update matching `voice` fields in sibling `History` and `Favorites` record.json files, preserving UUIDs, audio, and texts; only migrate records whose timestamps are at or after the persona's stable `createdAt`. Recognize stale folder aliases by that timestamp plus matching master/provider-voice fingerprints, or matching avatar fingerprint and persona name; a timestamp alone is not unique enough. When an earlier rename already left duplicate folders for the same persona, consolidate them into the current folder and remove those stale copies after config commit; do not apply this cleanup to deleted personas.

## Native navigation and history storage (2026-10-10)
- Use the concise shared top-level labels 播客 / 朗读 / 设置.
- In 朗读者信息, avatar actions use regular-size text and a visible native button treatment.
- In Apple history storage, offer separate direct actions for the default shared iCloud Narrason folder and for choosing 其他. Selecting Narrason must not open the folder picker and must preserve completed history when switching locations.


## Apple 稍后听 (2026-10-16)
- Keep the existing 控制中心 朗读剪贴板 action. Add a separate 稍后听 control that opens the app, reads the clipboard once with the same foreground/paste authorization, and saves source text only. It must not synthesize, start audio, or interrupt an active narration.
- Both Apple libraries expose 稍后听 beside 最近讲述 and 收藏夹, with source-text viewing, explicit playback through the existing narration pipeline, and confirmed deletion. Retain saved text until explicit deletion, including after playback or synthesis failure.
- Pending text uses the coordinated, atomically written `History/.listen-later.json` index inside the existing selected library. Preserve all existing roots, completed History/Favorites package layouts, and retention behavior. Carry this index along during existing folder imports; Obsidian history and Web Settings stay separate.


## System Control Center delivery (2026-10-20)
- “控制中心” includes the actual iOS/iPadOS and macOS system Control Center, not only an in-app library selector. macOS 26+ must embed its own signed WidgetKit control extension and host App Intents metadata; a standalone SwiftPM executable is insufficient.
- Keep control intents compiled into both extension and host, with clipboard reads and library writes in the host. Update host and extension build numbers together, reload controls at launch, and validate the embedded extension plus action metadata in the distributable. Distinguish successful packaging, device installation, and actual gallery/button acceptance.

## Unified Apple Control Center icons (2026-10-21)
- macOS and iOS/iPadOS expose both 朗读剪贴板 and 稍后听. Use the actual Narrason brand silhouette rather than generic play/waveform symbols. Both icons must use identical brand-mark size and matching bottom-right circular badges: a play triangle for 朗读剪贴板 and a clock for 稍后听, with no tiny text inside the icon. Both extensions compile the same custom symbol assets from `clients/apple/NarrasonControlAssets.xcassets`.

## iOS Action extensions (2026-10-21)
- Add two separate Action extensions in the system share sheet's action list: 朗读 and 稍后听. Match the corresponding Control Center icons using the same Narrason silhouette and clock badge assets; these actions use explicitly shared content rather than reading the clipboard.
- File/share actions use the exact Narrason black-and-white silhouette with matching play/clock badges, including their system action-list icons and in-extension header. Package each extension's dedicated icon catalog; do not fall back to generic system icons or a purple app icon. Reconfirmed by the user on 2026-11-03.
- Share extension execution must explicitly hand off to the main App before synthesis: use the public Open In document flow with the bounded, transient `com.narrason.shared-input` envelope. Do not rely on a generic Action extension's `Button(intent:)` to route an AudioPlaybackIntent into the main process. Keep the extra system app choice visible in the button/caption, preserve save-only behavior, and show receiving/extraction failures in the app. Main-app background audio and share-extension process execution are separate lifecycle concerns; do not claim background generation or a real-device share flow is verified by a successful Simulator file-open test.
- Shared text reuses the app's existing streaming narration and coordinated 稍后听 storage. Save-only actions never start synthesis or interrupt playback. Preserve automatic request settings and Latest Request Wins.
- Keep incoming text, web links and files distinct. Implement text first; URL body extraction and file conversion are separate follow-up work. Never pass a bare URL, file path, or webpage title off as the article body.

## Apple control naming and optical size (2026-10-22)
- The two Control Center actions are named 现在听 and 稍后听 on both platforms. Keep the paired play/clock badges and use system-symbol optical sizing, verified at the same font size as native symbols without resizing images into a fixed frame. Both must be available in the actual system gallery; installing a new App does not add a new control to an existing user layout.

- Control Center optical-size refinement (2026-10-22): the user found the system-matched pair slightly small. Enlarge both complete glyphs, including their lower-right badges, together by 12% while keeping their visual centers and shared Apple assets aligned.

## Shared web links (2026-10-22)
- The user authorized Alibaba web search and web extraction for shared HTTP/HTTPS links. Resolve one standalone URL into article Markdown before existing narration or save-for-later. Use the configured Responses model and current billing route with `web_search` + `web_extractor` and thinking enabled only for extraction; retain ordinary narration settings and PCM streaming. Do not substitute search snippets or a webpage title for article text. Reject failed/incomplete extraction explicitly.
- Save-only link intake may fetch and save article text but never starts synthesis or interrupts playback. New narration and Stop invalidate older pending link results. File handling remains deferred.

## Apple document intake (2026-10-22)
- The user approved Apple PDFKit for both iOS and macOS: extract usable PDF text layers locally; render only scanned pages to images and use the configured Qwen3.7 Flash vision model. Do not require a separate OCR provider or manual conversion. Keep thinking off for image recognition; only Alibaba webpage extraction enables thinking.
- Keep conversion in NarrasonTerminalCore. Initial iOS share intake accepts one PDF, UTF-8 TXT/Markdown or static image, up to 10 MB, 50 PDF pages and 200,000 extracted characters. DOCX is deferred. Preserve source page order, fail rather than save partial conversion, and process scanned pages sequentially. Save-only never starts playback.

## Device-local narration architecture direction (2026-10-28)
- The user approved designing away the requirement for an always-on central Mac Service: each device should run the same narration pipeline locally and connect directly to Qwen LLM/TTS, with iCloud or an authorized shared folder synchronizing configuration and completed library data. Local means device-owned orchestration, not on-device model inference.
- Move substantive routing, oralization, TTS, credential access and master-resource ownership toward shared native/terminal-core modules rather than introducing another mandatory central Node service. Preserve streaming, persona semantics and existing terminal triggers throughout a versioned migration.
- Current authorization is architecture design, not implementation or production migration. See `docs/architecture/device-local-narration-2026-10-28.md` for proposed boundaries, phases and unresolved decisions. Do not remove the existing service, read/export secrets, change shared data ownership or claim iOS background / third-party-client independence based on the design alone.

## Independent Apple Local skeletons (2026-10-29)
- The first implementation slice is authorized on `feat/apple-device-local-apps`: add `clients/apple/NarrasonEngineCore` and independent iOS/macOS Local projects, with an offline local-backend stub. This does not authorize production migration or full P1/P2 completion.
- Display both new apps as Narrason Local; use `com.narrason.ios.local` and `com.narrason.macos.local`. Keep their projects, schemes and products separate from the production iOS app, Mac menu-bar utility, Actions and Controls; never overwrite their installed apps or change their identifiers/products.
- Keep the old Node service and real credentials untouched. No `.env` access, shared-library migration, provider calls or push in this slice. Config v2, full narration/TTS and real-device background acceptance remain deferred.

## Local app settings reuse (2026-10-30)
- The user confirmed that Narrason Local opens on Mac and requested reuse of the existing settings system. Preserve existing settings organization, fields and interaction behavior rather than designing a separate Local settings system.
- Reuse the existing native persona/player/library surfaces where applicable. Adapt configuration read/write and execution dependencies to the local backend; reusing settings must not make the old Node service mandatory again. Preserve the separate production targets and installed apps throughout this work.
- Implement Mac settings first. Preserve the current server configuration as a secret-free baseline, retaining web-only model/oralization/output settings verbatim. Move their UI into the App only in a later step, after the Mac path works. The current implementation stages persona edits in a Local-only copy and does not write production config or call provider operations.


## Mac Local has no server UI (2026-10-30)
- The user clarified that Narrason Local is a self-contained App: do not expose server/client tabs, server addresses, connection tests, server lifecycle or links to the old web settings. Keep native settings/persona behavior and the preserved local configuration copy; migrate web-only settings UI later.
- Provide Alibaba pay-as-you-go and optional Token Plan API Key inputs backed by the new App's own Keychain namespace. The user explicitly authorized one-time read-only migration of existing Alibaba keys; this narrowly supersedes the earlier no-secret-read rule for that migration only. Never modify the old `.env`, print keys, or put them in JSON exports, git, logs or build resources. Normal App startup must not read the old runtime or require Node.
- Preserve the old App and service. Configuration/credential independence does not mean narration is complete: full local orchestration, TTS and playback remain deferred until implemented and verified.


## Mac Local playback entry (2026-10-30)
- With no menu-bar popover in Narrason Local, the user requested a clickable narration icon on the podcast/history page. Keep an explicit on-screen entry alongside global shortcuts; both must surface operation results on the visible playback page rather than only in Settings.
- History recordings may play directly through the existing native audio adapter, independently of the old Node service. Do not label the offline engine probe as successful narration or imply new audio generation works before the local pipeline is implemented. Failed global shortcut registration must not leave the enable switch reporting success; shortcut editing must remain possible while disabled.


## Mac embedded narration implementation (2026-10-30)
- The user explicitly requires persona routing, oralization and Qwen TTS inside Narrason Local, independent of the old Server; a probe/stub or only adding buttons does not satisfy this request.
- The first complete Mac implementation bundles the existing pipeline and a self-contained Node runtime as a per-request private App child process, with stdin/stdout IPC and inherited sandbox. No listener or service registration, no runtime dependency on old Node or its directory, no old `.env` access. Keep this implementation boundary explicit: full Swift rewrite and iOS engine integration remain later work.
- Reuse actual production pipeline semantics and native continuous PCM playback. Read App-owned keys only for an explicit narration or live check, through system authorization; never include them in args, environment, disk payloads or logs. Publish shared-format history only after successful complete synthesis. Preserve the old service and production targets.


## Mac Local podcast and player parity (2026-10-30)
- The user explicitly requires the original Mac podcast/library and player layout, styling and interactions to be fully reproduced in Local. Reuse the existing library source, Markdown reader, Lucide artwork/resources, shared history rows, and compact 320-point floating glass player. Do not replace them with a simplified list or a full-width bottom player.
- Keep recent/favorites/listen-later scopes, search/sort, Continue Listening, independent text-detail/play actions, original/script reading, favorite and protected deletion behavior. Adapt only model/execution dependencies for the App-owned engine. Keep no server/address settings in Local.
- Preserve the explicitly requested clickable Narrason mark for clipboard narration. Pause visibility follows the existing shared mini-player host; document any future behavioral change separately.


## Mac Local developer settings and shared run logs (2026-10-30)
- Narrason Local has a fourth 开发者 page containing the original Web global engine/provider, oralization-rule, output/chunking and scheduling settings. Keep persona-owned settings on the existing persona page. Persist the App's independent configuration with validation/revision checks and backups; never write the old service configuration.
- Preserve legacy listening host/port only as compatibility fields; no listener is enabled and Local UI has no server/address concept. Reuse the current configuration values.
- Run logs belong to the new App's requests and synchronize through the user's selected Narrason iCloud Drive folder. Use immutable per-request metadata files at RunLogs/<deviceUUID>/<requestUUID>.json, allowing clients to publish independently and query all devices without overwriting one aggregate file. Never include keys, input text or full oralized text. The existing recording History directory remains separate.
- Distinguish the common file contract from delivered client support: new Mac implements read/write; production Mac/iOS and Local iOS are not silently changed. Verify another device separately before claiming cross-device delivery.


## Mac Local oralization rule order and narrator identity (2026-10-31)
- Global oralization rules support explicit up/down sorting with the basic prerequisites fixed first. Preserve each rule's stable ID and text while moving; derive and persist the unified prompt in the same order. Sorting is prompt order, not a deterministic conflict-precedence mechanism.
- Saved rules apply to the next newly generated narration with an immutable per-request configuration snapshot, without an App restart. Existing history replay and already-running narration keep their original script. Do not silently edit user-authored rule text.
- Local's rewrite context must explicitly name the resolved persona even for automatic routing; Narrason identifies the platform/editor, not the speaker. Leading alias markers retain their selected alias. Whether to introduce the narrator or use first person remains governed by user rules, not a hidden universal opening template. Preserve production pipeline source.
- Include configuration revision, ordered rule IDs/count and prompt hash (no prompt text) in new Local run logs so future rule-application investigations can identify the actual snapshot.


## Mac Local compact rule editor (2026-10-31, supersedes per-rule editing/arrows)
- The user rejected per-rule up/down/edit buttons. Use one 编辑/完成编辑 control above the full rule list. Outside edit mode show only compact read-only content; inside edit mode expose all subject/handling fields together, a drag handle and a delete control per row. Adding rules belongs to edit mode.
- Combine the number and subject on one line, e.g. 规则一：标题、章节与普通段落; omit the redundant 内容 row. Use compact content-sized multiline fields instead of tall per-rule editors.
- Every rule can be dragged by its handle, including the basic rule; this supersedes the earlier fixed-first restriction. Preserve stable IDs/text, update the derived prompt in the same order, and require the existing global 保存 to persist. Completing edit mode does not imply saving.


## Mac Local edit/save and full-document import (2026-10-31, supersedes separate save/import/export)
- Use one primary developer edit/save control: 编辑 when read-only; 完成编辑 while editing an unchanged draft; 保存 only after actual changes. Successful save returns to read-only; failure retains the draft. Remove separate rule edit and top-level JSON import/export controls from this page.
- Put 批量导入 beside the bottom full oralization document. It opens that document for direct Markdown editing/paste. Save parses into the same ordered rule list and regenerates the execution prompt; no parallel saved prompt source. During bulk editing the card list is read-only. Track unsaved raw text in quit/restart protection.
- Accept the existing copied full document, Markdown headings, or one plain rule. Preserve matched rule identities and all imported processing text; reject empty documents/sections. This user request explicitly supersedes the former prohibition on directly editing the full document. Keep unrelated personas/provider/credentials intact.

- Every oralization rule, including the basic rule, has an enable switch available outside edit mode. Existing rules without a switch value and newly added rules start enabled. Persist switch changes through the existing Save action. The execution preview and new requests use enabled rules only. Bulk editing still includes disabled rules and preserves the state of matched rules.

## Device-local iOS configuration ownership (2026-10-31)
- Narrason Local iOS preserves the existing podcast library, detail reading, floating player and text-input Shortcut flow. Remove service-address/connection/web-configuration controls; never require the old Narrason Server or a Mac relay at runtime.
- Developer configuration editing exists only in Mac Local. iOS has a read-only persona catalog and consumes the Mac-published iCloud snapshot; it does not expose model, rule, voice or provider configuration editors.
- Mac is the sole shared-configuration writer. Publish credential-free immutable revisions and a last-written HEAD under the selected shared Narrason folder. iOS verifies schema, revision and digest, caches the last valid version, and snapshots it per new request. Incomplete/unavailable cloud files must not erase working cached configuration or alter an active narration.
- API Key storage/synchronization redesign is deferred. Keep device-local Keychain storage; never put secrets in the iCloud configuration. iOS settings may accept its own API Keys until a separate approved cross-device credential solution exists.
- iOS publishes privacy-safe request logs to the common RunLogs directory without adding a developer/log UI. Preserve old production targets, bundles, extensions, installs and service behavior.

## Local Control Center parity (2026-10-31)
- Both Narrason Local apps retain the original 现在听 / 稍后听 Control Center actions using the supplied Narrason symbol assets. Embed Local-owned WidgetKit extensions with distinct Local bundle IDs and control kinds; do not redirect to the production apps or service.
- 现在听 invokes the App-owned clipboard narration pipeline; 稍后听 saves to the existing shared library without generating or playing audio. Preserve the independent text-input Shortcut action.

## Local Mac menu-bar restoration (2026-10-31)
- Restore Narrason Local's persistent AppKit NSStatusItem with the existing template waveform artwork and one click to toggle a narrow popover. Keep the App window available independently; closing it does not quit the utility.
- The popover contains only a larger primary 现在就读 action, compact 稍后读 and 打开 APP actions, and the original shared mini-player. Retain persona artwork, identity, character/time metadata and existing playback behavior; reuse the player rather than simplifying away its avatar or controls.
- Now-read and save-for-later execute within the popover without opening the main window. Only the explicit open-app action (including player artwork) brings up the library. Keep configuration and service-management controls outside this popover.

## Authorized Local mainline cutover (2026-10-31)
- The user now explicitly authorizes promoting the device-local branch to the sole production mainline, replacing the legacy central-service product and consolidating existing history/settings. This supersedes the earlier separate-experiment/no-production-migration boundaries. Preserve rollback backups before replacement; never discard user records or overwrite newer Local settings with a stale server snapshot.
- Audit feature parity before retiring old implementations. Mac's bundled per-request engine still imports server pipeline/schema/log modules; separate reusable engine code from HTTP/listener/lifecycle code before deleting service sources. Obsidian still uses the old service and must be accounted for before service shutdown.
- Keep current Local persona/global settings authoritative, retain secret-free legacy snapshots, and merge completed history by UUID plus content verification with favorite preservation. Same-ID content conflicts must stop a merge. Do not treat an offline staging copy as an activated iCloud migration.

## Complete Local product consolidation (2026-10-31)
- The user explicitly authorizes finishing the Local cutover: embed voice template upload/playback, direct provider cloning and clone audition in Mac; package the reusable narration engine and runtime inside the App without a listener or managed service.
- Keep shared configuration, reusable voice masters, persona assets, clone metadata and completed library data in the selected Narrason iCloud folder. Keep API Keys in device Keychain under the existing credential policy; never include secrets in JSON/configuration sync.
- Obsidian is retired from the active product scope; do not block Apple consolidation on porting its engine. Preserve recoverable source/history before cleanup.
- Validate iCloud packages and merge existing libraries without loss; consolidate Git into the Local mainline with a rollback backup and a normal fast-forward when ancestry permits. Never claim a Git update or data activation that the environment prevented.

## App-only production mainline (2026-10-31)
- The user reconfirmed that the mature local Apple Apps are the sole mainline and explicitly requested cleanup of the old Server strategy and final branch merge on GitHub. This supersedes earlier service/companion requirements and preservation of production service targets.
- Active projects are clients/macos/NarrasonLocal and clients/ios/NarrasonLocal; shared platform implementations/assets live in clients/apple/NarrasonLocalShared. Do not restore the old service listeners, launchd installer, service-address settings, Obsidian client, or server-dependent Apple targets.
- Keep engine/ independent of service adapters. The App bundles its runtime; build-time Node comes from NARRASON_NODE_BINARY or the invoking Node, and must be self-contained. Do not depend on an installed old Server for building or running.
- Keep Sites source and its required handoff files as isolated compatibility artifacts. npm run build/check/test validate the App engine; native App builds use build:mac/build:ios. Completed library data and active installations are separate from a Git branch merge; do not modify or claim migration of them implicitly.

## iPhone Duo layout (2026-11-30)
- Build with the iOS 27.1 SDK or later for edge-to-edge content on both Duo displays. In folded and unfolded layouts, let the Vertical Bar float above the page, like the App Store. Extend the scroll viewport, reading content, and card surfaces beneath it. Use the system inset for controls that need clearance and avoid adding a full-height inset to page content.
- Put the Narrason identity and 播客 / 朗读 / 设置 in the system Vertical Bar, along the same edge as Dynamic Island and the status indicators. Stack these items in the native Liquid Glass toolbar and give the icons accessible titles.
- On the unfolded inner display in landscape, keep the podcast list on the left and open the selected 原文 / 口播稿 on the right when both columns fit. Inner-display portrait and the outer display use one pane: show the list first, open a full-width reading page when a recording is tapped, and return to the list when leaving the two-column layout. In every Duo pose, a tapped recording slides in from left to right, clipped to the right pane in the two-column layout. Preserve the selected recording and text tab across layout changes. Keep the system Vertical Bar visible wherever the system provides it, and use the reading navigation stack on other narrow devices.
- On iPhone Duo, keep the system Vertical Bar visible over the full-width reader editor, including on the folded screen. Give the directory actions distinct touch targets. Stack the reader ID below the avatar controls when they cannot fit side by side.

## Unified Narrason name (2026-10-31)
- The user renamed the local Apple product and both Xcode projects/schemes to Narrason. The retired server-based Mac App is to be removed. Keep existing local bundle IDs and stored preferences to preserve current data and shortcuts unless a deliberate migration is implemented.

## iOS reader editing (2026-11-01)
- The user requires iOS to support the full reader/persona settings, including sound templates, cloning and audition. Only developer settings remain Mac-only. This supersedes the previous read-only persona catalog and Mac-only persona editing policy. Implement cross-device writes with conflict protection; never silently overwrite newer settings or lose clone receipts.

## Shared reader settings implementation (2026-11-01)
- iOS uses the shared full TerminalReaderManagementView and device-local SharedVoiceService: template import/playback, direct provider cloning, and bounded native-model audition. Developer controls are Mac-only.
- Shared persona/default/order edits live in Config/readers-v1/catalog.json with immutable revision receipts and coordinated compare-before-save; only personas/default are overlaid onto Mac-owned global configuration. Both clients must consume that catalog; global publication must never erase it. Unresolved iCloud conflicts block writes and preserve drafts.
- Removing a reader/sound/clone follows the cloud cleanup policy below; local templates and history remain intact.

## Local Apple voice deletion and credentials (2026-11-01)
- Mac and iOS restore the original cloud deletion policy: saving persona/module/clone removal stages all unreferenced selected and retained-generation Voice IDs durably, deletes them through pay-as-you-go customization, preserves retry entries and deleted-ID tombstones, and never deletes local masters or narration archives. This supersedes the temporary local-only reference-removal policy.
- Use the stable Apple Development signing identity with team S79N36J3FG for Mac releases; do not install ad hoc builds over the normal app. Keep API keys in Keychain, never in the app bundle or shared JSON.

## Mac background launch (2026-11-01)
- Launch/reopen Narrason as a menu-bar utility: show only the existing player popover, without opening the main App window or stealing focus during initial launch. Clipboard control actions also stay in the popover. Only explicit 打开 APP/settings/library navigation opens the main window; closing it returns to menu-bar mode. Preserve unsaved-settings protection on quit/restart.


## Compact Mac menu-bar actions (2026-11-01)
- Supersede the earlier large 现在就读 / 稍后读 / 打开 APP buttons. Idle popovers show the supplied Narrason mark, without persona artwork or an empty mini-player. Clicking the mark narrates the clipboard in place; its lower-right play/stop badge communicates the action.
- Keep 稍后读 and 打开 App as small icon-only actions at the upper right with hover/accessibility labels. Retain the existing shared player during playback; when paused, hide the player and expose a compact resume action so the recording remains resumable. Do not open the main window for narration or save-for-later.


## One menu-bar artwork slot and persistent pause controls (2026-11-01)
- The idle Narrason mark and playing persona avatar occupy the exact same artwork slot in one shared player; never add a separate branded header above a second avatar/player. Idle/paused artwork is the Narrason mark with its clipboard narration badge; playing artwork is the resolved persona avatar.
- Keep playback controls and received-audio details visible while audio is loaded, including pause, so pause/resume never removes its own control. Loaded audio remains playable even when configuration is unavailable. This supersedes the earlier paused-player hiding instruction.


## Menu-bar persona presentation and action sizing (2026-11-01)
- Initialize presentation configuration at menu-bar App launch, independently of opening the main window. Refresh it from each narration's exact configuration snapshot so persona names and avatars resolve against the same catalog as synthesis. Show the persona display name, never its ID, in the menu-bar player.
- The five menu-bar actions (稍后读, 进入程序, favorite, pause/resume, stop) use matching 12-point medium symbols and 26-point targets. Place a vertical separator immediately after 稍后读 / 进入程序, before playback actions.


## Four menu-bar actions and unified playback (2026-11-01)
- The one artwork slot opens the App for both idle Narrason mark and playing persona avatar; remove its narration badge/action. Keep the existing same-slot artwork switching.
- Exactly four equal-size icon actions remain, ordered 稍后 / 现在播 / 终止 / 标星, with no separator or separate open-app button. The unified playback button starts clipboard narration when idle/finished, pauses active playback and resumes paused audio. While generating before audio arrives, disable playback and use the separate terminate button to cancel. Keep all four actions visible with unavailable actions disabled.


## Menu-bar shortcut presentation and narrower player (2026-11-01)
- Global narration/playback shortcuts show only the menu-bar popover, never the main App window. Keep explicit artwork/App navigation as the route to the main window.
- Menu-bar player width is 288 points. Its first row has the single artwork slot, only the persona display name (Narrason when idle), and the four existing actions. Move the recording title to a separate line above the progress axis; place input/output characters, compression/speed and playback time below the axis. Preserve the existing 15-second seek controls and paused-state controls. Other Apple player densities retain their layouts.


## Selectable player glass and compact width (2026-11-01)
- Menu-bar player width is now 272 points with 10-point inset. Settings exposes a device-local 播放器外观 choice: 磨砂玻璃 (regularMaterial, initial default) and 液态玻璃 (native glassEffect on macOS 26+). Apply changes immediately to the menu-bar and in-App mini-player without restarting playback; persist across launches. Unsupported systems retain the frosted fallback.
- Host the menu-bar material in a transparent, nonactivating borderless NSPanel anchored below the status item, avoiding opaque/frosted NSPopover chrome underneath Liquid Glass. Preserve one-click toggling, automatic content sizing, outside-click/Escape dismissal, background shortcut presentation, and explicit-only main-window navigation.


## Revert glass experiment and use 250-point menu-bar player (2026-11-01)
- The user rejected the appearance experiment. Remove the glass-style setting, preview action, preference-driven rendering and custom transparent panel. Restore the original transient NSPopover with its system frosted surface; use fixed regularMaterial for the in-App mini-player. Do not restore the Liquid Glass selector.
- Set the menu-bar player to 250 points wide, retaining the approved four actions, name-only artwork row, title/progress/metadata ordering, pause/resume behavior and shortcut-only popover presentation. This supersedes the preceding glass-choice and width instructions.

## Architecture audit before optimization (2026-11-01)
- Review the current macOS/iOS Apps and shared execution/data/UI modules as one product. Leave Obsidian in its current state; do not modify, restore or delete it as part of this audit or cleanup.
- Present bugs, redundant code and awkward boundaries for discussion before substantial business-code optimization. Preserve existing uncommitted work and active user data. Update README and the organization diagram to reflect actual implementation; distinguish shared contracts/components from the currently separate TypeScript Mac and Swift iOS engines, and distinguish proposed architecture from delivered behavior.

## Unified Swift execution core (2026-11-01)
- The user approved migrating macOS and iOS to one shared Swift engine, inheriting the mature TS behavior: streaming, routing, long-document strategy, context reuse/recovery, safe retries, timeout/cancellation, restricted paid fallback, progress and usage diagnostics. This supersedes the earlier bundled-Node boundary and the audit-only pause on business-code changes.
- Both App narration and voice audition must use NarrasonEngineCore. Native configuration validation must not require Node. Do not reintroduce a private JS runtime, subprocess IPC or a service listener into Apple Apps. Keep platform triggers/playback/lifecycle adapters distinct; leave Obsidian unchanged.
- Retain TS temporarily as behavior-reference tests, outside App runtime. Preserve active data, credentials, existing uncommitted changes and installation identity. Describe offline/build verification separately from live-provider, background and multi-device acceptance.

## Stable Apple library identity and future accounts (2026-11-02)
- The user authorizes implementing one explicitly identified shared Apple library, including existing-data inventory, recoverable adoption and installation acceptance. This supersedes earlier no-library-migration boundaries for this work. Obsidian remains untouched; iOS acceptance is Simulator-only for now.
- Use NarrasonLibraryCore and one LibrarySelection record for configuration, readers, voices, history/favorites/listen-later and run logs. library.json contains a stable libraryID and schema; identity does not depend on the folder name, device or future login account.
- Separate library identity from future account identity and membership. Do not invent login, permissions, account IDs or automatic provider credential switching. Existing API Keys remain device Keychain credentials; libraryID is not an authorization token.
- Bind every request, recording, voice workflow and log outbox to its starting library. A later selection cannot redirect its writes. Isolate drafts, snapshots, media caches and pending publication by library ID. Unavailable selected libraries must not silently fall back to another library for writes.
- Ordinary library selection never automatically imports the previous library. Explicit legacy adoption may import only after UUID/content-hash preflight; conflicting UUIDs stop the import, originals and old bookmarks remain recoverable. Refuse to silently merge two reachable folders sharing one library ID.
- Use a single file-coordination boundary per library transaction. Do not nest independently created NSFileCoordinators for a parent and child path. Commit completed recording metadata last; retain completed offline recordings and logs in their library-scoped outboxes for retry.

## Share and Control naming (2026-11-03)
- The user requires the shared-content actions and iOS Control Center pair to use 现在读 / 稍后读. Keep the Narrason app-icon entry as immediate narration and retain both bottom actions. Target one selection per action, with no redundant extraction confirmation or second app chooser. Native Action extensions cannot be assumed to launch their containing app; verify the system handoff and do not silently substitute an unverified routing mechanism.

- 2026-11-03 follow-up: the user explicitly chose share-sheet Shortcuts for the two bottom actions (现在读 / 稍后读) to avoid the second app chooser. Keep the upper document-opening Narrason icon. Ship signed workflows bound to foreground file App Intents and remove the legacy Action extensions from the app embedding to prevent duplicate entries. Shortcuts require one-time addition to the user library; never claim an app update installs them automatically.

## Input-specific action naming (2026-11-04)
- The user distinguishes clipboard/text actions (现在读 / 稍后读) from shared-file conversion actions (现在读文件 / 稍后读文件). Apply these exact names to Shortcuts, App Intents and control surfaces. Clipboard Control Center actions retain the short pair; file share workflows use the 文件 suffix. This supersedes the earlier same-name pair for both sources. Preserve intent type identifiers and execution behavior when renaming.


## Silent iOS listen-later actions (2026-11-04)
- 稍后读 and 稍后读文件 run in the background without opening Narrason. Use LiveActivityIntent for clipboard, shared text and shared file saves; report saving and the actual saved/failed result through Dynamic Island, then dismiss the transient activity. Do not start playback or display article text in the activity. This supersedes the foreground requirement for these save actions only. Preserve intent identifiers and the existing immediate-reading behavior.
