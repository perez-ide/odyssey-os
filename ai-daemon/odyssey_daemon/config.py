"""Hardware-tier detection and daemon configuration for Odyssey OS."""

from __future__ import annotations

import json
import os
from dataclasses import dataclass, field
from enum import Enum
from pathlib import Path
from typing import Optional


DEFAULT_HARDWARE_PATH = Path("/etc/odyssey/hardware.json")
DEFAULT_AUDIT_LOG_PATH = Path("/var/log/odyssey/audit.jsonl")
DEFAULT_HISTORY_PATH = Path("/var/lib/odyssey/history.jsonl")


class HardwareTier(str, Enum):
    """RAM-based execution profile selected at first boot."""

    LOW_RAM = "low_ram"
    STANDARD = "standard"
    HIGH_RAM = "high_ram"


@dataclass
class ModelSpec:
    """Metadata and serving parameters for a local GGUF model."""

    name: str
    filename: str
    ram_gb_estimate: float
    enable_thinking: bool = False
    idle_unload_seconds: Optional[int] = None


@dataclass
class DaemonConfig:
    """Runtime configuration for odyssey-daemon."""

    host: str = "127.0.0.1"
    port: int = 11435
    llama_server_url: str = "http://127.0.0.1:8080"
    models_dir: Path = Path("/var/lib/odyssey/models")
    audit_log_path: Path = DEFAULT_AUDIT_LOG_PATH
    history_path: Path = DEFAULT_HISTORY_PATH
    hardware_tier: HardwareTier = HardwareTier.STANDARD
    total_ram_mb: int = 8192
    fast_model: ModelSpec = field(
        default_factory=lambda: ModelSpec(
            name="Qwen3-1.7B",
            filename="Qwen3-1.7B-Q4_K_M.gguf",
            ram_gb_estimate=1.2,
            enable_thinking=False,
            idle_unload_seconds=None,
        )
    )
    heavy_model: Optional[ModelSpec] = field(
        default_factory=lambda: ModelSpec(
            name="Qwen3-4B",
            filename="Qwen3-4B-Q4_K_M.gguf",
            ram_gb_estimate=2.7,
            enable_thinking=True,
            idle_unload_seconds=120,
        )
    )
    dry_run: bool = False


def detect_tier(total_ram_mb: int) -> HardwareTier:
    """Classify total system RAM (in MiB) into an Odyssey hardware tier."""
    if total_ram_mb < 6144:
        return HardwareTier.LOW_RAM
    if total_ram_mb < 14336:
        return HardwareTier.STANDARD
    return HardwareTier.HIGH_RAM


def build_models_for_tier(tier: HardwareTier) -> tuple[ModelSpec, Optional[ModelSpec]]:
    """Return (fast_model, heavy_model) specs appropriate for the hardware tier."""
    if tier == HardwareTier.LOW_RAM:
        fast = ModelSpec(
            name="Qwen3-1.7B",
            filename="Qwen3-1.7B-Q4_K_M.gguf",
            ram_gb_estimate=1.2,
            enable_thinking=False,
            idle_unload_seconds=60,
        )
        return fast, None

    if tier == HardwareTier.STANDARD:
        fast = ModelSpec(
            name="Qwen3-1.7B",
            filename="Qwen3-1.7B-Q4_K_M.gguf",
            ram_gb_estimate=1.2,
            enable_thinking=False,
            idle_unload_seconds=None,
        )
        heavy = ModelSpec(
            name="Qwen3-4B",
            filename="Qwen3-4B-Q4_K_M.gguf",
            ram_gb_estimate=2.7,
            enable_thinking=True,
            idle_unload_seconds=120,
        )
        return fast, heavy

    fast = ModelSpec(
        name="Qwen3-1.7B",
        filename="Qwen3-1.7B-Q4_K_M.gguf",
        ram_gb_estimate=1.2,
        enable_thinking=False,
        idle_unload_seconds=None,
    )
    heavy = ModelSpec(
        name="Qwen3-8B",
        filename="Qwen3-8B-Q4_K_M.gguf",
        ram_gb_estimate=5.0,
        enable_thinking=True,
        idle_unload_seconds=180,
    )
    return fast, heavy


def _read_linux_ram_mb() -> int:
    """Read total RAM in MiB from /proc/meminfo when running on Linux."""
    meminfo = Path("/proc/meminfo")
    if meminfo.exists():
        for line in meminfo.read_text(encoding="utf-8", errors="ignore").splitlines():
            if line.startswith("MemTotal:"):
                parts = line.split()
                if len(parts) >= 2 and parts[1].isdigit():
                    return int(parts[1]) // 1024
    return 8192


def load_config(
    hardware_path: Path = DEFAULT_HARDWARE_PATH,
    dry_run: bool = False,
) -> DaemonConfig:
    """Load configuration from /etc/odyssey/hardware.json with safe defaults."""
    total_ram_mb = _read_linux_ram_mb()
    tier = detect_tier(total_ram_mb)

    if hardware_path.exists():
        try:
            payload = json.loads(hardware_path.read_text(encoding="utf-8"))
            if isinstance(payload.get("total_ram_mb"), int):
                total_ram_mb = payload["total_ram_mb"]
            raw_tier = payload.get("tier")
            if raw_tier in {t.value for t in HardwareTier}:
                tier = HardwareTier(raw_tier)
            else:
                tier = detect_tier(total_ram_mb)
        except (OSError, ValueError, TypeError):
            tier = detect_tier(total_ram_mb)

    fast_model, heavy_model = build_models_for_tier(tier)
    llama_url = os.environ.get("ODYSSEY_LLAMA_URL", "http://127.0.0.1:8080")
    models_dir = Path(os.environ.get("ODYSSEY_MODELS_DIR", "/var/lib/odyssey/models"))
    audit_path = Path(os.environ.get("ODYSSEY_AUDIT_LOG", str(DEFAULT_AUDIT_LOG_PATH)))
    history_path = Path(os.environ.get("ODYSSEY_HISTORY_PATH", str(DEFAULT_HISTORY_PATH)))

    if dry_run and audit_path == DEFAULT_AUDIT_LOG_PATH:
        audit_path = Path("./build/audit.jsonl")
    if dry_run and history_path == DEFAULT_HISTORY_PATH:
        history_path = Path("./build/history.jsonl")

    return DaemonConfig(
        llama_server_url=llama_url,
        models_dir=models_dir,
        audit_log_path=audit_path,
        history_path=history_path,
        hardware_tier=tier,
        total_ram_mb=total_ram_mb,
        fast_model=fast_model,
        heavy_model=heavy_model,
        dry_run=dry_run,
    )
