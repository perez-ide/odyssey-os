#!/usr/bin/env bash
set -euo pipefail

# Package Odyssey OS (Cutefish 1.0 VM + auto-managed local llama-server) into a macOS .app bundle.
# Default: thin build/Odyssey OS.app (~272 KB) pointing at this repository.
# --portable: self-contained build/portable/Odyssey OS.app + dist/Odyssey-OS-macOS-<arch>.zip
#             with bundled llama-server, dylibs, GGML Metal/CPU plugins, and compressed VM disk.
# --arch arm64|x86_64: target architecture (default: host uname -m).
# --allow-no-disk: allow --portable builds when no VM disk image is present (CI packaging).

export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH}"

PORTABLE=0
TARGET_ARCH="$(uname -m)"
ALLOW_NO_DISK=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --portable)
            PORTABLE=1
            shift
            ;;
        --arch)
            if [[ $# -lt 2 ]]; then
                echo "[odyssey-app] Error: --arch requires arm64 or x86_64." >&2
                exit 1
            fi
            TARGET_ARCH="$2"
            shift 2
            ;;
        --allow-no-disk)
            ALLOW_NO_DISK=1
            shift
            ;;
        *)
            echo "[odyssey-app] Error: Unknown option: $1" >&2
            exit 1
            ;;
    esac
done

if [[ "${TARGET_ARCH}" != "arm64" && "${TARGET_ARCH}" != "x86_64" ]]; then
    echo "[odyssey-app] Error: Unsupported --arch '${TARGET_ARCH}' (expected arm64 or x86_64)." >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
BUILD_DIR="${REPO_ROOT}/build"
DIST_DIR="${REPO_ROOT}/dist"

if [[ "${PORTABLE}" -eq 1 ]]; then
    APP_DIR="${BUILD_DIR}/portable/Odyssey OS.app"
else
    APP_DIR="${BUILD_DIR}/Odyssey OS.app"
fi

CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
FRAMEWORKS_DIR="${CONTENTS_DIR}/Frameworks"
PLUGINS_DIR="${CONTENTS_DIR}/PlugIns/ggml"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "[odyssey-app] Compiling OdysseyVM (arch=${TARGET_ARCH}, portable=${PORTABLE})..."
mkdir -p "${BUILD_DIR}"
swiftc -O -target "${TARGET_ARCH}-apple-macosx14.0" "${SCRIPT_DIR}/OdysseyVM.swift" -o "${BUILD_DIR}/odyssey-vm"
codesign -s - --entitlements "${SCRIPT_DIR}/entitlements.plist" --force "${BUILD_DIR}/odyssey-vm"

rm -rf "${APP_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BUILD_DIR}/odyssey-vm" "${MACOS_DIR}/odyssey-vm-bin"
chmod +x "${MACOS_DIR}/odyssey-vm-bin"
codesign -s - --entitlements "${SCRIPT_DIR}/entitlements.plist" --force "${MACOS_DIR}/odyssey-vm-bin"

# Generate 1024x1024 Odyssey squircle app icon from cropped wordmark logo -> .icns
ICONSET_DIR="${BUILD_DIR}/AppIcon.iconset"
BASE_PNG="${BUILD_DIR}/app-icon-1024.png"
LOGO_SRC="${REPO_ROOT}/desktop/plymouth/odyssey/logo.png"
rm -rf "${ICONSET_DIR}"
mkdir -p "${ICONSET_DIR}"

swift - "${LOGO_SRC}" "${BASE_PNG}" <<'SWIFT'
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let logoURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outURL = URL(fileURLWithPath: CommandLine.arguments[2])

guard let src = CGImageSourceCreateWithURL(logoURL as CFURL, nil),
      let logo = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    fputs("Failed to load logo PNG\n", stderr)
    exit(1)
}

let size = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: size * 4,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    exit(1)
}

ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

