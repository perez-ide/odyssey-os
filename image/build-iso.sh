#!/usr/bin/env bash
set -euo pipefail

# Scripted Debian 13 (trixie) + Cutefish 1.0 ISO builder using live-build.
# Run inside a Debian 13 (trixie) or Ubuntu host/container with live-build installed.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="${WORK_DIR:-${REPO_ROOT}/live-build-work}"
DIST_DIR="${DIST_DIR:-${REPO_ROOT}/dist}"
ARCH="${ARCH:-amd64}"
CODENAME="trixie"

if [[ "$(uname -s)" != "Linux" ]]; then
    echo "[odyssey-iso] Error: build-iso.sh must run on Linux with live-build installed." >&2
    exit 1
fi

if ! command -v lb >/dev/null 2>&1; then
    echo "[odyssey-iso] Error: 'live-build' (lb) is not installed. Run: sudo apt-get install -y live-build" >&2
    exit 1
fi

mkdir -p "${WORK_DIR}" "${DIST_DIR}"
cd "${WORK_DIR}"

lb clean --purge || true

lb config \
    --mode debian \
    --distribution "${CODENAME}" \
    --architecture "${ARCH}" \
    --mirror-bootstrap "http://deb.debian.org/debian" \
    --mirror-chroot "http://deb.debian.org/debian" \
    --mirror-binary "http://deb.debian.org/debian" \
    --archive-areas "main contrib non-free non-free-firmware" \
    --binary-images iso-hybrid \
    --bootappend-live "boot=live components quiet splash" \
    --debian-installer none

mkdir -p config/archives config/package-lists config/packages.chroot config/hooks/normal \
    config/includes.chroot/etc/apt/trusted.gpg.d \
    config/includes.chroot/etc/odyssey config/includes.chroot/usr/share/plymouth/themes/odyssey \
    config/includes.chroot/usr/share/odyssey

# Official Cutefish 1.0 repository (Debian 13 trixie-nightly)
curl -fsSL https://download.cutefish.org/debian/cutefish.asc -o config/includes.chroot/etc/apt/trusted.gpg.d/cutefish.asc
gpg --dearmor < config/includes.chroot/etc/apt/trusted.gpg.d/cutefish.asc > config/archives/cutefish.key.chroot
cp config/archives/cutefish.key.chroot config/archives/cutefish.key.binary
echo "deb http://download.cutefish.org/debian trixie-nightly main" > config/archives/cutefish.list.chroot

cat > config/package-lists/odyssey.list.chroot <<'EOF'
# Cutefish 1.0 Desktop
cutefish-desktop
cutefish-computer-use
xwayland
xdg-user-dirs

# Boot splash & graphical installer (models downloaded by first-boot setup wizard)
plymouth
plymouth-themes
calamares
calamares-settings-debian

# Live system & base
live-boot
live-config
sudo
network-manager
wpasupplicant
wireless-regdb
firmware-linux-free
firmware-iwlwifi
firmware-realtek
firmware-atheros
firmware-brcm80211
grub-efi-amd64
grub-pc-bin
grub2-common
ucf
pipewire-audio
bluez
systemd-zram-generator
brightnessctl
flatpak
libfuse2t64
tesseract-ocr
python3
curl
jq

# Qt 6 QML runtime for Odyssey UI
qt6-wayland
qt6-svg-plugins
qml-qt6
qt6-declarative-dev-tools
qml6-module-qtquick
qml6-module-qtquick-controls
qml6-module-qtquick-layouts
qml6-module-qtquick-window
qml6-module-qtquick-templates
wl-clipboard
libnotify-bin

# Fonts & browser
fonts-inter
fonts-noto-core
fonts-noto-mono
fonts-noto-color-emoji
chromium
vlc

# Windows app compatibility (x86_64/x86 builds; wine32 installed in hook after i386 arch is enabled)
#if ARCHITECTURES amd64
wine
winetricks
#endif
EOF

# Copy Odyssey Plymouth boot theme & Settings About emblem into live chroot
if [[ -d "${REPO_ROOT}/desktop/plymouth/odyssey" ]]; then
    cp -r "${REPO_ROOT}/desktop/plymouth/odyssey/." config/includes.chroot/usr/share/plymouth/themes/odyssey/
fi
if [[ -f "${REPO_ROOT}/desktop/icons/odyssey-settings-logo.svg" ]]; then
    cp "${REPO_ROOT}/desktop/icons/odyssey-settings-logo.svg" config/includes.chroot/usr/share/odyssey/odyssey-settings-logo.svg
fi
if [[ -f "${REPO_ROOT}/desktop/scripts/patch-cutefish-about.py" ]]; then
    cp "${REPO_ROOT}/desktop/scripts/patch-cutefish-about.py" config/includes.chroot/usr/share/odyssey/patch-cutefish-about.py
fi
if [[ -f "${REPO_ROOT}/desktop/scripts/sync-applications-folder.py" ]]; then
    cp "${REPO_ROOT}/desktop/scripts/sync-applications-folder.py" config/includes.chroot/usr/share/odyssey/sync-applications-folder.py
fi

