#!/usr/bin/env bash
set -euo pipefail

# Launch Windows .exe / .msi files via Bottles or Wine when double-clicked.
TARGET="${1:-}"
if [[ -z "${TARGET}" ]] || [[ ! -f "${TARGET}" ]]; then
    if command -v kdialog >/dev/null 2>&1; then
        kdialog --title "Odyssey Windows App Runner" --error "File not found: ${TARGET:-<empty>}"
    fi
    exit 1
fi

EXT="${TARGET##*.}"
EXT_LOWER="${EXT,,}"

if command -v flatpak >/dev/null 2>&1 && flatpak info com.usebottles.bottles >/dev/null 2>&1; then
    exec flatpak run --file-forwarding com.usebottles.bottles -- @@ "${TARGET}" @@
fi

if command -v bottles-cli >/dev/null 2>&1; then
    exec bottles-cli run -e "${TARGET}"
fi

if command -v wine >/dev/null 2>&1; then
    if [[ "${EXT_LOWER}" == "msi" ]]; then
        exec wine msiexec /i "${TARGET}"
    fi
    exec wine "${TARGET}"
fi

if command -v kdialog >/dev/null 2>&1; then
    kdialog --title "Odyssey Windows App Runner" --msgbox \
        "Windows compatibility (Bottles or Wine) is not installed yet.\nOpen Odyssey Software Center to install Bottles or Wine."
fi
exit 1
