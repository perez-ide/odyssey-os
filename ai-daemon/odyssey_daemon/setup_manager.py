"""Hardware detection and first-boot model setup manager for Odyssey OS."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import threading
import urllib.request
from pathlib import Path
from typing import Any, Dict, List

from .config import HardwareTier, detect_tier


MODEL_PROFILES: Dict[str, Dict[str, Any]] = {
    HardwareTier.LOW_RAM.value: {
        "tier": HardwareTier.LOW_RAM.value,
        "title": "Odyssey Light (4 GB+ RAM)",
        "summary": "Fast local assistant + lightweight OCR screen reading.",
        "min_ram_gb": 4,
        "download_gb": 1.05,
        "vision_mode": "ocr",
        "files": [
            {
                "filename": "Qwen3-1.7B-Q4_K_M.gguf",
                "url": "https://huggingface.co/Qwen/Qwen3-1.7B-GGUF/resolve/main/Qwen3-1.7B-Q4_K_M.gguf",
            }
        ],
    },
    HardwareTier.STANDARD.value: {
        "tier": HardwareTier.STANDARD.value,
        "title": "Odyssey Standard + Screen Vision (8 GB+ RAM)",
        "summary": "Balanced chat, OS control, and full local Screen Vision in one model.",
        "min_ram_gb": 8,
        "download_gb": 2.6,
        "vision_mode": "vlm",
        "files": [
            {
                "filename": "Qwen2.5-VL-3B-Instruct-Q4_K_M.gguf",
                "url": "https://huggingface.co/unsloth/Qwen2.5-VL-3B-Instruct-GGUF/resolve/main/Qwen2.5-VL-3B-Instruct-Q4_K_M.gguf",
            },
            {
                "filename": "mmproj-Qwen2.5-VL-3B-f16.gguf",
                "url": "https://huggingface.co/unsloth/Qwen2.5-VL-3B-Instruct-GGUF/resolve/main/mmproj-F16.gguf",
            },
        ],
    },
    HardwareTier.HIGH_RAM.value: {
        "tier": HardwareTier.HIGH_RAM.value,
        "title": "Odyssey Pro + Hi-Res Vision (16 GB+ RAM)",
        "summary": "Larger 7B reasoning + high-detail Screen Vision.",
        "min_ram_gb": 16,
        "download_gb": 5.2,
        "vision_mode": "vlm",
        "files": [
            {
                "filename": "Qwen2.5-VL-7B-Instruct-Q4_K_M.gguf",
                "url": "https://huggingface.co/unsloth/Qwen2.5-VL-7B-Instruct-GGUF/resolve/main/Qwen2.5-VL-7B-Instruct-Q4_K_M.gguf",
            },
            {
                "filename": "mmproj-Qwen2.5-VL-7B-f16.gguf",
                "url": "https://huggingface.co/unsloth/Qwen2.5-VL-7B-Instruct-GGUF/resolve/main/mmproj-F16.gguf",
            },
        ],
    },
}


def detect_hardware() -> Dict[str, Any]:
    """Detect RAM, CPU cores, GPU summary, disk space, and recommended model tier."""
    total_ram_mb = 8192
    meminfo = Path("/proc/meminfo")
    if meminfo.exists():
        for line in meminfo.read_text(encoding="utf-8", errors="ignore").splitlines():
            if line.startswith("MemTotal:"):
                parts = line.split()
                if len(parts) >= 2 and parts[1].isdigit():
                    total_ram_mb = int(parts[1]) // 1024
                    break
    elif shutil.which("sysctl") is not None:
        proc = subprocess.run(["sysctl", "-n", "hw.memsize"], capture_output=True, text=True, check=False)
        if proc.returncode == 0 and proc.stdout.strip().isdigit():
            total_ram_mb = int(proc.stdout.strip()) // (1024 * 1024)

    cpu_cores = os.cpu_count() or 4
    gpu_info = "Integrated / CPU"
    if shutil.which("lspci") is not None:
        proc = subprocess.run(["lspci"], capture_output=True, text=True, check=False)
        if proc.returncode == 0:
            for line in proc.stdout.splitlines():
                if any(tok in line.lower() for tok in ("vga", "3d", "display")):
                    gpu_info = line.split(":", 2)[-1].strip() or gpu_info
                    break

    disk_target = Path("/var/lib/odyssey/models")
    if not disk_target.exists():
        disk_target = Path.home()
    free_gb = round(shutil.disk_usage(disk_target).free / (1024 ** 3), 1)
    recommended = detect_tier(total_ram_mb).value

    return {
        "total_ram_mb": total_ram_mb,
        "total_ram_gb": round(total_ram_mb / 1024.0, 1),
        "cpu_cores": cpu_cores,
        "gpu": gpu_info,
        "free_disk_gb": free_gb,
        "recommended_tier": recommended,
    }


class SetupManager:
    """Manages first-boot model tier selection, background download, and completion marker."""

    def __init__(
        self,
        models_dir: Path,
        config_dir: Path | None = None,
        dry_run: bool = False,
    ) -> None:
        self._models_dir = models_dir
        self._config_dir = config_dir or (Path.home() / ".config/odyssey")
        self._dry_run = dry_run
        self._lock = threading.Lock()
        self._status = "idle"  # idle | downloading | completed | skipped | error
        self._selected_tier = ""
        self._percent = 0
        self._message = ""
        self._current_file = ""

    def is_completed(self) -> bool:
        return (self._config_dir / "setup-complete").exists()

    def hardware_summary(self) -> Dict[str, Any]:
        hw = detect_hardware()
        profiles: List[Dict[str, Any]] = []
        for key in (HardwareTier.LOW_RAM.value, HardwareTier.STANDARD.value, HardwareTier.HIGH_RAM.value):
            profile = dict(MODEL_PROFILES[key])
            profile["recommended"] = key == hw["recommended_tier"]
            profiles.append(profile)
        return {
            "hardware": hw,
            "profiles": profiles,
            "setup_completed": self.is_completed(),
        }

    def progress(self) -> Dict[str, Any]:
        with self._lock:
            return {
                "status": self._status,
                "tier": self._selected_tier,
                "percent": self._percent,
                "message": self._message,
                "current_file": self._current_file,
                "setup_completed": self.is_completed(),
            }

    def _mark_complete(self, tier: str, skipped: bool = False) -> None:
        self._config_dir.mkdir(parents=True, exist_ok=True)
        profile = MODEL_PROFILES.get(tier, MODEL_PROFILES[HardwareTier.STANDARD.value])
        (self._config_dir / "setup-complete").write_text(
            json.dumps({"tier": tier, "skipped": skipped, "vision_mode": profile["vision_mode"]}),
            encoding="utf-8",
        )

    def skip(self) -> Dict[str, Any]:
        hw = detect_hardware()
        tier = hw["recommended_tier"]
        self._mark_complete(tier=tier, skipped=True)
        with self._lock:
            self._status = "skipped"
            self._selected_tier = tier
            self._percent = 100
            self._message = "Setup skipped. You can download AI models anytime from Settings."
        return self.progress()

    def start_download(self, tier: str) -> Dict[str, Any]:
        cleaned = (tier or "").strip()
        if cleaned not in MODEL_PROFILES:
            raise ValueError(f"Unknown model tier '{tier}'")

        profile = MODEL_PROFILES[cleaned]
        if self._dry_run:
            self._mark_complete(cleaned, skipped=False)
            with self._lock:
                self._status = "completed"
                self._selected_tier = cleaned
                self._percent = 100
                self._current_file = profile["files"][0]["filename"]
                self._message = f"Dry-run configured {profile['title']}."
            return self.progress()

        with self._lock:
            if self._status == "downloading":
                return self.progress()
            self._status = "downloading"
            self._selected_tier = cleaned
            self._percent = 2
            self._current_file = profile["files"][0]["filename"]
            self._message = f"Preparing {profile['title']}..."

        worker = threading.Thread(target=self._run_download, args=(cleaned,), daemon=True)
        worker.start()
        return self.progress()

    def _run_download(self, tier: str) -> None:
        profile = MODEL_PROFILES[tier]
        files = profile["files"]
        try:
            self._models_dir.mkdir(parents=True, exist_ok=True)
            total_files = max(1, len(files))
            for idx, item in enumerate(files):
                dest = self._models_dir / item["filename"]
                with self._lock:
                    self._current_file = item["filename"]
                    self._message = f"Downloading {item['filename']} ({idx + 1}/{total_files})..."
                if not dest.exists() or dest.stat().st_size == 0:
                    if shutil.which("curl") is not None:
                        proc = subprocess.run(
                            ["curl", "-fL", "-C", "-", "--retry", "2", "-o", str(dest), item["url"]],
                            capture_output=True,
                            text=True,
                            check=False,
                        )
                        if proc.returncode != 0:
                            raise RuntimeError(proc.stderr.strip() or f"curl failed for {item['filename']}")
                    else:
                        with urllib.request.urlopen(item["url"], timeout=120) as resp, dest.open("wb") as handle:
                            shutil.copyfileobj(resp, handle)
                with self._lock:
                    self._percent = int(((idx + 1) / total_files) * 95)

            self._mark_complete(tier=tier, skipped=False)
            with self._lock:
                self._status = "completed"
                self._percent = 100
                self._current_file = ""
                self._message = f"{profile['title']} is ready."
        except Exception as exc:  # pragma: no cover - network failure guard
            with self._lock:
                self._status = "error"
                self._message = f"Download failed: {exc}"
