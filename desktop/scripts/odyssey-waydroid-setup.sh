#!/usr/bin/env bash
set -euo pipefail

# Guided Waydroid Android container initializer & launcher for Cutefish Wayland.

if ! command -v waydroid >/dev/null 2>&1; then
    notify-send "Odyssey Android Apps" "Installing Waydroid..." >/dev/null 2>&1 || true
    sudo apt-get update
    sudo apt-get install -y --no-install-recommends waydroid
fi

if [[ ! -d /var/lib/waydroid/images ]] || [[ -z "$(ls -A /var/lib/waydroid/images 2>/dev/null || true)" ]]; then
    notify-send "Odyssey Android Apps" "Downloading Android system image (first-time setup)..." >/dev/null 2>&1 || true
    sudo waydroid init -s GAPPS || sudo waydroid init
fi

sudo systemctl enable --now waydroid-container.service >/dev/null 2>&1 || true
waydroid session start >/dev/null 2>&1 &
sleep 2
exec waydroid show-full-ui
