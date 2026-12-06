#!/usr/bin/env bash
set -euo pipefail

# Provision a fresh Debian 13 (trixie) VM with Cutefish 1.0 (C++20/Skia/Wayland)
# and wire odyssey-daemon + Qt 6 Cutefish-styled Odyssey UI surfaces.

if [[ "$(id -u)" -ne 0 ]]; then
    echo "[odyssey-cutefish] Run as root: sudo $0" >&2
    exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
MAC_HOST_IP="${ODYSSEY_MAC_HOST_IP:-192.168.64.1}"
DEV_USER="${ODYSSEY_USER:-odyssey}"
DEV_HOME="/home/${DEV_USER}"

export DEBIAN_FRONTEND=noninteractive

echo "[odyssey-cutefish] Adding Cutefish 1.0 Debian 13 (trixie-nightly) repository..."
apt-get update
apt-get install -y --no-install-recommends ca-certificates curl gnupg

install -d -m 0755 /usr/share/keyrings
curl -fsSL https://download.cutefish.org/debian/cutefish.asc -o /usr/share/keyrings/cutefish.asc
chmod 0644 /usr/share/keyrings/cutefish.asc
cat > /etc/apt/sources.list.d/cutefish.list <<'EOF'
deb [signed-by=/usr/share/keyrings/cutefish.asc] https://download.cutefish.org/debian trixie-nightly main
EOF

apt-get update

echo "[odyssey-cutefish] Enabling zram swap before installing Cutefish 1.0..."
apt-get install -y --no-install-recommends systemd-zram-generator
mkdir -p /etc/systemd
cat > /etc/systemd/zram-generator.conf <<'EOF'
[zram0]
zram-size = ram / 2
compression-algorithm = zstd
swap-priority = 100
EOF
systemctl daemon-reload
systemctl start systemd-zram-setup@zram0.service >/dev/null 2>&1 || true

echo "[odyssey-cutefish] Installing Cutefish 1.0 desktop core and fonts..."
apt-get install -y --no-install-recommends \
    cutefish-desktop \
    cutefish-computer-use \
    xwayland \
    xdg-user-dirs \
    fonts-inter \
    fonts-noto-core \
    fonts-noto-mono \
    fonts-noto-color-emoji \
    desktop-file-utils \
    hicolor-icon-theme \
    network-manager \
    pipewire-audio

echo "[odyssey-cutefish] Installing Qt 6 QML runtime and Odyssey utilities..."
apt-get install -y --no-install-recommends \
    qt6-wayland \
    qt6-svg-plugins \
    qml-qt6 \
    qt6-declarative-dev-tools \
    qml6-module-qtquick \
    qml6-module-qtquick-controls \
    qml6-module-qtquick-layouts \
    qml6-module-qtquick-window \
    qml6-module-qtquick-templates \
    wl-clipboard \
    libnotify-bin \
    flatpak \
    libfuse2t64 \
    brightnessctl \
    python3 \
    jq \
    pciutils \
    plymouth \
    plymouth-themes \
    tesseract-ocr \
    chromium \
    vlc

# Keep Cutefish desktop components while replacing Epiphany and Video Player with Chromium and VLC
MANUAL_CUTEFISH_PKGS="$(dpkg-query -W -f='${Package}\n' 'cutefish-*' 2>/dev/null | grep -vE '^(cutefish-desktop|cutefish-video-player)$' || true)"
if [[ -n "${MANUAL_CUTEFISH_PKGS}" ]]; then
    apt-mark manual ${MANUAL_CUTEFISH_PKGS} >/dev/null || true
fi
apt-get purge -y epiphany-browser cutefish-video-player >/dev/null 2>&1 || true
update-alternatives --set x-www-browser /usr/bin/chromium >/dev/null 2>&1 || true

# Install grim if available for clean Wayland desktop verification screenshots
apt-get install -y --no-install-recommends grim >/dev/null 2>&1 || true
apt-get clean

# Avoid GNOME Keyring unlock prompts in Chromium on autologin sessions
mkdir -p /etc/chromium.d
cat > /etc/chromium.d/odyssey-keyring <<'EOF'
# Avoid GNOME Keyring unlock prompts on autologin Cutefish sessions.
export CHROMIUM_FLAGS="$CHROMIUM_FLAGS --password-store=basic"
EOF
chmod 0644 /etc/chromium.d/odyssey-keyring

