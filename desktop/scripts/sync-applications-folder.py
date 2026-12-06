#!/usr/bin/env python3
"""Populate /Applications with clean symlinks to installed GUI .desktop apps."""

from __future__ import annotations

import os
import re
import sys
from configparser import RawConfigParser
from pathlib import Path


def _parse_desktop_entry(path: Path) -> tuple[bool, str]:
    """Return (visible_app, display_name) for a .desktop file."""
    cp = RawConfigParser(interpolation=None)
    cp.optionxform = str  # preserve key case
    try:
        cp.read(path, encoding="utf-8")
    except Exception:
        return False, ""

    if not cp.has_section("Desktop Entry"):
        return False, ""

    sec = cp["Desktop Entry"]
    if sec.get("Type", "").strip() != "Application":
        return False, ""
    if sec.get("NoDisplay", "").strip().lower() == "true":
        return False, ""
    if sec.get("Hidden", "").strip().lower() == "true":
        return False, ""

    name = sec.get("Name", "").strip() or path.stem
    safe_name = re.sub(r"[/\x00]+", "-", name).strip()
    return True, safe_name or path.stem


def sync_applications_folder(apps_folder: Path = Path("/Applications")) -> dict[str, object]:
    """Sync symlinks in /Applications for all visible system and user .desktop launchers."""
    if not apps_folder.exists():
        try:
            apps_folder.mkdir(parents=True, exist_ok=True)
        except OSError as exc:
            return {"synced": 0, "skipped": True, "reason": str(exc)}

    if not os.access(apps_folder, os.W_OK | os.X_OK):
        return {"synced": 0, "skipped": True, "reason": f"{apps_folder} is not writable"}

    source_dirs = [
        Path("/usr/share/applications"),
        Path("/usr/local/share/applications"),
        Path.home() / ".local/share/applications",
    ]

    # Remove stale symlinks pointing into application .desktop dirs
    for entry in list(apps_folder.iterdir()):
        if not entry.is_symlink():
            continue
        try:
            target = os.readlink(entry)
        except OSError:
            continue
        if target.endswith(".desktop") and "/applications/" in target:
            try:
                entry.unlink()
            except OSError:
                pass

    desired: dict[str, Path] = {}
    for src_dir in source_dirs:
        if not src_dir.is_dir():
            continue
        for desktop_file in sorted(src_dir.glob("*.desktop")):
            if not desktop_file.is_file():
                continue
            visible, display_name = _parse_desktop_entry(desktop_file)
            if not visible:
                continue
            link_name = f"{display_name}.desktop"
            # User local entries overwrite system entries with the same display name
            desired[link_name] = desktop_file

    synced = 0
    for link_name, target_path in desired.items():
        link_path = apps_folder / link_name
        if link_path.exists() and not link_path.is_symlink():
            # Leave non-symlink user files untouched
            continue
        try:
            if link_path.is_symlink():
                link_path.unlink()
            link_path.symlink_to(target_path)
            synced += 1
        except OSError:
            continue

    return {"synced": synced, "skipped": False, "folder": str(apps_folder)}


def main() -> int:
    apps_dir = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("/Applications")
    result = sync_applications_folder(apps_dir)
    if result.get("skipped"):
        print(f"[sync-applications] Skipped {apps_dir}: {result.get('reason')}")
        return 0
    print(f"[sync-applications] Synced {result.get('synced')} app shortcuts in {apps_dir}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
