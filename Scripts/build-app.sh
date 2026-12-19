#!/bin/bash
#
# Builds Subtle.app from the SwiftPM executable and assembles a complete,
# signed application bundle with Info.plist and App Sandbox entitlements.
#
# Usage:
#   Scripts/build-app.sh [debug|release] [--no-sandbox] [--universal]
#                        [--sign <identity>]
#
# Options:
#   --universal      Build a universal arm64 + x86_64 binary.
#   --sign <id>      Sign with a Developer ID or other codesigning identity.
#                    Defaults to ad-hoc signing ("-"). Non-ad-hoc identities
#                    enable the hardened runtime and a secure timestamp.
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
UNIVERSAL=0
SIGN_IDENTITY="-"

usage() {
    echo "usage: $0 [debug|release] [--no-sandbox] [--universal] [--sign <identity>]" >&2
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        debug|release)
            CONFIG="$1"
            ;;
        --no-sandbox)
            SANDBOX=0
            ;;
        --universal)
            UNIVERSAL=1
            ;;
        --sign)
            if [[ $# -lt 2 || -z "${2:-}" ]]; then
                echo "error: --sign requires an identity" >&2
                usage
                exit 2
            fi
            SIGN_IDENTITY="$2"
            shift
            ;;
        --sign=*)
            SIGN_IDENTITY="${1#--sign=}"
            if [[ -z "$SIGN_IDENTITY" ]]; then
                echo "error: --sign requires an identity" >&2
                usage
                exit 2
            fi
            ;;
        "")
            # Callers such as run-app.sh may forward an empty placeholder.
            ;;
        *)
            echo "error: unknown argument '$1'" >&2
            usage
            exit 2
            ;;
    esac
    shift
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

BUILD_ARGS=(-c "$CONFIG" -Xswiftc -warnings-as-errors --product "$APP_NAME" --package-path "$ROOT")
BUILD_LABEL="$CONFIG"
if [[ "$UNIVERSAL" == "1" ]]; then
    BUILD_ARGS+=(--arch arm64 --arch x86_64)
    BUILD_LABEL="$CONFIG, universal"
fi

echo "==> Building $APP_NAME ($BUILD_LABEL)…"
swift build "${BUILD_ARGS[@]}"

BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"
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

SIGN_ARGS=(--force --sign "$SIGN_IDENTITY")
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    SIGN_ARGS+=(--timestamp=none)
else
    # Distribution identities require the hardened runtime; the secure
    # timestamp keeps the signature valid after the certificate expires.
    SIGN_ARGS+=(--options runtime --timestamp)
fi

if [[ "$SANDBOX" == "1" ]]; then
    echo "==> Signing with App Sandbox entitlements…"
    codesign "${SIGN_ARGS[@]}" \
        --entitlements "$ROOT/Resources/Subtle.entitlements" \
        "$APP"
else
    echo "==> Signing without sandbox entitlements…"
    codesign "${SIGN_ARGS[@]}" "$APP"
fi

codesign --verify --deep --strict "$APP"

if [[ "$UNIVERSAL" == "1" ]]; then
    echo "==> Architectures: $(lipo -archs "$APP/Contents/MacOS/$APP_NAME")"
fi

echo "==> Built: $APP"
