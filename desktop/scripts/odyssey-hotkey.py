#!/usr/bin/env python3
"""Lightweight Linux evdev global hotkey listener for Odyssey OS (Cutefish Wayland).

Listens on /dev/input/event* for:
- Meta+Space or Alt+Space: toggle Odyssey Summon overlay
- Meta+Shift+R or Alt+Shift+R: run Odyssey clipboard text rewrite
"""

from __future__ import annotations

import glob
import os
import select
import struct
import subprocess
import time
from typing import Dict, List

EV_KEY = 0x01
KEY_EVENT_STRUCT = struct.Struct("llHHi")  # struct input_event on 64-bit Linux (24 bytes)

KEY_LEFTSHIFT = 42
KEY_RIGHTSHIFT = 54
KEY_LEFTALT = 56
KEY_RIGHTALT = 100
KEY_LEFTMETA = 125
KEY_RIGHTMETA = 126
KEY_SPACE = 57
KEY_R = 19

ALT_KEYS = {KEY_LEFTALT, KEY_RIGHTALT}
META_KEYS = {KEY_LEFTMETA, KEY_RIGHTMETA}
SHIFT_KEYS = {KEY_LEFTSHIFT, KEY_RIGHTSHIFT}


def _open_input_devices() -> Dict[int, object]:
    fds: Dict[int, object] = {}
    for path in sorted(glob.glob("/dev/input/event*")):
        try:
            f = open(path, "rb", buffering=0)
            os.set_blocking(f.fileno(), False)
            fds[f.fileno()] = f
        except OSError:
            continue
    return fds


def _session_env(user_uid: int) -> Dict[str, str]:
    runtime_dir = f"/run/user/{user_uid}"
    env = {
        "HOME": "/home/odyssey",
        "USER": "odyssey",
        "XDG_RUNTIME_DIR": runtime_dir,
        "DBUS_SESSION_BUS_ADDRESS": f"unix:path={runtime_dir}/bus",
        "QT_QPA_PLATFORMTHEME": "cutefish",
        "PATH": "/usr/local/bin:/usr/bin:/bin",
    }
    # Discover active Wayland socket inside XDG_RUNTIME_DIR (Cutefish uses cutefish-0)
    wayland_candidates = sorted(
        glob.glob(f"{runtime_dir}/cutefish-*") + glob.glob(f"{runtime_dir}/wayland-*")
    )
    for cand in wayland_candidates:
        name = os.path.basename(cand)
        if not name.endswith(".lock") and not name.endswith("-shell.control"):
            env["WAYLAND_DISPLAY"] = name
            env["QT_QPA_PLATFORM"] = "wayland"
            break
    if os.path.exists("/tmp/.X11-unix/X0"):
        env["DISPLAY"] = ":0"
    return env


def _trigger_script(script_path: str, user_uid: int) -> None:
    if not os.path.exists(script_path):
        return
    env = _session_env(user_uid)
    try:
        subprocess.Popen(
            ["runuser", "-u", "odyssey", "--", script_path],
            env=env,
            start_new_session=True,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except OSError:
        pass


def main() -> int:
    user_uid = int(os.environ.get("ODYSSEY_UID", "1000"))
    summon_script = os.environ.get(
        "ODYSSEY_SUMMON_SCRIPT", "/mnt/odyssey/ui/scripts/odyssey-summon.sh"
    )
    if not os.path.exists(summon_script):
        summon_script = "/usr/share/odyssey/ui/scripts/odyssey-summon.sh"
    rewrite_script = os.environ.get(
        "ODYSSEY_REWRITE_SCRIPT", "/mnt/odyssey/ui/scripts/odyssey-rewrite-hotkey.sh"
    )
    if not os.path.exists(rewrite_script):
        rewrite_script = "/usr/share/odyssey/ui/scripts/odyssey-rewrite-hotkey.sh"

    fds = _open_input_devices()
    pressed: set[int] = set()
    last_trigger = 0.0
    last_scan = time.monotonic()

    while True:
        now = time.monotonic()
        if not fds or (now - last_scan >= 15.0):
            if not fds:
                time.sleep(1.0)
            new_fds = _open_input_devices()
            if len(new_fds) != len(fds):
                for f in fds.values():
                    try:
                        f.close()
                    except OSError:
                        pass
                fds = new_fds
            else:
                for f in new_fds.values():
                    try:
                        f.close()
                    except OSError:
                        pass
            last_scan = now
            if not fds:
                continue

        readable, _, _ = select.select(list(fds.keys()), [], [], 2.0)
        for fd in readable:
            f = fds.get(fd)
            if f is None:
                continue
            try:
                chunk = f.read(KEY_EVENT_STRUCT.size * 16)
            except (BlockingIOError, OSError):
                continue
            if not chunk:
                continue
            for offset in range(0, len(chunk) - KEY_EVENT_STRUCT.size + 1, KEY_EVENT_STRUCT.size):
                _, _, ev_type, code, value = KEY_EVENT_STRUCT.unpack_from(chunk, offset)
                if ev_type != EV_KEY:
                    continue
                if value == 1:  # key press
                    pressed.add(code)
                    meta_down = bool(pressed & META_KEYS)
                    alt_down = bool(pressed & ALT_KEYS)
                    shift_down = bool(pressed & SHIFT_KEYS)
                    now_ts = time.monotonic()
                    if (meta_down or alt_down) and code == KEY_SPACE and (now_ts - last_trigger) > 0.25:
                        last_trigger = now_ts
                        _trigger_script(summon_script, user_uid)
                    elif (meta_down or alt_down) and shift_down and code == KEY_R and (now_ts - last_trigger) > 0.25:
                        last_trigger = now_ts
                        _trigger_script(rewrite_script, user_uid)
                elif value == 0:  # key release
                    pressed.discard(code)


if __name__ == "__main__":
    raise SystemExit(main())
