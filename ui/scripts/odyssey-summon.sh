#!/usr/bin/env bash
set -euo pipefail

# Single-instance toggle for Odyssey Summon Overlay.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
QML_FILE="${REPO_ROOT}/ui/summon-overlay/Main.qml"

if pkill -f "[q]ml.*ui/summon-overlay/Main.qml" 2>/dev/null; then
    exit 0
fi

if [[ -f /usr/local/lib/libodyssey-glass.so ]]; then
    export LD_PRELOAD="/usr/local/lib/libodyssey-glass.so${LD_PRELOAD:+:${LD_PRELOAD}}"
fi

exec "${SCRIPT_DIR}/odyssey-qml.sh" "${QML_FILE}"
