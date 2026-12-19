#!/bin/bash
#
# Runs the complete verification suite.
#
# - Behavioral scenarios run through SubtleVerification with no test framework,
#   so they work with the Command Line Tools alone.
# - The XCTest suite runs when full Xcode is installed (Xcode 16+).
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

cd "$ROOT"
Scripts/check-repo.py
swift build -Xswiftc -warnings-as-errors
Scripts/check-app.sh

echo "==> Behavioral verification (framework-free)…"
swift run --skip-build SubtleVerification

if xcrun xcodebuild -version 2>/dev/null | grep -q "^Xcode "; then
    echo
    echo "==> XCTest suite…"
    swift test -Xswiftc -warnings-as-errors
else
    echo
    echo "==> XCTest suite skipped: XCTest requires full Xcode."
    [[ "${REQUIRE_XCTEST:-0}" != 1 ]] || exit 1
fi