# Persist repo virtiofs mount across reboots
mkdir -p /mnt/odyssey
if ! grep -qE '^odyssey[[:space:]]+/mnt/odyssey' /etc/fstab; then
    echo 'odyssey /mnt/odyssey virtiofs defaults,_netdev,nofail 0 0' >> /etc/fstab
fi

# Run hardware tier detection
"${REPO_ROOT}/desktop/scripts/first-boot-detect.sh"

# Flathub remote for Odyssey Software Center
flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo >/dev/null 2>&1 || true

# Enable Cutefish display manager + autologin for odyssey user
systemctl enable cutefish-dm.service
if id "${DEV_USER}" >/dev/null 2>&1; then
    cat > /etc/cutefish-dm.conf <<EOF
[Autologin]
User=${DEV_USER}
Relogin=true
EOF
    cat > "/etc/sudoers.d/${DEV_USER}" <<EOF
${DEV_USER} ALL=(ALL) NOPASSWD: ALL
EOF
    chmod 0440 "/etc/sudoers.d/${DEV_USER}"
fi

# Install Odyssey SVG icons
install -d -m 0755 /usr/share/icons/hicolor/scalable/apps
for icon in "${REPO_ROOT}"/desktop/icons/*.svg; do
    [[ -f "${icon}" ]] && install -m 0644 "${icon}" /usr/share/icons/hicolor/scalable/apps/
done
gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true

# Brand Settings -> About as Odyssey OS
if [[ -d /usr/share/cutefish-settings/images ]] && [[ -f "${REPO_ROOT}/desktop/icons/odyssey-settings-logo.svg" ]]; then
    install -m 0644 "${REPO_ROOT}/desktop/icons/odyssey-settings-logo.svg" /usr/share/cutefish-settings/images/logo.svg
fi
if [[ -x /usr/bin/cutefish-settings ]] && [[ -f "${REPO_ROOT}/desktop/scripts/patch-cutefish-about.py" ]]; then
    python3 "${REPO_ROOT}/desktop/scripts/patch-cutefish-about.py" /usr/bin/cutefish-settings || true
fi
cat > /etc/os-release <<'EOF'
PRETTY_NAME="Odyssey OS 0.2"
NAME="Odyssey OS"
VERSION_ID="0.2"
VERSION="0.2 (Debian 13)"
VERSION_CODENAME=trixie
ID=odyssey
ID_LIKE=debian
HOME_URL="https://github.com/perez-ide/odyssey-os"
SUPPORT_URL="https://github.com/perez-ide/odyssey-os/issues"
BUG_REPORT_URL="https://github.com/perez-ide/odyssey-os/issues"
EOF

# Install custom Odyssey Plymouth boot theme (no GRUB changes)
if command -v plymouth-set-default-theme >/dev/null 2>&1; then
    install -d -m 0755 /usr/share/plymouth/themes/odyssey
    install -m 0644 "${REPO_ROOT}/desktop/plymouth/odyssey/odyssey.plymouth" /usr/share/plymouth/themes/odyssey/odyssey.plymouth
    install -m 0644 "${REPO_ROOT}/desktop/plymouth/odyssey/odyssey.script" /usr/share/plymouth/themes/odyssey/odyssey.script
    if [[ -f "${REPO_ROOT}/desktop/plymouth/odyssey/logo.png" ]]; then
        install -m 0644 "${REPO_ROOT}/desktop/plymouth/odyssey/logo.png" /usr/share/plymouth/themes/odyssey/logo.png
    fi
    plymouth-set-default-theme -R odyssey >/dev/null 2>&1 || true
fi

# Mark Odyssey UI scripts executable
chmod 0755 \
    "${REPO_ROOT}/ui/scripts/odyssey-qml.sh" \
    "${REPO_ROOT}/ui/scripts/odyssey-summon.sh" \
    "${REPO_ROOT}/ui/scripts/odyssey-setup.sh" \
    "${REPO_ROOT}/ui/scripts/odyssey-appimage-launch.sh" \
    "${REPO_ROOT}/ui/scripts/odyssey-rewrite-hotkey.sh" \
    "${REPO_ROOT}/desktop/scripts/odyssey-waydroid-setup.sh" \
    "${REPO_ROOT}/desktop/scripts/odyssey-hotkey.py"

# Build Cutefish Liquid Glass Wayland preload shim for Odyssey Summon (best-effort)
if command -v gcc >/dev/null 2>&1 && [[ -f "${REPO_ROOT}/ui/summon-overlay/odyssey-glass-preload.c" ]]; then
    install -d -m 0755 /usr/local/lib
    gcc -shared -fPIC -O2 -o /usr/local/lib/libodyssey-glass.so \
        "${REPO_ROOT}/ui/summon-overlay/odyssey-glass-preload.c" -Wl,--no-as-needed -l:libwayland-client.so.0 -ldl || true
fi

# Install Odyssey .desktop applications
install -d -m 0755 /usr/share/applications
cat > /usr/share/applications/odyssey-summon.desktop <<EOF
[Desktop Entry]
Type=Application
Name=Odyssey Summon
GenericName=AI Command Launcher
Comment=Summon local AI to run tasks or chat
Exec=${REPO_ROOT}/ui/scripts/odyssey-summon.sh
Icon=odyssey-summon
Categories=Utility;
StartupNotify=false
EOF

cat > /usr/share/applications/odyssey-chat.desktop <<EOF
[Desktop Entry]
Type=Application
Name=Odyssey Assistant
GenericName=Local AI Assistant
Comment=Chat with local Odyssey AI and manage your desktop
Exec=${REPO_ROOT}/ui/scripts/odyssey-qml.sh ${REPO_ROOT}/ui/chat-window/Main.qml
Icon=odyssey-ai
Categories=Utility;
StartupNotify=false
EOF

cat > /usr/share/applications/odyssey-store.desktop <<EOF
[Desktop Entry]
Type=Application
Name=Odyssey Software Center
GenericName=Software Center
Comment=Browse Debian APT, Flathub apps, and AI recommendations
Exec=${REPO_ROOT}/ui/scripts/odyssey-qml.sh ${REPO_ROOT}/ui/app-store/Main.qml
Icon=odyssey-store
Categories=System;PackageManager;
StartupNotify=false
EOF

cat > /usr/share/applications/odyssey-rewrite.desktop <<EOF
[Desktop Entry]
Type=Application
Name=Odyssey Text Rewrite
Exec=${REPO_ROOT}/ui/scripts/odyssey-rewrite-hotkey.sh
Icon=accessories-text-editor
Categories=Utility;
NoDisplay=true
EOF

install -d -m 0755 /usr/libexec/odyssey
install -m 0755 "${REPO_ROOT}/desktop/scripts/odyssey-wine-launch.sh" /usr/libexec/odyssey/odyssey-wine-launch.sh
install -m 0755 "${REPO_ROOT}/desktop/scripts/odyssey-waydroid-setup.sh" /usr/libexec/odyssey/odyssey-waydroid-setup.sh
install -m 0644 "${REPO_ROOT}/desktop/applications/odyssey-wine.desktop" /usr/share/applications/odyssey-wine.desktop
install -m 0644 "${REPO_ROOT}/desktop/applications/odyssey-android.desktop" /usr/share/applications/odyssey-android.desktop
sed "s|^Exec=.*|Exec=${REPO_ROOT}/ui/scripts/odyssey-appimage-launch.sh %f|" \
    "${REPO_ROOT}/desktop/applications/odyssey-appimage.desktop" > /usr/share/applications/odyssey-appimage.desktop
chmod 0644 /usr/share/applications/odyssey-appimage.desktop
update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
if [[ -f "${REPO_ROOT}/desktop/scripts/sync-applications-folder.py" ]]; then
    install -d -m 0775 -g sudo /Applications || true
    python3 "${REPO_ROOT}/desktop/scripts/sync-applications-folder.py" /Applications || true
fi
if command -v xdg-mime >/dev/null 2>&1; then
    xdg-mime default odyssey-appimage.desktop application/x-iso9660-appimage application/vnd.appimage >/dev/null 2>&1 || true
fi
mkdir -p /etc/xdg
cat > /etc/xdg/mimeapps.list <<'MIMECONF'
[Default Applications]
x-scheme-handler/http=chromium.desktop
x-scheme-handler/https=chromium.desktop
text/html=chromium.desktop
application/xhtml+xml=chromium.desktop
video/mp4=vlc.desktop
video/x-matroska=vlc.desktop
video/webm=vlc.desktop
video/quicktime=vlc.desktop
video/x-msvideo=vlc.desktop
video/mpeg=vlc.desktop
video/ogg=vlc.desktop
video/3gpp=vlc.desktop
video/x-flv=vlc.desktop
MIMECONF
chmod 0644 /etc/xdg/mimeapps.list

# Autostart session env importer & first-boot hardware-aware AI setup wizard
install -d -m 0755 /etc/xdg/autostart
install -m 0644 "${REPO_ROOT}/desktop/applications/odyssey-daemon-env.desktop" /etc/xdg/autostart/odyssey-daemon-env.desktop
sed "s|^Exec=.*|Exec=${REPO_ROOT}/ui/scripts/odyssey-setup.sh|" \
    "${REPO_ROOT}/desktop/applications/odyssey-setup.desktop" > /etc/xdg/autostart/odyssey-setup.desktop
chmod 0644 /etc/xdg/autostart/odyssey-setup.desktop

# Configure Cutefish 1.0 Light Theme default + Dock pins + odyssey-daemon systemd user unit
if id "${DEV_USER}" >/dev/null 2>&1; then
    DEV_UID="$(id -u "${DEV_USER}")"
    DEV_GID="$(id -g "${DEV_USER}")"

    install -d -m 0755 -o "${DEV_USER}" -g "${DEV_GID}" \
        "${DEV_HOME}/.config/cutefish" \
        "${DEV_HOME}/.config/systemd/user" \
        "${DEV_HOME}/.config/systemd/user/default.target.wants" \
        "${DEV_HOME}/.local/share/odyssey"

    cat > "${DEV_HOME}/.config/cutefish/services.conf" <<'EOF'
[Appearance]
DarkMode=false
AccentColor=0
Font=Inter
FixedFont=Noto Mono
FontSize=9
IconTheme=Cutefish
ContinuousCorners=true
ReduceTransparency=false
EOF

    cat > "${DEV_HOME}/.config/cutefish/shell.conf" <<'EOF'
[Dock]
Pinned=odyssey-summon, odyssey-chat, odyssey-store, cutefish-filemanager, cutefish-terminal, chromium, cutefish-settings
EOF

    if command -v xdg-mime >/dev/null 2>&1; then
        runuser -u "${DEV_USER}" -- xdg-mime default chromium.desktop \
            x-scheme-handler/http x-scheme-handler/https text/html application/xhtml+xml >/dev/null 2>&1 || true
        runuser -u "${DEV_USER}" -- xdg-mime default vlc.desktop \
            video/mp4 video/x-matroska video/webm video/quicktime video/x-msvideo video/mpeg video/ogg video/3gpp video/x-flv >/dev/null 2>&1 || true
    fi

    cat > /etc/odyssey/dev-vm.env <<EOF
ODYSSEY_LLAMA_URL=http://${MAC_HOST_IP}:8080
ODYSSEY_AUDIT_LOG=${DEV_HOME}/.local/share/odyssey/audit.jsonl
ODYSSEY_HISTORY_PATH=${DEV_HOME}/.local/share/odyssey/history.jsonl
EOF

    cat > "${DEV_HOME}/.config/systemd/user/odyssey-daemon.service" <<EOF
[Unit]
Description=Odyssey OS Agent Daemon (Dev VM User Session)
After=graphical-session.target
ConditionUser=!cutefish-dm
ConditionUser=!sddm
ConditionUser=!root

[Service]
Type=simple
Environment=PYTHONPATH=${REPO_ROOT}/ai-daemon
EnvironmentFile=/etc/odyssey/dev-vm.env
ExecStart=/usr/bin/python3 -m odyssey_daemon.server --host 127.0.0.1 --port 11435
KillMode=process
Restart=on-failure
RestartSec=2

[Install]
WantedBy=default.target
EOF

    ln -sf "${DEV_HOME}/.config/systemd/user/odyssey-daemon.service" \
        "${DEV_HOME}/.config/systemd/user/default.target.wants/odyssey-daemon.service"

    chown -R "${DEV_USER}:${DEV_GID}" "${DEV_HOME}/.config" "${DEV_HOME}/.local"

    # Global hotkey service (Meta+Space Summon / Meta+Shift+R Rewrite)
    cat > /etc/systemd/system/odyssey-hotkey.service <<EOF
[Unit]
Description=Odyssey Global Hotkey Listener (Cutefish Wayland)
After=cutefish-dm.service

[Service]
Type=simple
Environment=ODYSSEY_UID=${DEV_UID}
Environment=ODYSSEY_SUMMON_SCRIPT=${REPO_ROOT}/ui/scripts/odyssey-summon.sh
Environment=ODYSSEY_REWRITE_SCRIPT=${REPO_ROOT}/ui/scripts/odyssey-rewrite-hotkey.sh
ExecStart=/usr/bin/python3 ${REPO_ROOT}/desktop/scripts/odyssey-hotkey.py
Restart=on-failure
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable odyssey-hotkey.service
fi

echo "[odyssey-cutefish] Provisioning complete. Reboot to launch Cutefish 1.0 + Odyssey OS."
