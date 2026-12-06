#!/usr/bin/env bash
set -euo pipefail

# Package Odyssey OS (Cutefish 1.0 VM + auto-managed local llama-server) into build/Odyssey OS.app.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
BUILD_DIR="${REPO_ROOT}/build"
APP_DIR="${BUILD_DIR}/Odyssey OS.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "[odyssey-app] Compiling OdysseyVM..."
mkdir -p "${BUILD_DIR}"
swiftc -O "${SCRIPT_DIR}/OdysseyVM.swift" -o "${BUILD_DIR}/odyssey-vm"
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

// Clear transparent canvas
ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

// macOS icon tile inset (100px margin around squircle so Finder/Dock proportion matches native icons)
let inset: CGFloat = 64
let tileRect = CGRect(x: inset, y: inset, width: CGFloat(size) - inset * 2, height: CGFloat(size) - inset * 2)
let radius: CGFloat = tileRect.width * 0.225
let tilePath = CGPath(roundedRect: tileRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

// Pearl-white fill (#F8FAFC) + subtle #D8DDE6 border
ctx.saveGState()
ctx.addPath(tilePath)
ctx.setFillColor(CGColor(red: 248.0 / 255.0, green: 250.0 / 255.0, blue: 252.0 / 255.0, alpha: 1.0))
ctx.fillPath()

ctx.addPath(tilePath)
ctx.setStrokeColor(CGColor(red: 216.0 / 255.0, green: 221.0 / 255.0, blue: 230.0 / 255.0, alpha: 1.0))
ctx.setLineWidth(6.0)
ctx.strokePath()
ctx.restoreGState()

// Center cropped ODYSSEY wordmark inside the tile (~800px inside 896px tile, keeping 880px max width within 1024px)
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
        MODEL_FILE="\$(find "\${ODYSSEY_ROOT}/models" -maxdepth 1 -name '*.gguf' ! -name 'mmproj*' | sort | head -n 1 || true)"
        MMPROJ_FILE="\$(find "\${ODYSSEY_ROOT}/models" -maxdepth 1 -name 'mmproj*.gguf' | sort | head -n 1 || true)"
        if [[ -n "\${MODEL_FILE}" ]]; then
            LLAMA_ARGS=(--model "\${MODEL_FILE}" --host 0.0.0.0 --port 8080 --ctx-size 4096 --jinja)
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
