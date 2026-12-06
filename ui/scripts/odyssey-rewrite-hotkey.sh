#!/usr/bin/env bash
set -euo pipefail

# Global hotkey helper for Wayland (wl-clipboard) / X11 (xclip) text rewrite:
# 1. Reads selected text (PRIMARY, falling back to CLIPBOARD)
# 2. Sends to odyssey-daemon /rewrite
# 3. Places rewritten text into clipboard and notifies user cleanly

DAEMON_URL="${ODYSSEY_DAEMON_URL:-http://127.0.0.1:11435}"
STYLE="${1:-clear}"

for bin in python3 curl; do
    if ! command -v "${bin}" >/dev/null 2>&1; then
        echo "[odyssey-rewrite] Missing required dependency: ${bin}" >&2
        exit 1
    fi
done

notify_user() {
    local summary="$1"
    local body="$2"
    if command -v notify-send >/dev/null 2>&1; then
        notify-send "${summary}" "${body}"
    else
        echo "[odyssey-rewrite] ${summary}: ${body}"
    fi
}

SELECTED=""
USE_WAYLAND=0
if [[ -n "${WAYLAND_DISPLAY:-}" ]] && command -v wl-paste >/dev/null 2>&1 && command -v wl-copy >/dev/null 2>&1; then
    USE_WAYLAND=1
    SELECTED="$(wl-paste --primary --no-newline 2>/dev/null || true)"
    if [[ -z "${SELECTED}" ]]; then
        SELECTED="$(wl-paste --no-newline 2>/dev/null || true)"
    fi
elif command -v xclip >/dev/null 2>&1; then
    SELECTED="$(xclip -o -selection primary 2>/dev/null || true)"
    if [[ -z "${SELECTED}" ]]; then
        SELECTED="$(xclip -o -selection clipboard 2>/dev/null || true)"
    fi
else
    notify_user "Odyssey Rewrite" "Install wl-clipboard (Wayland) or xclip (X11) to rewrite selected text."
    exit 1
fi

if [[ -z "${SELECTED}" ]]; then
    notify_user "Odyssey Rewrite" "No text selected or copied to clipboard."
    exit 0
fi

PAYLOAD="$(python3 -c 'import json,sys; print(json.dumps({"text": sys.argv[1], "style": sys.argv[2]}))' "${SELECTED}" "${STYLE}")"
RESPONSE="$(curl -sf -X POST -H "Content-Type: application/json" -d "${PAYLOAD}" "${DAEMON_URL}/rewrite")"
REWRITTEN="$(python3 -c 'import json,sys; print(json.loads(sys.stdin.read()).get("rewritten",""))' <<< "${RESPONSE}")"

if [[ -z "${REWRITTEN}" ]]; then
    notify_user "Odyssey Rewrite" "Daemon returned an empty rewrite."
    exit 1
fi

if [[ "${USE_WAYLAND}" -eq 1 ]]; then
    printf "%s" "${REWRITTEN}" | wl-copy
    notify_user "Odyssey Rewrite (${STYLE})" "Copied rewritten text to clipboard."
else
    printf "%s" "${REWRITTEN}" | xclip -i -selection clipboard
    notify_user "Odyssey Rewrite (${STYLE})" "Copied rewritten text to clipboard."
fi
