<p align="center">
  <img src="desktop/icons/odyssey-wordmark.png" alt="Odyssey OS" width="420" />
</p>

# Odyssey OS

**Odyssey OS** is a user-friendly, local-AI-first Linux desktop operating system built on **Debian 13 (`trixie`)** and the official **Cutefish 1.0** Wayland desktop (`C++20 / Skia / Wayland`), paired with a zero-dependency local AI daemon powered by `llama.cpp` (`llama-server --jinja`) and native Qt 6 QML surfaces.

Odyssey is designed to make Linux immediately approachable—combining Cutefish's clean macOS-inspired Light & Dark desktop aesthetics, a **Liquid Glass Spotlight** command capsule, optional **100% local Screen Vision / OCR**, a **curated Software Center** with one-click APT/Flathub installs, **Chromium**, **Wine/Bottles** (`.exe` / `.msi`), **Waydroid** (Android apps), and even a double-clickable **native macOS `.app` VM runner** for Apple Silicon.

---

## Key Features

### 1. Cutefish 1.0 Desktop & OOBE First-Boot Experience
- **Official Cutefish 1.0 Wayland Session:** Top global menu bar, Control Center, Notification Center, bottom magnifying dock, and synchronized Light (`#F5F6FA`) / Dark (`#1C1C1D`) appearance with 7 accent colors via `org.cutefish.Services`.
- **Custom Plymouth Boot Splash:** Minimal Cutefish Light boot/shutdown splash displaying the centered `ODYSSEY` wordmark ([`desktop/plymouth/odyssey/`](desktop/plymouth/odyssey/)).
- **4-Step First-Boot Setup Wizard ([`ui/setup-wizard/Main.qml`](ui/setup-wizard/Main.qml)):**
  1. **Welcome:** Introduces Odyssey OS.
  2. **Appearance:** Interactive Light/Dark mode cards and live 7-swatch Cutefish accent color picker (`POST /appearance/theme`).
  3. **Hardware-Aware Local AI Setup:** Scans system RAM, CPU cores, GPU, and free disk space (`GET /setup/hardware`), recommends the matching local GGUF model combo, and downloads it with resume support (`POST /setup/download`) — or lets you **Skip for now** if offline.
  4. **Ready to Go:** Quick-start overview of keyboard shortcuts, Screen Vision, and the Software Center.

### 2. Local AI Surfaces (Qt 6 QML)
- **Odyssey Summon (`Meta+Space`, [`ui/summon-overlay/Main.qml`](ui/summon-overlay/Main.qml)):** A translucent Liquid Glass Spotlight capsule centered on screen. Ask questions, open/close apps, toggle dark mode, adjust brightness, or toggle **Screen** context directly.
- **Odyssey Assistant ([`ui/chat-window/Main.qml`](ui/chat-window/Main.qml)):** Clean Cutefish-styled chat window with persistent conversation history, Fast/Heavy tier switch, **Screen** awareness toggle (with an explicit active capture privacy banner), confirmation banners, and an **Odyssey → About** menu bar dialog.
- **Instant Text Rewrite (`Meta+Shift+R`, [`ui/scripts/odyssey-rewrite-hotkey.sh`](ui/scripts/odyssey-rewrite-hotkey.sh)):** Safely wraps copied clipboard text inside `<untrusted_data>` delimiters to rewrite or polish it cleanly.

### 3. Screen Awareness (Local Vision + OCR Fallback)
- Uses Cutefish 1.0's native Wayland screen capture (`cutefish-screenshot` / `org.cutefish.Screenshot`) strictly **on demand** when the user enables **Screen** (`include_screen: true`).
- **8 GB+ RAM:** Sends base64 screenshots directly to a local multimodal VLM (`Qwen2.5-VL-3B` / `7B` with `--mmproj`) over `llama-server`'s `/v1/chat/completions` endpoint.
- **< 6 GB RAM:** Extracts on-screen text locally via `tesseract-ocr` and wraps it in `<untrusted_data source="screen_ocr">` for `Qwen3-1.7B`.
- Ephemeral screenshots are deleted immediately after capture in a `finally:` block. Cutefish's `cutefish-computer-use` layer is also pre-installed for future guided UI actions.

