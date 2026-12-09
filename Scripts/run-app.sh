#!/bin/bash
#
# Builds and launches Subtle.app.
#
# Usage:
#   Scripts/run-app.sh [debug|release] [--no-sandbox]
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
"$ROOT/Scripts/build-app.sh" "${1:-debug}" "${2:-}"
open "$ROOT/build/Subtle.app"
