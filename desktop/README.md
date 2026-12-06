# Odyssey OS Desktop Layer (Cutefish-Themed KDE Plasma on X11)

Odyssey OS uses **Ubuntu 24.04 LTS + KDE Plasma (X11)** styled to match the CutefishOS aesthetic (floating bottom dock, clean top status bar, rounded blur windows, and modern icon pack).

## Why Plasma X11 instead of raw CutefishOS?
- **Hardware & kernel support:** Ubuntu 24.04 LTS ships an up-to-date kernel, Mesa, and `linux-firmware` for modern x86-64 laptops.
- **Actively maintained Qt/QML stack:** Avoids maintaining unmaintained Qt5 Cutefish forks while preserving the exact look and QML integration.
- **X11 for v1:** Global summon hotkeys, clipboard-based text rewrite across arbitrary apps, and screen context work reliably without Wayland portal restrictions.

## Scripts

- `scripts/apply-cutefish-plasma-theme.sh` — Configures KDE Plasma X11 defaults, blur/rounded panel styling, global Odyssey hotkeys, and default layout hooks.
- `scripts/first-boot-detect.sh` — Reads total RAM, CPU, and GPU on first boot, enables `2 GB zram` on `< 6 GB` RAM machines, and writes `/etc/odyssey/hardware.json`.