### 4. Curated Software Center & Cross-Platform App Support
- **Odyssey Software Center ([`ui/app-store/Main.qml`](ui/app-store/Main.qml)):**
  - Categories: **Discover**, **Productivity**, **Creative**, **Media**, **Developer**, **Windows Apps**, and **Android**.
  - Filter by **All | APT | Flatpak**, check live **Installed** status (`GET /packages/installed`), **Open** installed apps immediately (`POST /apps/open`), or queue **Install** directly through `PermissionGate` (`POST /packages/install` → Approve/Deny banner) without waking the LLM.
  - **Ask AI** button for natural-language app recommendations.
- **Default Browser (`chromium`):** Ships Chromium out of the box for full modern web compatibility and extensions, with Firefox also one click away in the Software Center.
- **Windows Apps (x86-64 ISOs):** Pre-wires **Wine** + **Winetricks** + **Bottles** and `.exe`/`.msi` MIME launch handling ([`odyssey-wine-launch.sh`](desktop/scripts/odyssey-wine-launch.sh)).
- **Android Apps (`Waydroid`):** Integrated launcher ([`odyssey-waydroid-setup.sh`](desktop/scripts/odyssey-waydroid-setup.sh)) and Software Center entry for running Android apps natively on Cutefish Wayland.

### 5. Native macOS App Wrapper (`Odyssey OS.app`)
- Runs Odyssey OS on Apple Silicon Macs without third-party VM apps using macOS's built-in `Virtualization.framework` ([`desktop/vm-macos/OdysseyVM.swift`](desktop/vm-macos/OdysseyVM.swift)).
- **`make mac-app`** produces `build/Odyssey OS.app` with your custom Odyssey icon, automatically launching Apple Silicon Metal `llama-server` on boot and cleaning it up on quit.

---

## Architecture

```text
+------------------------------------------------------------------------+
|  Qt 6 Cutefish-Styled UI Layer (ui/)                                   |
|  Liquid Glass Summon | Assistant | Software Center | Setup Wizard      |
+------------------------------------------------------------------------+
|  Odyssey Agent Daemon (ai-daemon/, 127.0.0.1:11435, zero-dep Python)   |
|  Intent -> Whitelisted Tools -> PermissionGate -> Audit Log + Vision   |
+------------------------------------------------------------------------+
|  OS Integration Layer                                                  |
|  Cutefish D-Bus | cutefish-screenshot | APT/Flatpak | Wine | Waydroid  |
+------------------------------------------------------------------------+
|  Local Inference Engine (llama-server --jinja, port 8080)              |
|  Hardware-tier selected GGUF + optional --mmproj for Screen Vision     |
+------------------------------------------------------------------------+
|  Base OS: Debian 13 (trixie) + Cutefish 1.0 Wayland + zram + Plymouth  |
+------------------------------------------------------------------------+
```

---

## Hardware-Aware AI Model Tiers

The First-Boot Setup Wizard (`GET /setup/hardware`) keeps the ISO slim (~2.3–2.6 GB) by downloading the right local model combo for the target machine:

| Tier | System RAM | Model Combo | Screen Mode | Behavior |
|---|---|---|---|---|
| `low_ram` | `< 6 GB` | `Qwen3-1.7B-Q4_K_M.gguf` (~1.05 GB) | `tesseract` OCR | `2 GB zram`; on-demand model wake + 60s idle unload |
| `standard` | `6–14 GB` | `Qwen2.5-VL-3B-Instruct-Q4_K_M` + `mmproj` (~2.6 GB) | Full Multimodal Vision | Fast local chat, tool calls, and Gemini-style screen awareness |
| `high_ram` | `>= 14 GB` | `Qwen2.5-VL-7B-Instruct-Q4_K_M` + `mmproj` (~5.2 GB) | Hi-Res Multimodal Vision | Sharper reasoning and detailed screen inspection |

---

## Security & Privacy Model

