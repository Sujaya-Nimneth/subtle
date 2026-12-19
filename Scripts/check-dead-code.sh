#!/bin/bash
# Optional local check. Keep the downloaded tool and its library out of the source tree.
set -euo pipefail
cd "$(dirname "$0")/.."
version=3.8.0
sha=07d4e286e31dd79164df39097e0b59f533c94badbe18158464a455ea88a166d7
tools=".build/periphery-$version"
mkdir -p "$tools"
if [[ ! -f "$tools/archive.zip" ]]; then
    curl -fsSL --retry 3 "https://github.com/peripheryapp/periphery/releases/download/$version/periphery-$version.zip"         -o "$tools/archive.zip"
fi
echo "$sha  $tools/archive.zip" | shasum -a 256 -c -
unzip -oq "$tools/archive.zip" periphery libIndexStore.dylib -d "$tools"
swift build --build-tests --enable-index-store -Xswiftc -warnings-as-errors
# Swift Build and the original SwiftPM build engine use different locations.
index=".build/out"
if [[ ! -d "$index/v5/units" ]]; then
    index="$(swift build --show-bin-path)/index/store"
fi
[[ -d "$index/v5/units" ]] || { echo "Missing Swift index at $index" >&2; exit 1; }
"$tools/periphery" scan --skip-build --index-store-path "$index" --disable-update-check     --retain-public --retain-objc-annotated --retain-codable-properties     --disable-redundant-public-analysis --relative-results --strict     --baseline Scripts/periphery-baseline.json
