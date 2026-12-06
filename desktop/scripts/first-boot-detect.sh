#!/usr/bin/env bash
set -euo pipefail

# Detect system RAM, CPU, and GPU on first boot; configure zram and /etc/odyssey/hardware.json.

ODYSSEY_ETC_DIR="${ODYSSEY_ETC_DIR:-/etc/odyssey}"
HARDWARE_JSON="${ODYSSEY_ETC_DIR}/hardware.json"
LLAMA_ENV="${ODYSSEY_ETC_DIR}/llama.env"

mkdir -p "${ODYSSEY_ETC_DIR}"

TOTAL_RAM_KB="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo 8388608)"
TOTAL_RAM_MB="$(( TOTAL_RAM_KB / 1024 ))"
CPU_CORES="$(nproc 2>/dev/null || echo 4)"
GPU_INFO="$(lspci 2>/dev/null | grep -iE 'vga|3d|display' | head -n 1 || echo 'unknown')"

if (( TOTAL_RAM_MB < 6144 )); then
    TIER="low_ram"
    FAST_MODEL="Qwen3-1.7B-Q4_K_M.gguf"
    HEAVY_MODEL=""
    IDLE_UNLOAD_SECONDS=60
    ENABLE_ZRAM=true
elif (( TOTAL_RAM_MB < 14336 )); then
    TIER="standard"
    FAST_MODEL="Qwen3-1.7B-Q4_K_M.gguf"
    HEAVY_MODEL="Qwen3-4B-Q4_K_M.gguf"
    IDLE_UNLOAD_SECONDS=0
    ENABLE_ZRAM=true
else
    TIER="high_ram"
    FAST_MODEL="Qwen3-1.7B-Q4_K_M.gguf"
    HEAVY_MODEL="Qwen3-8B-Q4_K_M.gguf"
    IDLE_UNLOAD_SECONDS=0
    ENABLE_ZRAM=false
fi

if [[ "${ENABLE_ZRAM}" == "true" ]] && [[ -w /etc/default/zramswap ]]; then
    cat > /etc/default/zramswap <<'EOF'
ALGO=zstd
SIZE=2048
PRIORITY=100
EOF
    systemctl restart zramswap 2>/dev/null || true
fi

cat > "${HARDWARE_JSON}" <<EOF
{
  "total_ram_mb": ${TOTAL_RAM_MB},
  "cpu_cores": ${CPU_CORES},
  "gpu": "${GPU_INFO//\"/\\\"}",
  "tier": "${TIER}",
  "fast_model": "${FAST_MODEL}",
  "heavy_model": "${HEAVY_MODEL}",
  "idle_unload_seconds": ${IDLE_UNLOAD_SECONDS},
  "zram_enabled": ${ENABLE_ZRAM}
}
EOF

cat > "${LLAMA_ENV}" <<EOF
ODYSSEY_HARDWARE_TIER=${TIER}
ODYSSEY_FAST_MODEL=/var/lib/odyssey/models/${FAST_MODEL}
ODYSSEY_THREADS=${CPU_CORES}
EOF

echo "[odyssey-first-boot] Configured tier=${TIER} (${TOTAL_RAM_MB} MiB RAM, ${CPU_CORES} cores)"