let inset: CGFloat = 64
let tileRect = CGRect(x: inset, y: inset, width: CGFloat(size) - inset * 2, height: CGFloat(size) - inset * 2)
let radius: CGFloat = tileRect.width * 0.225
let tilePath = CGPath(roundedRect: tileRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

ctx.saveGState()
ctx.addPath(tilePath)
ctx.setFillColor(CGColor(red: 248.0 / 255.0, green: 250.0 / 255.0, blue: 252.0 / 255.0, alpha: 1.0))
ctx.fillPath()

ctx.addPath(tilePath)
ctx.setStrokeColor(CGColor(red: 216.0 / 255.0, green: 221.0 / 255.0, blue: 230.0 / 255.0, alpha: 1.0))
ctx.setLineWidth(6.0)
ctx.strokePath()
ctx.restoreGState()

let targetW: CGFloat = 800.0
let aspect = CGFloat(logo.height) / CGFloat(max(1, logo.width))
let targetH = targetW * aspect
let drawRect = CGRect(
    x: (CGFloat(size) - targetW) / 2.0,
    y: (CGFloat(size) - targetH) / 2.0,
    width: targetW,
    height: targetH
)
ctx.interpolationQuality = .high
ctx.draw(logo, in: drawRect)

guard let outImg = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    exit(1)
}
CGImageDestinationAddImage(dest, outImg, nil)
guard CGImageDestinationFinalize(dest) else {
    exit(1)
}
SWIFT

for sz in 16 32 128 256 512; do
    dbl="$(( sz * 2 ))"
    sips -z "${sz}" "${sz}" "${BASE_PNG}" --out "${ICONSET_DIR}/icon_${sz}x${sz}.png" >/dev/null
    sips -z "${dbl}" "${dbl}" "${BASE_PNG}" --out "${ICONSET_DIR}/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "${ICONSET_DIR}" -o "${RESOURCES_DIR}/AppIcon.icns"
rm -rf "${ICONSET_DIR}" "${BASE_PNG}"

cat > "${CONTENTS_DIR}/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>OdysseyOS</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>org.odysseyos.OdysseyOS</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Odyssey OS</string>
    <key>CFBundleDisplayName</key>
    <string>Odyssey OS</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.2.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

if [[ "${PORTABLE}" -eq 0 ]]; then
    cat > "${MACOS_DIR}/OdysseyOS" <<EOF
