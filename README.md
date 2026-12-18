# MessengerShell

A small native macOS app (AppKit + Swift, macOS 14+) that wraps Messenger in a `WKWebView`.

## Why

It replaces Caprine 2.61.0 (Electron 29). Caprine's header and sidebar broke because its injected CSS marks
elements with `-webkit-app-region: drag` using hashed Facebook class names; when Facebook changed the markup,
the wrong elements became window-drag regions and swallowed clicks. MessengerShell uses a normal native title
bar and no CSS drag regions, so that bug cannot occur by construction. It also uses far less memory than Electron.

No protocol is reverse-engineered: it is the official web client in a window.

## Requirements

- macOS 14 or later, Apple silicon or Intel
- Xcode command line tools (Swift toolchain); no Xcode project, xcodegen, or other dependencies
- Optional: an Apple Development signing identity. A stable identity stops macOS re-asking for camera/microphone
  permission after every rebuild. Without one the app is ad hoc signed.

## Commands

```
./build.sh            # build build/MessengerShell.app (same as ./build.sh build)
./build.sh test       # compile and run the pure-logic unit tests (Sources/Policy.swift)
./build.sh selftest   # build, launch with --selftest, require a "SELFTEST ..." line (60 s timeout)
./build.sh run        # build and open the app
./build.sh clean      # remove build/
```

Environment: `SIGN_ID` overrides the signing identity (`-` for ad hoc); `SELFTEST_URL` sets `--selftest-url`.

## Features

- Persistent login (default website data store)
- Dock badge from the unread count in the page title, e.g. `(3) Messenger`
- Native notifications via an injected `Notification` shim
- Camera/microphone permission for calls, granted for Messenger/Facebook origins only
- Clicked external links open in the default browser; `l.facebook.com` redirect wrappers are unwrapped
- File downloads and file-picker uploads
- Web content process crash recovery (reload)

## Known limitations

- messenger.com may redirect to facebook.com/messages or be shut down; the start URL is configurable.
- Screen sharing (`getDisplayMedia`) may not work in WKWebView on recent macOS.
- Notifications from service workers (`showNotification`) are not covered by the shim.
- Selectors and title format have not been verified against a logged-in page.
- Not sandboxed, not notarized; intended for personal use.

## Layout

```
build.sh                          build / test / selftest / run / clean
Sources/*.swift                   app code; Policy.swift is pure logic with no AppKit/WebKit
Tests/PolicyTests.swift           unit tests for Policy.swift (run with ./build.sh test)
Resources/Info.plist              bundle metadata and camera/mic usage strings
Resources/MessengerShell.entitlements   camera, microphone, network client (no sandbox)
Resources/AppIcon.icns            app icon (regenerate with `swift tools/make-icon.swift`)
PLAN.md, docs/                    plan and brief
```

## License and credits

Feature ideas and the list of behaviours to preserve were taken from Caprine (MIT, Sindre Sorhus). No Caprine code
was copied unless a source file says so.

## Resource use

`tools/bench.py` launches an offscreen instance (sharing your login), waits for the chat to render, then sums the
physical footprint and CPU of the app plus the WebKit helper processes it spawned
(`python3 tools/bench.py --hold 40`; add `--eval tools/diag.js` for DOM/image/iframe counts, `--url` to try a page).

Measured on Apple Silicon, logged in, idle chat page (footprint, same conditions):

| App | Memory |
|---|---|
| Caprine (Electron, messenger.com) | about 340 MB |
| MessengerShell on messenger.com (default) | about 600-650 MB |
| MessengerShell on facebook.com/messages | about 710 MB |
| Facebook Safari web app | about 830 MB |

A blank WKWebView page costs 56 MB in total, so the native shell (about 28 MB) is not the cost: the Messenger page is
(two WebContent processes, one of them for an fbsbx.com frame). The page itself is small (about 1,900 DOM nodes,
38 images, no video), so hiding parts of the UI cannot save memory. Tried and not adopted because they made no
measurable difference: reduced motion, service-worker blocking, other User-Agent strings. Blocking `fbsbx.com`
saves about 50 MB but that host serves attachments and images. Caprine changes no engine settings; its lower footprint
comes from Chromium itself. Measurements vary by about 40 MB between runs, so compare several runs.

In real use the main content process is larger than in the offscreen bench (about 650 MB after a few minutes of
use, 769 MB total, versus about 430 MB and 620-650 MB total in `tools/bench.py`); window size and visibility
(`--visible`, `--size WxH`) make no difference, so the gap is the account's own data. A reload reused the same content
process and did not shrink it, so there is no idle-reload feature. Caprine measured about 410-440 MB in real use.
