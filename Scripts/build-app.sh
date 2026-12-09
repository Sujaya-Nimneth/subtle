#!/bin/bash
#
# Builds Subtle.app from the SwiftPM executable and assembles a complete,
# signed application bundle with Info.plist and App Sandbox entitlements.
#
# Usage:
#   Scripts/build-app.sh [debug|release] [--no-sandbox]
#
# Environment:
#   SANDBOX=0   Skip App Sandbox entitlements (useful for local debugging).
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-release}"
SANDBOX=1

if [[ "${2:-}" == "--no-sandbox" || "${SANDBOX_OVERRIDE:-}" == "0" ]]; then
    SANDBOX=0
fi

if [[ "$CONFIG" != "debug" && "$CONFIG" != "release" ]]; then
    echo "error: configuration must be 'debug' or 'release'" >&2
    exit 2
fi

APP_NAME="Subtle"
APP="$ROOT/build/$APP_NAME.app"

echo "==> Building $APP_NAME ($CONFIG)…"
swift build -c "$CONFIG" --product "$APP_NAME" --package-path "$ROOT"

BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path --package-path "$ROOT")"
BIN="$BIN_DIR/$APP_NAME"
if [[ ! -x "$BIN" ]]; then
    echo "error: executable not found at $BIN" >&2
    exit 1
fi

echo "==> Assembling ${APP}…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

if [[ "$SANDBOX" == "1" ]]; then
    echo "==> Signing with App Sandbox entitlements (ad-hoc)…"
    codesign --force --sign - \
        --entitlements "$ROOT/Resources/Subtle.entitlements" \
        --timestamp=none \
        "$APP"
else
    echo "==> Signing without sandbox entitlements (ad-hoc)…"
    codesign --force --sign - --timestamp=none "$APP"
fi

codesign --verify --deep --strict "$APP"
echo "==> Built: $APP"
