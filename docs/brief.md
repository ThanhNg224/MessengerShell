# MessengerShell brief

Goal: a minimal native macOS (14+) Swift app replacing Caprine (Electron Messenger wrapper) for one daily user.
Why: Caprine 2.61.0 (Electron 29) has a persistent bug: its CSS marks the conversation header and sidebar as
`-webkit-app-region: drag` using hashed Facebook class names, so the header (call/video/info) is unclickable and chat
switching sometimes dies. It also uses 1.1 GB of cache on disk and hundreds of MB of RAM.

Decided approach: thin shell, `WKWebView` loads https://www.messenger.com. No reverse-engineered protocol.
Native title bar / full-size content view so no CSS drag regions are needed.

Candidate features (to be prioritised):
- persistent login (WKWebsiteDataStore), external links to default browser, target=_blank / window.open handling
- unread badge in Dock from document.title "(3) ..." parsing
- notifications: web Notification API is unsupported in WKWebView, bridge via injected JS + WKScriptMessageHandler -> UNUserNotificationCenter, click opens the conversation
- voice/video calls (WebRTC) with camera/mic entitlements and requestMediaCapturePermission
- file upload/download (WKDownload), drag and drop
- dark mode follows system, zoom, keyboard shortcuts (Cmd+N, Cmd+K, Cmd+1..9 conversations)
- optional: menu bar/tray, launch at login, suspend webview when hidden to save memory

Open questions for review:
1. Biggest technical risks and the order to de-risk them (what to prototype first).
2. Anything in this approach likely to fail with messenger.com specifically (UA sniffing, E2EE chats, calls, notifications).
3. Memory reduction options for a WKWebView app that keeps a heavy SPA open.
4. Project structure: SwiftUI vs AppKit shell, XcodeGen/SwiftPM vs .xcodeproj so an AI agent can build and test from the CLI (xcodebuild), and how to get fast headless verification without screenshots (logging, scriptable test hooks, WKWebView evaluateJavaScript smoke tests).
5. Test/verification plan that avoids needing a simulator (this is macOS, run natively).