- **Zero Cloud APIs:** All prompts, history, and screen captures stay strictly on `127.0.0.1`.
- **Risk-Tiered Whitelist ([`permissions.py`](ai-daemon/odyssey_daemon/permissions.py)):** Every tool is classified as `READ`, `SAFE_WRITE`, or `CONFIRM_REQUIRED` (no arbitrary shell tool is ever exposed to the model).
- **Human Confirmation Gate:** Package installs (`install_package`) and radio toggles (`toggle_wifi`) queue a `confirmation_id` and block execution until approved via `POST /confirm`.
- **Prompt Injection Defense:** Clipboard text and OCR captures are isolated in escaped `<untrusted_data>` tags.
- **Audit Trail:** All tool executions and confirmation decisions append structured records to `audit.jsonl`.

---

## Repository Layout

- `ai-daemon/` — Zero-dependency Python 3.9+ stdlib agent daemon (`odyssey_daemon`), `SetupManager`, hardware detection, Cutefish D-Bus/CLI tools, `systemd` units, and `unittest` suite.
- `ui/` — Qt 6 QML applications (`theme/`, `summon-overlay/`, `chat-window/`, `app-store/`, `setup-wizard/`) and Wayland launch/hotkey scripts.
- `desktop/` — Cutefish VM provisioning ([`setup-cutefish-vm.sh`](desktop/scripts/setup-cutefish-vm.sh)), Wayland hotkey daemon, Plymouth boot theme (`plymouth/odyssey/`), Wine & Waydroid launchers, `.desktop` files, icons, and macOS `Virtualization.framework` runner (`vm-macos/`).
- `packaging/` — `nfpm` YAML definitions for `odyssey-daemon`, `odyssey-ui`, and `odyssey-desktop` `.deb` packages.
- `image/` — Debian 13 (`trixie`) + Cutefish 1.0 `live-build` ISO generator with Calamares graphical installer ([`build-iso.sh`](image/build-iso.sh)).
- `.github/workflows/` — GitHub Actions CI for unit tests, shell validation, `.deb` packaging, and on-demand `amd64` ISO builds.

---

## Quick Commands

```bash
make test        # Run all ai-daemon unit tests (zero external deps)
make daemon-dev  # Start local odyssey-daemon in dry-run dev mode (port 11435)
make llama-dev   # Start local llama-server on 127.0.0.1:8080
make mac-app                # Build thin local build/Odyssey OS.app (host arch)
make mac-app-portable       # Build self-contained dist/Odyssey-OS-macOS-<arch>.zip with bundled llama-server
make mac-app-intel          # Cross-compile thin local build/Odyssey OS.app for Intel Mac (x86_64)
make mac-app-intel-portable # Build self-contained dist/Odyssey-OS-macOS-x86_64.zip (run on Intel Mac / CI)
make deb               # Build .deb packages into dist/ using nfpm
make iso         # Build Debian 13 + Cutefish 1.0 amd64 Live+Installer ISO (Linux)
make clean       # Clean build/, dist/, and live-build-work/
```

---

## Running `Odyssey OS.app` on macOS (Apple Silicon & Intel)

