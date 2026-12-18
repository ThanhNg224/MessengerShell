#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

APP=build/MessengerShell.app
ARCH=$(uname -m)

resolve_sign_id() {
  if [ -n "${SIGN_ID:-}" ]; then echo "$SIGN_ID"; return; fi
  local id
  # Use the SHA-1 hash, not the name: non-ASCII names get mangled by the shell locale and codesign finds no identity.
  id=$(security find-identity -v -p codesigning 2>/dev/null | grep '"Apple Development:' | head -1 | awk '{print $2}' || true)
  echo "${id:--}"
}

do_build() {
  SIGN_ID=$(resolve_sign_id)
  echo "Signing with: $SIGN_ID"
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  swiftc -swift-version 5 -O -target "$ARCH-apple-macos14.0" \
    -framework AppKit -framework WebKit -framework UserNotifications -framework ServiceManagement \
    Sources/*.swift -o "$APP/Contents/MacOS/MessengerShell"
  cp Resources/Info.plist "$APP/Contents/Info.plist"
  for f in Resources/*.icns; do [ -e "$f" ] && cp "$f" "$APP/Contents/Resources/"; done
  codesign --force --deep --sign "$SIGN_ID" --entitlements Resources/MessengerShell.entitlements "$APP"
  codesign --verify --strict "$APP"
  echo "Built $APP"
}

do_test() {
  mkdir -p build
  # Top-level code is only allowed in main.swift when compiling several files.
  mkdir -p build/policytests-src
  cp Tests/PolicyTests.swift build/policytests-src/main.swift
  swiftc -swift-version 5 -target "$ARCH-apple-macos14.0" \
    Sources/Policy.swift build/policytests-src/main.swift -o build/policytests
  build/policytests
}

do_selftest() {
  do_build
  local out rc=0 args=(--selftest)
  [ -n "${SELFTEST_URL:-}" ] && args+=(--selftest-url "$SELFTEST_URL")
  out=$(perl -e 'alarm 60; exec @ARGV' "$APP/Contents/MacOS/MessengerShell" "${args[@]}") || rc=$?
  echo "$out"
  echo "$out" | grep -q '^SELFTEST ' || { echo "No SELFTEST line produced (exit $rc)" >&2; exit "$((rc == 0 ? 1 : rc))"; }
  [ "$rc" -eq 0 ] || { echo "selftest failed (exit $rc)" >&2; exit "$rc"; }
}

case "${1:-build}" in
  build) do_build ;;
  test) do_test ;;
  selftest) do_selftest ;;
  run) do_build; open "$APP" ;;
  clean) rm -rf build ;;
  *) echo "usage: $0 [build|test|selftest|run|clean]" >&2; exit 2 ;;
esac
