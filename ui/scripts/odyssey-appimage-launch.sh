#!/usr/bin/env bash
set -euo pipefail

# Double-click handler for .AppImage files on Odyssey OS.
# Already-installed AppImages in ~/Applications launch directly; otherwise opens an Install / Run Once popup.

if [[ $# -lt 1 ]]; then
    echo "Usage: odyssey-appimage-launch.sh <path/to/file.AppImage>" >&2
    exit 1
fi

TARGET="$1"
RESOLVED="$(readlink -f "${TARGET}" 2>/dev/null || echo "${TARGET}")"
APPS_DIR="$(readlink -f "${HOME}/Applications" 2>/dev/null || echo "${HOME}/Applications")"

if [[ "${RESOLVED}" == "${APPS_DIR}/"* ]]; then
    chmod +x "${RESOLVED}" 2>/dev/null || true
    exec "${RESOLVED}"
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
QML_FILE="${REPO_ROOT}/ui/appimage-prompt/Main.qml"

PAYLOAD="$(python3 -c 'import json,sys; print(json.dumps({"path": sys.argv[1]}))' "${RESOLVED}")"
if curl -fsS -X POST -H "Content-Type: application/json" -d "${PAYLOAD}" http://127.0.0.1:11435/appimage/pending >/dev/null 2>&1; then
    exec "${SCRIPT_DIR}/odyssey-qml.sh" "${QML_FILE}"
fi

# Fallback if odyssey-daemon is not running
chmod +x "${RESOLVED}" 2>/dev/null || true
exec "${RESOLVED}"