#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:\${PATH}"
SCRIPT_DIR="\$(cd "\$(dirname "\${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_ROOT="${REPO_ROOT}"
ODYSSEY_ROOT="\${ODYSSEY_ROOT:-\${DEFAULT_ROOT}}"

LLAMA_PID=""
cleanup() {
    if [[ -n "\${LLAMA_PID}" ]] && kill -0 "\${LLAMA_PID}" >/dev/null 2>&1; then
        kill "\${LLAMA_PID}" >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT INT TERM

cd "\${ODYSSEY_ROOT}"

# Start local llama-server automatically if not already listening on 8080
if ! curl -fsS http://127.0.0.1:8080/health >/dev/null 2>&1; then
    if command -v llama-server >/dev/null 2>&1 && [[ -d "\${ODYSSEY_ROOT}/models" ]]; then
        MODEL_FILE="\$(find "\${ODYSSEY_ROOT}/models" -maxdepth 1 -name '*4B*.gguf' ! -name 'mmproj*' | sort | head -n 1 || true)"
        if [[ -z "\${MODEL_FILE}" ]]; then
            MODEL_FILE="\$(find "\${ODYSSEY_ROOT}/models" -maxdepth 1 -name '*.gguf' ! -name 'mmproj*' | sort | head -n 1 || true)"
        fi
        MMPROJ_FILE="\$(find "\${ODYSSEY_ROOT}/models" -maxdepth 1 -name 'mmproj*.gguf' | sort | head -n 1 || true)"
        if [[ -n "\${MODEL_FILE}" ]]; then
            LLAMA_ARGS=(--model "\${MODEL_FILE}" --host 0.0.0.0 --port 8080 --ctx-size 8192 --jinja)
            if [[ -n "\${MMPROJ_FILE}" ]]; then
                LLAMA_ARGS+=(--mmproj "\${MMPROJ_FILE}")
            fi
            llama-server "\${LLAMA_ARGS[@]}" > "\${ODYSSEY_ROOT}/build/llama-server.log" 2>&1 &
            LLAMA_PID=\$!
        fi
    fi
fi

"\${SCRIPT_DIR}/odyssey-vm-bin"
EOF
    chmod +x "${MACOS_DIR}/OdysseyOS"
    echo "[odyssey-app] Built ${APP_DIR}"
    du -sh "${APP_DIR}"
    exit 0
fi

# --- Portable self-contained bundle ---
LLAMA_SRC="$(command -v llama-server || true)"
if [[ -z "${LLAMA_SRC}" ]]; then
    echo "[odyssey-app] Error: llama-server not found on host to bundle." >&2
    exit 1
fi
DISK_IMG="${ODYSSEY_DISK_IMG:-${BUILD_DIR}/odyssey-cutefish.img}"
if [[ ! -f "${DISK_IMG}" ]]; then
    if [[ "${ALLOW_NO_DISK}" -eq 1 ]]; then
        echo "[odyssey-app] Warning: ${DISK_IMG} not found; continuing without VM disk (--allow-no-disk)."
    else
        echo "[odyssey-app] Error: Missing ${DISK_IMG}." >&2
        exit 1
    fi
fi

mkdir -p "${FRAMEWORKS_DIR}" "${PLUGINS_DIR}"
cp "$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "${LLAMA_SRC}")" "${MACOS_DIR}/llama-server"
chmod 755 "${MACOS_DIR}/llama-server"

echo "[odyssey-app] Bundling llama-server dylibs and GGML plugins..."
python3 - "${MACOS_DIR}/llama-server" "${FRAMEWORKS_DIR}" "${PLUGINS_DIR}" "${TARGET_ARCH}" <<'PY'
from __future__ import annotations

import glob
import os
import shutil
import subprocess
import sys
from pathlib import Path

llama_bin = Path(sys.argv[1])
frameworks_dir = Path(sys.argv[2])
plugins_dir = Path(sys.argv[3])
target_arch = sys.argv[4]

prefixes = (
    ["/usr/local", "/opt/homebrew"]
    if target_arch == "x86_64"
    else ["/opt/homebrew", "/usr/local"]
)

search_dirs: list[Path] = []
for prefix in prefixes:
    search_dirs.extend([
        Path(f"{prefix}/opt/llama.cpp/lib"),
        Path(f"{prefix}/opt/ggml/lib"),
        Path(f"{prefix}/opt/openssl@4/lib"),
        Path(f"{prefix}/opt/openssl@3/lib"),
        Path(f"{prefix}/opt/libomp/lib"),
        Path(f"{prefix}/lib"),
    ])

# Copy GGML backend plugins (.so) into PlugIns/ggml
plugin_files: list[Path] = []
seen_plugin_names: set[str] = set()
for prefix in prefixes:
    for ggml_libexec in sorted(glob.glob(f"{prefix}/Cellar/ggml/*/libexec/*.so")):
        src = Path(ggml_libexec)
        if src.name in seen_plugin_names:
            continue
        seen_plugin_names.add(src.name)
        dst = plugins_dir / src.name
        shutil.copy2(src.resolve(), dst)
        dst.chmod(0o755)
        plugin_files.append(dst)


def otool_deps(target: Path) -> list[str]:
    out = subprocess.check_output(["otool", "-L", str(target)], text=True)
    deps: list[str] = []
    for line in out.splitlines()[1:]:
        dep = line.strip().split(" (", 1)[0].strip()
        if dep:
            deps.append(dep)
    return deps


def resolve_dep(dep: str) -> Path | None:
    if dep.startswith(("/System/", "/usr/lib/")):
        return None
    if dep.startswith("@rpath/"):
        name = dep.split("/", 1)[1]
        for d in search_dirs:
            cand = d / name
            if cand.exists():
                return cand
        return None
    p = Path(dep)
    return p if p.exists() else None


copied: dict[str, Path] = {}
queue: list[Path] = [llama_bin, *plugin_files]
seen: set[Path] = set()

while queue:
    cur = queue.pop(0)
    if cur in seen:
        continue
    seen.add(cur)
    for dep in otool_deps(cur):
        resolved = resolve_dep(dep)
        if resolved is None:
            continue
        name = Path(dep).name
        dst = frameworks_dir / name
        if name not in copied:
            shutil.copy2(resolved.resolve(), dst)
            dst.chmod(0o755)
            copied[name] = dst
            queue.append(dst)


def fix_macho(target: Path, rpaths: list[str], is_dylib: bool = False) -> None:
    existing_rpaths: set[str] = set()
    lout = subprocess.check_output(["otool", "-l", str(target)], text=True)
    lines = lout.splitlines()
    for i, line in enumerate(lines):
        if "cmd LC_RPATH" in line:
            for j in range(i + 1, min(i + 6, len(lines))):
                s = lines[j].strip()
                if s.startswith("path "):
                    existing_rpaths.add(s[5:].split(" (", 1)[0].strip())
                    break

    for rp in rpaths:
        if rp not in existing_rpaths:
            subprocess.run(["install_name_tool", "-add_rpath", rp, str(target)], check=False)

    if is_dylib:
        subprocess.run(["install_name_tool", "-id", f"@rpath/{target.name}", str(target)], check=True)

    for dep in otool_deps(target):
        if dep.startswith("/opt/homebrew/") or dep.startswith("/usr/local/"):
            new_dep = f"@rpath/{Path(dep).name}"
            subprocess.run(["install_name_tool", "-change", dep, new_dep, str(target)], check=True)


fix_macho(llama_bin, ["@executable_path/../Frameworks"], is_dylib=False)
for plugin in plugin_files:
    fix_macho(plugin, ["@loader_path/../../Frameworks"], is_dylib=True)
for dylib in copied.values():
    fix_macho(dylib, ["@loader_path"], is_dylib=True)

for target in [*copied.values(), *plugin_files, llama_bin]:
    subprocess.run(["codesign", "-s", "-", "--force", str(target)], check=True)
PY

# Verify bundled llama-server has no external Homebrew paths and runs cleanly
if otool -L "${MACOS_DIR}/llama-server" | grep -qE "(/opt/homebrew|/usr/local)"; then
    echo "[odyssey-app] Error: llama-server still references external Homebrew paths!" >&2
    exit 1
fi
GGML_BACKEND_PATH="${PLUGINS_DIR}" "${MACOS_DIR}/llama-server" --version >/dev/null
echo "[odyssey-app] Verified bundled llama-server + Metal/CPU GGML plugins."

# Bundle repo runtime payload and compressed VM disk into Resources/odyssey-data
DATA_DIR="${RESOURCES_DIR}/odyssey-data"
mkdir -p "${DATA_DIR}/build" "${DATA_DIR}/desktop"
cp -R "${REPO_ROOT}/ai-daemon" "${DATA_DIR}/ai-daemon"
cp -R "${REPO_ROOT}/ui" "${DATA_DIR}/ui"
cp -R "${REPO_ROOT}/desktop/applications" "${DATA_DIR}/desktop/applications"
cp -R "${REPO_ROOT}/desktop/icons" "${DATA_DIR}/desktop/icons"
cp -R "${REPO_ROOT}/desktop/plymouth" "${DATA_DIR}/desktop/plymouth"
cp -R "${REPO_ROOT}/desktop/scripts" "${DATA_DIR}/desktop/scripts"
find "${DATA_DIR}" -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true

if [[ -f "${BUILD_DIR}/cutefish-efi-vars.fd" ]]; then
    cp "${BUILD_DIR}/cutefish-efi-vars.fd" "${DATA_DIR}/build/cutefish-efi-vars.fd"
fi

if [[ -f "${DISK_IMG}" ]]; then
    echo "[odyssey-app] Compressing VM disk image (this may take a minute)..."
    COPYFILE_DISABLE=1 tar -C "$(dirname "${DISK_IMG}")" -czf "${DATA_DIR}/build/odyssey-cutefish.img.tar.gz" "$(basename "${DISK_IMG}")"
fi

cat > "${MACOS_DIR}/OdysseyOS" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESOURCES_DATA="${SCRIPT_DIR}/../Resources/odyssey-data"
USER_DATA="${ODYSSEY_DATA_DIR:-${HOME}/Library/Application Support/OdysseyOS}"

mkdir -p "${USER_DATA}/build" "${USER_DATA}/models"

if [[ ! -f "${USER_DATA}/build/odyssey-cutefish.img" ]]; then
    if [[ -f "${RESOURCES_DATA}/build/odyssey-cutefish.img.tar.gz" ]]; then
        osascript -e 'display notification "Preparing Odyssey OS disk image for first launch (about 15 seconds)..." with title "Odyssey OS"' >/dev/null 2>&1 || true
        cp -R "${RESOURCES_DATA}/ai-daemon" "${USER_DATA}/ai-daemon"
        cp -R "${RESOURCES_DATA}/ui" "${USER_DATA}/ui"
        cp -R "${RESOURCES_DATA}/desktop" "${USER_DATA}/desktop"
        if [[ -f "${RESOURCES_DATA}/build/cutefish-efi-vars.fd" ]]; then
            cp "${RESOURCES_DATA}/build/cutefish-efi-vars.fd" "${USER_DATA}/build/cutefish-efi-vars.fd"
        fi
        tar -xzf "${RESOURCES_DATA}/build/odyssey-cutefish.img.tar.gz" -C "${USER_DATA}/build"
    else
        osascript -e 'display dialog "No VM disk image is bundled in this build.\nPlace an odyssey-cutefish.img for your Mac architecture in ~/Library/Application Support/OdysseyOS/build/ before launching." buttons {"OK"} with icon caution with title "Odyssey OS"' >/dev/null 2>&1 || true
        exit 1
    fi
fi

LLAMA_BIN="${SCRIPT_DIR}/llama-server"
if [[ ! -x "${LLAMA_BIN}" ]]; then
    LLAMA_BIN="$(command -v llama-server || true)"
fi

export GGML_BACKEND_PATH="${SCRIPT_DIR}/../PlugIns/ggml"

LLAMA_PID=""
cleanup() {
    if [[ -n "${LLAMA_PID}" ]] && kill -0 "${LLAMA_PID}" >/dev/null 2>&1; then
        kill "${LLAMA_PID}" >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT INT TERM

cd "${USER_DATA}"

if ! curl -fsS http://127.0.0.1:8080/health >/dev/null 2>&1 && [[ -n "${LLAMA_BIN}" ]]; then
    MODEL_FILE="$(find "${USER_DATA}/models" -maxdepth 1 -name '*.gguf' ! -name 'mmproj*' | sort | head -n 1 || true)"
    if [[ -z "${MODEL_FILE}" ]]; then
        osascript -e 'display notification "Downloading local Qwen3-1.7B AI model in the background (~1.0 GB)..." with title "Odyssey OS"' >/dev/null 2>&1 || true
        (
            TARGET_MODEL="${USER_DATA}/models/Qwen3-1.7B-Q4_K_M.gguf"
            if curl -fL -C - --retry 2 -o "${TARGET_MODEL}.part" \
                "https://huggingface.co/Qwen/Qwen3-1.7B-GGUF/resolve/main/Qwen3-1.7B-Q4_K_M.gguf"; then
                mv "${TARGET_MODEL}.part" "${TARGET_MODEL}"
                "${LLAMA_BIN}" --model "${TARGET_MODEL}" --host 0.0.0.0 --port 8080 --ctx-size 8192 --jinja \
                    > "${USER_DATA}/build/llama-server.log" 2>&1
            fi
        ) >/dev/null 2>&1 &
        LLAMA_PID=$!
    else
        MMPROJ_FILE="$(find "${USER_DATA}/models" -maxdepth 1 -name 'mmproj*.gguf' | sort | head -n 1 || true)"
        LLAMA_ARGS=(--model "${MODEL_FILE}" --host 0.0.0.0 --port 8080 --ctx-size 8192 --jinja)
        if [[ -n "${MMPROJ_FILE}" ]]; then
            LLAMA_ARGS+=(--mmproj "${MMPROJ_FILE}")
        fi
        "${LLAMA_BIN}" "${LLAMA_ARGS[@]}" > "${USER_DATA}/build/llama-server.log" 2>&1 &
        LLAMA_PID=$!
    fi
fi

"${SCRIPT_DIR}/odyssey-vm-bin"
EOF
chmod +x "${MACOS_DIR}/OdysseyOS"

cp "${SCRIPT_DIR}/HOW_TO_RUN.txt" "${BUILD_DIR}/portable/HOW_TO_RUN.txt"

mkdir -p "${DIST_DIR}"
ZIP_PATH="${DIST_DIR}/Odyssey-OS-macOS-${TARGET_ARCH}.zip"
rm -f "${ZIP_PATH}"
echo "[odyssey-app] Creating ${ZIP_PATH}..."
(cd "${BUILD_DIR}/portable" && zip -0 -r -y "${ZIP_PATH}" "Odyssey OS.app" "HOW_TO_RUN.txt" >/dev/null)

echo "[odyssey-app] Portable build complete:"
du -sh "${APP_DIR}" "${ZIP_PATH}"
