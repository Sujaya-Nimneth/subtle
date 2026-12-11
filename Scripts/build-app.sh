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
#               Defaults to 1. `--no-sandbox` is equivalent to SANDBOX=0 and
#               may appear in any argument position.
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="release"
SANDBOX="${SANDBOX:-1}"

for argument in "$@"; do
    case "$argument" in
        debug|release)
            CONFIG="$argument"
            ;;
        --no-sandbox)
            SANDBOX=0
            ;;
        "")
            # Callers such as run-app.sh may forward an empty placeholder.
            ;;
        *)
            echo "error: unknown argument '$argument'" >&2
            echo "usage: $0 [debug|release] [--no-sandbox]" >&2
            exit 2
            ;;
    esac
done

case "$SANDBOX" in
    0|1)
        ;;
    *)
        echo "error: SANDBOX must be 0 or 1 (got '$SANDBOX')" >&2
        exit 2
        ;;
esac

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