# Bundle llama-server (x86_64 Linux) for local AI inference on first boot
if [[ "${ARCH}" == "amd64" ]] && [[ ! -x config/includes.chroot/usr/local/bin/llama-server ]]; then
    mkdir -p config/includes.chroot/usr/local/bin
    LLAMA_URL="$(curl -fsSL https://api.github.com/repos/ggml-org/llama.cpp/releases/latest | jq -r '.assets[] | select(.name | test("ubuntu-x64\\.tar\\.gz$")) | .browser_download_url' | head -n 1 || true)"
    if [[ -n "${LLAMA_URL}" ]]; then
        curl -fsSL "${LLAMA_URL}" -o /tmp/llama-bin.tar.gz
        tar -xzf /tmp/llama-bin.tar.gz -C /tmp/
        LLAMA_BIN="$(find /tmp -maxdepth 3 -type f -name 'llama-server' | head -n 1 || true)"
        if [[ -n "${LLAMA_BIN}" ]]; then
            install -m 0755 "${LLAMA_BIN}" config/includes.chroot/usr/local/bin/llama-server
        fi
        rm -rf /tmp/llama-bin.tar.gz /tmp/build* /tmp/llama-* 2>/dev/null || true
    fi
fi

# Inject locally built .deb packages (odyssey-daemon, odyssey-ui, odyssey-desktop) if present.
if compgen -G "${DIST_DIR}/odyssey-*.deb" > /dev/null; then
    cp "${DIST_DIR}"/odyssey-*.deb config/packages.chroot/
fi

cat > config/hooks/normal/0100-odyssey-setup.hook.chroot <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

if [[ "$(dpkg --print-architecture)" == "amd64" ]]; then
    dpkg --add-architecture i386
    apt-get update
    apt-get install -y --no-install-recommends wine32 || true
fi

id odyssey >/dev/null 2>&1 || useradd --system --home-dir /var/lib/odyssey --create-home odyssey
mkdir -p /var/lib/odyssey/models
chown -R odyssey:odyssey /var/lib/odyssey

mkdir -p /etc/default
if [[ -f /etc/default/grub ]]; then
    sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT=.*/GRUB_CMDLINE_LINUX_DEFAULT="quiet"/' /etc/default/grub
    sed -i 's/^GRUB_TIMEOUT=.*/GRUB_TIMEOUT=2/' /etc/default/grub
fi

systemctl enable cutefish-dm.service
cat > /etc/cutefish-dm.conf <<'DMCONF'
[Autologin]
User=user
Session=cutefish-wayland.desktop
Relogin=true
DMCONF
if command -v plymouth-set-default-theme >/dev/null 2>&1; then
    plymouth-set-default-theme -R odyssey 2>/dev/null || true
fi

if [[ -d /usr/share/cutefish-settings/images ]] && [[ -f /usr/share/odyssey/odyssey-settings-logo.svg ]]; then
    install -m 0644 /usr/share/odyssey/odyssey-settings-logo.svg /usr/share/cutefish-settings/images/logo.svg
fi
if [[ -x /usr/bin/cutefish-settings ]] && [[ -f /usr/share/odyssey/patch-cutefish-about.py ]]; then
    python3 /usr/share/odyssey/patch-cutefish-about.py /usr/bin/cutefish-settings || true
fi
if [[ -f /usr/share/odyssey/sync-applications-folder.py ]]; then
    install -d -m 0775 -g sudo /Applications || true
    python3 /usr/share/odyssey/sync-applications-folder.py /Applications || true
fi
cat > /etc/os-release <<'OSREL'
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
OSREL

# Reduce USB flash wear on live/installed USB media
cat >> /etc/fstab <<'FSTAB'
tmpfs /tmp tmpfs defaults,noatime,mode=1777 0 0
tmpfs /var/log tmpfs defaults,noatime,mode=0755 0 0
FSTAB

flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo 2>/dev/null || true
if command -v xdg-mime >/dev/null 2>&1 && [[ -f /usr/share/applications/odyssey-wine.desktop ]]; then
    xdg-mime default odyssey-wine.desktop application/x-ms-dos-executable application/x-msi application/x-msdownload || true
fi
if command -v xdg-mime >/dev/null 2>&1 && [[ -f /usr/share/applications/odyssey-appimage.desktop ]]; then
    xdg-mime default odyssey-appimage.desktop application/x-iso9660-appimage application/vnd.appimage || true
fi

mkdir -p /etc/chromium.d
cat > /etc/chromium.d/odyssey-keyring <<'CHROMKEY'
# Avoid GNOME Keyring unlock prompts on autologin Cutefish sessions.
export CHROMIUM_FLAGS="$CHROMIUM_FLAGS --password-store=basic"
CHROMKEY
chmod 0644 /etc/chromium.d/odyssey-keyring

MANUAL_CUTEFISH_PKGS="$(dpkg-query -W -f='${Package}\n' 'cutefish-*' 2>/dev/null | grep -vE '^(cutefish-desktop|cutefish-video-player)$' || true)"
if [[ -n "${MANUAL_CUTEFISH_PKGS}" ]]; then
    apt-mark manual ${MANUAL_CUTEFISH_PKGS} >/dev/null || true
fi
apt-get purge -y epiphany-browser cutefish-video-player >/dev/null 2>&1 || true
update-alternatives --set x-www-browser /usr/bin/chromium >/dev/null 2>&1 || true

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

update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
if [[ -f /usr/share/odyssey/sync-applications-folder.py ]]; then
    install -d -m 0775 -g sudo /Applications || true
    python3 /usr/share/odyssey/sync-applications-folder.py /Applications || true
fi

systemctl enable odyssey-llama.service 2>/dev/null || true
systemctl --global enable odyssey-daemon.service 2>/dev/null || true
EOF
chmod +x config/hooks/normal/0100-odyssey-setup.hook.chroot

lb build

if [[ -f "live-image-${ARCH}.hybrid.iso" ]]; then
    mv "live-image-${ARCH}.hybrid.iso" "${DIST_DIR}/odyssey-os-${CODENAME}-${ARCH}.iso"
    echo "[odyssey-iso] Built ${DIST_DIR}/odyssey-os-${CODENAME}-${ARCH}.iso"
fi
