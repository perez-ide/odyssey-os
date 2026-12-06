# Odyssey OS Image Builder

Scripted Ubuntu 24.04 LTS (`noble`) x86-64 image builder using `live-build` (no manual Cubic clicking).

## USB SSD & Storage Optimizations Baked In
- **`zram-tools` (`2 GB zstd`):** Keeps 4 GB and 8 GB laptops responsive when running local models without swapping to USB flash.
- **`tmpfs` for `/tmp` and `/var/log` + `noatime`:** Minimizes USB SSD write amplification.
- **Broad hardware support:** Standard Ubuntu 24.04 kernel + `linux-firmware` + `MODULES=most` in `initramfs`.
- **Apps & Compatibility:** Pre-configures `flatpak` (Flathub) and `wine` + 32-bit `i386` multiarch + `winetricks`.

## Usage (inside an x86-64 Ubuntu 24.04 host or container)

```bash
make deb
sudo ./image/build-iso.sh
```
