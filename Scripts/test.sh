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

echo "==> Behavioral verification (framework-free)…"
swift run --package-path "$ROOT" -c debug SubtleVerification

if xcode-select -p 2>/dev/null | grep -q "Xcode"; then
    echo
    echo "==> XCTest suite…"
    swift test --package-path "$ROOT"
else
    echo
    echo "==> XCTest suite skipped: XCTest requires full Xcode."
    echo "    The same scenarios already ran through SubtleVerification."
fi
