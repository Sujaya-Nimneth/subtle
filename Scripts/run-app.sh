#!/bin/bash
#
# Builds and launches Subtle.app.
#
# Usage:
#   Scripts/run-app.sh [debug|release] [--no-sandbox]
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

CONFIG="debug"
if [[ "${1:-}" == "debug" || "${1:-}" == "release" ]]; then
    CONFIG="$1"
    shift
fi

"$ROOT/Scripts/build-app.sh" "$CONFIG" "$@"
open "$ROOT/build/Subtle.app"