Pre-built portable macOS releases (`Odyssey-OS-macOS-arm64.zip`) and Debian `.deb` packages are published on **[GitHub Releases](https://github.com/perez-ide/odyssey-os/releases/latest)**. Intel Mac (`x86_64`) bundles can also be built via `make mac-app-intel` / `make mac-app-intel-portable` or the GitHub Actions `build-macos-intel` workflow (`workflow_dispatch` on `macos-15-intel`). See also [`desktop/vm-macos/HOW_TO_RUN.txt`](desktop/vm-macos/HOW_TO_RUN.txt) (included right next to `Odyssey OS.app` inside portable zip downloads).

> **Intel Mac (`x86_64`) guest disk note:** `Virtualization.framework` boots same-architecture Linux guests—Apple Silicon Macs boot the `arm64` disk image, while Intel Macs require an `x86_64` (`amd64`) `odyssey-cutefish.img` disk (you can point portable packaging at a custom disk via `ODYSSEY_DISK_IMG=/path/to/amd64-odyssey-cutefish.img`, or pass `--allow-no-disk` in CI to produce a diskless `Odyssey-OS-macOS-x86_64.zip`).

### Option 1 — Portable App Bundle (Zero Dependencies / No Homebrew Needed)
1. Download **`Odyssey-OS-macOS-arm64.zip`** from the [latest GitHub Release](https://github.com/perez-ide/odyssey-os/releases/latest) and unzip it.
2. Drag **`Odyssey OS.app`** into `/Applications`.
3. Because the app is ad-hoc signed rather than Apple Developer notarized, clear macOS quarantine once (or **Right-Click → Open**):
   ```bash
   xattr -cr "/Applications/Odyssey OS.app"
   ```
4. Double-click **Odyssey OS.app**:
   - First launch takes ~15 seconds to unpack the compressed Debian 13 + Cutefish 1.0 disk image into `~/Library/Application Support/OdysseyOS/`.
   - `llama-server` and its Metal / M1–M4 GGML plugins are bundled inside `Contents/MacOS/`, `Contents/Frameworks/`, and `Contents/PlugIns/ggml/`. If no `.gguf` model is present yet, Odyssey OS fetches the default local model automatically in the background (or drop your own `.gguf` into `~/Library/Application Support/OdysseyOS/models/`).
   - Press `Cmd+Q` or close the window to cleanly stop both the VM and the bundled `llama-server`.

### Option 2 — Build `Odyssey OS.app` from Source
```bash
git clone https://github.com/perez-ide/odyssey-os.git
cd odyssey-os
make mac-app                # thin local build/Odyssey OS.app pointing to this repo
make mac-app-portable       # self-contained zip in dist/Odyssey-OS-macOS-<arch>.zip (+ HOW_TO_RUN.txt)
make mac-app-intel          # thin build/Odyssey OS.app compiled for Intel Mac (x86_64)
make mac-app-intel-portable # self-contained dist/Odyssey-OS-macOS-x86_64.zip (built on Intel Mac / CI)
```

### Automatic VM Resource Scaling
[`OdysseyVM.swift`](desktop/vm-macos/OdysseyVM.swift) automatically scales VM RAM and CPU cores based on the host Mac's physical memory (`ProcessInfo.processInfo.physicalMemory`), while `llama-server` runs natively on macOS using Apple Silicon Metal unified memory:

| Host Mac RAM | Auto VM RAM | Auto VM CPUs | Override Variables |
|---|---|---|---|
| `<= 10 GB` (8 GB Mac) | `2.5 GiB` (`2560 MiB`) | Up to `4` | `ODYSSEY_VM_RAM_MB` |
| `<= 20 GB` (16–18 GB Mac) | `4.0 GiB` (`4096 MiB`) | `4–6` | `ODYSSEY_VM_CPUS` |
| `< 30 GB` (24 GB Mac) | `6.0 GiB` (`6144 MiB`) | `4–6` | |
| `>= 30 GB` (32 GB+ Mac) | `8.0 GiB` (`8192 MiB`) | `4–8` | |

---

## Running the VM Directly (Developer CLI)

If you prefer launching the Virtualization.framework VM and `llama-server` manually in Terminal:

```bash
# Terminal 1: Start local llama-server reachable by the VM on 192.168.64.1:8080
make llama-dev-vm MODEL_PATH=models/Qwen3-1.7B-Q4_K_M.gguf

# Terminal 2: Compile and boot the persistent Cutefish 1.0 VM
make vm-run

# Optional: Boot a live ISO directly in macOS Virtualization.framework
make vm-live-iso ISO=dist/odyssey-os-trixie-arm64.iso

# Optional: Override VM CPU/RAM allocation
ODYSSEY_VM_RAM_MB=4096 ODYSSEY_VM_CPUS=4 make vm-run
```

- **VM console log:** `build/vm-console.log`
- **Repo virtiofs share inside VM:** mounted read-write at `/mnt/odyssey` (`odyssey-daemon` runs directly from `/mnt/odyssey/ai-daemon` in dev VM mode).
