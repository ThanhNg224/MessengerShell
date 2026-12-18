# MessengerShell — plan (draft 1, 2026-12-18)

Native macOS (14+) Swift app: a thin `WKWebView` shell around Meta's web chat. Replaces Caprine 2.61.0 (Electron 29),
whose header/sidebar are broken by CSS `-webkit-app-region: drag` rules keyed on hashed Facebook class names.
No reverse-engineered protocol (account risk, E2EE, fragility).

## Findings that shape the plan

Sources: web-research agent (links in its report), Gemini 4 Neon review of `docs/brief.md`, Caprine 2.61.0 source.

1. **Target URL is unverified and may have changed.** The research agent cites TechCrunch (2026-02-19) saying messenger.com
   shuts down from April 2026 and redirects to `facebook.com/messages`. A plain `curl` of messenger.com still returned
   HTTP 200 with no HTTP redirect (a JS/client redirect is possible). Caprine hard-codes messenger.com
   (`source/index.ts:239`). Possible root cause of its broken selectors: the page moved. **M0 must settle this.**
   Make the start URL a setting, default to whichever works.
2. **Notifications**: WKWebView has no `window.Notification`. Inject a `WKUserScript` shim (document start) that posts to a
   `WKScriptMessageHandler` -> `UNUserNotificationCenter`. Shim only covers page-context `new Notification()`; it does NOT
   cover `ServiceWorkerRegistration.showNotification`. Needs a real signed `.app` bundle id.
3. **Calls (WebRTC)**: entitlements `com.apple.security.device.camera`, `...audio-input`, `...network.client`;
   Info.plist `NSCameraUsageDescription`/`NSMicrophoneUsageDescription`; implement
   `requestMediaCapturePermissionFor` (grant for our origins only). Screen sharing (`getDisplayMedia`) is at risk on Sonoma+.
   Popups opened for calls/auth need `createWebViewWith` returning a configured webview.
4. **Header bug fix by construction**: use a normal native title bar (or transparent titlebar + `fullSizeContentView` with a
   top safe-area inset). No CSS drag regions. Gemini warns full-size content can recreate overlap; prefer a plain titlebar first.
5. **Badge**: MutationObserver on `<title>`, parse `^\((\d+)\)` -> `NSApp.dockTile.badgeLabel`. Verify format on the real page.
6. **Persistence**: `WKWebsiteDataStore.default()` (or `forIdentifier:`), keep logged in.
7. **Links/files**: nil `targetFrame` => new-window request; external hosts -> `NSWorkspace.open`; `WKDownload` for downloads;
   implement `runOpenPanel`. Handle `webViewWebContentProcessDidTerminate` (reload).
8. **Memory**: WKWebView uses roughly half of Electron in one benchmark, but content processes are not our children
   (measure the right PIDs). No custom suspend-when-hidden: it breaks notifications/badge/call rings. Measure first.
9. **Signing**: use a stable signing identity, or macOS re-prompts for camera/mic after every rebuild.

## Prior art (read, do not copy GPL)
- danielbuechele/goofy — Swift/WebView Messenger client, closest match (license unconfirmed; read for ideas).
- kfix/MacPin (GPL-3), tw93/Pake (GPL-3 w/ exception) — WKWebView container patterns, ideas only.
- hatimhtm/Relay (AGPL, protocol reimplementation) — the route we avoid.
- Caprine (MIT per its package; confirm LICENSE) — source of feature list and selectors.

## Project structure (agent-friendly)
- AppKit shell (`NSApplicationDelegate`, one `NSWindow`, `WKWebView`) — less magic than SwiftUI for webview/titlebar/menu control.
- XcodeGen `project.yml` -> `.xcodeproj` (generated, gitignored), built with `xcodebuild` from the CLI; `swift test` style unit tests
  for the pure logic (title parsing, URL policy).
- Verification without screenshots: structured `os.Logger` + a `--selftest` launch flag that loads the page, runs
  `evaluateJavaScript` probes (URL, title, `typeof Notification`, `navigator.mediaDevices`) and prints JSON then exits.

## Milestones
- **M0 — De-risk (spike, throwaway-ok)**: window + WKWebView, Safari UA, load start URL. Answers: which URL works, login
  persists after relaunch, no "unsupported browser", header + sidebar clickable, title format.
- **M1 — Daily-usable core**: persistence, external links, popups, uploads/downloads, Dock badge, dark mode, Cmd shortcuts
  (reload, zoom, find), crash recovery.
- **M2 — Notifications**: JS shim -> UNUserNotificationCenter, click opens that conversation; test the service-worker path too.
- **M3 — Calls**: entitlements, permission delegate, real 1:1 audio and video call test; document screen-share status.
- **M4 — Polish**: menu bar item/launch at login/mute/DND if wanted, memory measurement vs Caprine, README.

Out of scope: iOS/iPadOS, protocol reimplementation, read-receipt/typing blocking (revisit after Caprine inventory),
App Store distribution.

## Caprine inventory (done; license MIT, keep the notice if code is copied)
- ESSENTIAL: sign-in + persistence, close-hides/reopen from Dock, window size/position memory, Dock badge, native notifications
  (suppressed while focused; click opens the conversation; reply action), Cmd+N / Cmd+K / Cmd+F, next/prev chat and Cmd+1..9.
- NICE: zoom (`WKWebView.pageZoom`), dark/light/system (`NSApp.appearance`), launch at login (`SMAppService`), dock bounce,
  dock menu with chats, mute/archive/delete shortcuts, vibrancy, always on top, menu-bar item, custom CSS, spellcheck.
- SKIP: Touch Bar, tray, auto-updater, hardware-accel toggle, debug menu, privacy blocking (hidden + marked broken upstream),
  ringtone mute (no WKWebView equivalent), emoji set rewrite.
- Badge: Caprine sums digits from the `aria-label` of the Chats icon (hashed-class selector, robust label), it does NOT parse
  the page title. So the title-parse idea in finding 5 is unverified; M0/M1 must check which signal exists on the live page.
- Fragile everywhere: unread dot, composer send button and right-sidebar buttons use hashed classes. Prefer `role`/`aria-*`
  selectors, keep every selector in one file, and give each a self-test probe.
- Block seen/typing receipts, if ever wanted: `WKContentRuleList` URL rules (check it covers fetch/XHR).
- Navigation allow-list to start from: messenger.com, facebook.com (login/checkpoint/messages), others -> default browser.

## Open items
- Confirm goofy license before reusing any code (Caprine is MIT).

## Status (2026-12-18)
Done and verified by `./build.sh test` (37 policy tests), `./build.sh build` (signed), `./build.sh selftest` on messenger.com
and facebook.com/messages (logged out: shim, title watcher, notification bridge + click round trip, mediaDevices present).
Two independent reviews run (first: 15 findings fixed; second: 4 findings fixed, last fixes not re-reviewed).
messenger.com still serves a landing page with a login form (no HTTP redirect seen); facebook.com/messages redirects to login.

NOT verifiable without a logged-in session (needs the user): header buttons and sidebar are clickable (the original bug),
chat-switch shortcuts (`Scripts.conversationRows` selector is aria/role-based but unconfirmed), real Dock badge title format,
real notification delivery + click-to-conversation, real 1:1 audio/video call, screen sharing (at risk), RAM vs Caprine.
Known limitation: notifications raised via `ServiceWorkerRegistration.showNotification` only focus the app on click.
- Decide with user: Facebook login required if messenger.com is gone — acceptable?
