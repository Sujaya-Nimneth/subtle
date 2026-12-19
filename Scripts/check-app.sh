#!/bin/bash
# Default checks require neither permissions nor a visible app. Only explicit
# live runs use a separately signed, sandboxed bundle with privacy descriptions.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ${1:-} == live ]]; then
    # The sandbox cannot extend read access to an app in the host's private temp folder.
    mkdir -p .build
    scratch="$(mktemp -d "$PWD/.build/live.XXXXXXXX")"
else
    scratch="$(mktemp -d)"
fi
trap 'rm -rf "$scratch"' EXIT
flags=(-target "$(uname -m)-apple-macosx14.0" -swift-version 5 -warnings-as-errors -parse-as-library -whole-module-optimization)
swiftc "${flags[@]}" -module-name SubtleCore -emit-module -emit-module-path "$scratch/SubtleCore.swiftmodule" \
    -emit-object Sources/SubtleCore/*.swift Sources/SubtleCore/*/*.swift -o "$scratch/Core.o"
app=()
for file in Sources/Subtle/*/*.swift; do
    [[ "$file" == */SubtleApp.swift ]] || app+=("$file")
done
swiftc "${flags[@]}" -I "$scratch" "$scratch/Core.o" "${app[@]}" Tests/AppChecks/*.swift -o "$scratch/check"
if [[ $# == 0 ]]; then
    "$scratch/check"
    exit
fi
if [[ "$1" != live ]]; then
    echo "usage: $0 [live preflight|microphones|offline|focus|sharing ...]" >&2
    exit 2
fi
shift
bundle="$scratch/SubtleChecks.app"
plist="$bundle/Contents/Info.plist"
mkdir -p "$bundle/Contents/MacOS"
mv "$scratch/check" "$bundle/Contents/MacOS/SubtleChecks"
cp Resources/Info.plist "$plist"
for key in CFBundleExecutable CFBundleName CFBundleDisplayName; do
    plutil -replace "$key" -string SubtleChecks "$plist"
done
plutil -replace CFBundleIdentifier -string com.sujaya.subtle.checks "$plist"
plutil -remove CFBundleIconFile "$plist"
codesign --force --sign - --timestamp=none --entitlements Resources/Subtle.entitlements "$bundle"
codesign --verify --strict "$bundle"
"$bundle/Contents/MacOS/SubtleChecks" live "$@"
