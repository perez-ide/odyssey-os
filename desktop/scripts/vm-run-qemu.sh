#!/usr/bin/env bash
set -euo pipefail

# Launch the Odyssey OS Ubuntu 24.04 ARM64 VM on macOS using QEMU + HVF.
# Usage:
#   ./desktop/scripts/vm-run-qemu.sh --install   # Boot from ISO to install Ubuntu
#   ./desktop/scripts/vm-run-qemu.sh             # Boot from installed qcow2 disk

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BUILD_DIR="${REPO_ROOT}/build"
DISK_IMG="${BUILD_DIR}/odyssey-vm.qcow2"
UEFI_VARS="${BUILD_DIR}/odyssey-uefi-vars.fd"
ISO_IMG="${BUILD_DIR}/ubuntu-24.04-live-server-arm64.iso"

QEMU_PREFIX="$(brew --prefix qemu 2>/dev/null || echo /opt/homebrew/opt/qemu)"
QEMU_SHARE="${QEMU_PREFIX}/share/qemu"
UEFI_CODE="${QEMU_SHARE}/edk2-aarch64-code.fd"

if [[ ! -f "${UEFI_CODE}" ]]; then
    echo "[odyssey-qemu] Missing UEFI firmware: ${UEFI_CODE}" >&2
    exit 1
fi

mkdir -p "${BUILD_DIR}"

if [[ ! -f "${DISK_IMG}" ]]; then
    echo "[odyssey-qemu] Creating 20G thin-provisioned disk at ${DISK_IMG}"
    qemu-img create -f qcow2 "${DISK_IMG}" 20G
fi

if [[ ! -f "${UEFI_VARS}" ]]; then
    echo "[odyssey-qemu] Creating UEFI NVRAM vars file at ${UEFI_VARS}"
    dd if=/dev/zero of="${UEFI_VARS}" bs=1m count=64 status=none
fi

EXTRA_ARGS=()
if [[ "${1:-}" == "--install" ]]; then
    if [[ ! -f "${ISO_IMG}" ]]; then
        echo "[odyssey-qemu] Missing installer ISO: ${ISO_IMG}" >&2
        exit 1
    fi
    EXTRA_ARGS+=(-cdrom "${ISO_IMG}" -boot order=d)
fi

echo "[odyssey-qemu] Starting VM (SSH forwarded at localhost:2222 -> guest:22)"
exec qemu-system-aarch64 \
    -machine virt,highmem=on \
    -accel hvf \
    -cpu host \
    -smp 4 \
    -m 4096 \
    -drive "if=pflash,format=raw,readonly=on,file=${UEFI_CODE}" \
    -drive "if=pflash,format=raw,file=${UEFI_VARS}" \
    -drive "if=virtio,format=qcow2,file=${DISK_IMG}" \
    -device virtio-gpu-pci \
    -display cocoa \
    -device qemu-xhci \
    -device usb-kbd \
    -device usb-tablet \
    -netdev "user,id=net0,hostfwd=tcp::2222-:22" \
    -device virtio-net-pci,netdev=net0 \
    "${EXTRA_ARGS[@]}"
