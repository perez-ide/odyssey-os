#!/usr/bin/env bash
set -euo pipefail

# Launch Odyssey First-Boot Setup Wizard only if setup is not yet complete.
MARKER="${HOME}/.config/odyssey/setup-complete"
if [[ -f "${MARKER}" ]] && [[ "${1:-}" != "--force" ]]; then
    exit 0
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
QML_FILE="${REPO_ROOT}/ui/setup-wizard/Main.qml"

# Give odyssey-daemon a brief moment on first desktop login before launching UI
for _ in $(seq 1 10); do
    if curl -fsS http://127.0.0.1:11435/health >/dev/null 2>&1; then
        break
    fi
    sleep 1
done

exec "${SCRIPT_DIR}/odyssey-qml.sh" "${QML_FILE}"
