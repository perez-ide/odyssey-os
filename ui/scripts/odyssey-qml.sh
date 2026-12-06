#!/usr/bin/env bash
set -euo pipefail

# Launch an Odyssey Qt 6 QML surface styled cleanly for Cutefish 1.0 Wayland.
if [[ $# -lt 1 ]]; then
    echo "Usage: odyssey-qml.sh <path/to/Main.qml> [qml-args...]" >&2
    exit 1
fi

QML_FILE="$1"
shift

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UI_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

find_qml_bin() {
    if command -v qml6 >/dev/null 2>&1; then
        command -v qml6
        return 0
    fi
    if [[ -x /usr/lib/qt6/bin/qml ]]; then
        echo "/usr/lib/qt6/bin/qml"
        return 0
    fi
    if [[ -x /usr/lib/aarch64-linux-gnu/qt6/bin/qml ]]; then
        echo "/usr/lib/aarch64-linux-gnu/qt6/bin/qml"
        return 0
    fi
    if [[ -x /usr/lib/x86_64-linux-gnu/qt6/bin/qml ]]; then
        echo "/usr/lib/x86_64-linux-gnu/qt6/bin/qml"
        return 0
    fi
    if command -v qml >/dev/null 2>&1; then
        command -v qml
        return 0
    fi
    return 1
}

QML_BIN="$(find_qml_bin || true)"
if [[ -z "${QML_BIN}" ]]; then
    echo "[odyssey-qml] Error: Qt 6 'qml' runtime not found (install qt6-declarative-dev-tools)." >&2
    exit 1
fi

if [[ -n "${WAYLAND_DISPLAY:-}" ]]; then
    export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-wayland}"
fi
export QT_QPA_PLATFORMTHEME="${QT_QPA_PLATFORMTHEME:-cutefish}"
export QT_QUICK_CONTROLS_STYLE="${QT_QUICK_CONTROLS_STYLE:-Basic}"

exec "${QML_BIN}" -I "${UI_ROOT}" "${QML_FILE}" "$@"
