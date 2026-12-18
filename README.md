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
Resources/*.icns                  optional app icon
PLAN.md, docs/                    plan and brief
```

## License and credits

Feature ideas and the list of behaviours to preserve were taken from Caprine (MIT, Sindre Sorhus). No Caprine code
was copied unless a source file says so.
