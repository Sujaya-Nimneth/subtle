#!/bin/bash
# Run app integration checks without XCTest, permission prompts or an app launch.
set -euo pipefail
cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
flags=(-target "$(uname -m)-apple-macosx14.0" -swift-version 5 -warnings-as-errors -parse-as-library -whole-module-optimization)
swiftc "${flags[@]}" -module-name SubtleCore -emit-module -emit-module-path "$scratch/SubtleCore.swiftmodule" \
    -emit-object Sources/SubtleCore/*.swift Sources/SubtleCore/*/*.swift -o "$scratch/Core.o"
app=()
for file in Sources/Subtle/*/*.swift; do
    [[ "$file" == */SubtleApp.swift ]] || app+=("$file")
done
swiftc "${flags[@]}" -I "$scratch" "$scratch/Core.o" "${app[@]}" Tests/AppChecks/*.swift -o "$scratch/check"
"$scratch/check"
