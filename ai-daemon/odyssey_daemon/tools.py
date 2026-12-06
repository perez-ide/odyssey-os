"""Whitelisted MVP tool registry and execution stubs for Odyssey OS."""

from __future__ import annotations

import base64
import os
import re
import shlex
import shutil
import signal
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional
from urllib.parse import urlparse

from .permissions import RiskLevel


_FIELD_CODE_RE = re.compile(r"^%[fFuUdDnNickvm]$")
_INLINE_FIELD_CODE_RE = re.compile(r"%[fFuUdDnNickvm]")

_APP_ALIASES: Dict[str, List[str]] = {
    "filemanager": ["cutefish-filemanager.desktop", "org.kde.dolphin.desktop", "dolphin", "thunar", "nautilus", "pcmanfm"],
    "files": ["cutefish-filemanager.desktop", "org.kde.dolphin.desktop", "dolphin", "thunar", "nautilus", "pcmanfm"],
    "explorer": ["cutefish-filemanager.desktop", "org.kde.dolphin.desktop", "dolphin", "thunar", "nautilus", "pcmanfm"],
    "finder": ["cutefish-filemanager.desktop", "org.kde.dolphin.desktop", "dolphin", "thunar", "nautilus", "pcmanfm"],
    "terminal": ["cutefish-terminal.desktop", "cutefish-terminal", "org.kde.konsole.desktop", "konsole", "alacritty", "gnome-terminal", "xterm", "x-terminal-emulator"],
    "console": ["cutefish-terminal.desktop", "cutefish-terminal", "org.kde.konsole.desktop", "konsole", "alacritty", "gnome-terminal", "xterm", "x-terminal-emulator"],
    "shell": ["cutefish-terminal.desktop", "cutefish-terminal", "org.kde.konsole.desktop", "konsole", "alacritty", "gnome-terminal", "xterm", "x-terminal-emulator"],
    "cmd": ["cutefish-terminal.desktop", "cutefish-terminal", "org.kde.konsole.desktop", "konsole", "alacritty", "gnome-terminal", "xterm", "x-terminal-emulator"],
    "bash": ["cutefish-terminal.desktop", "cutefish-terminal", "org.kde.konsole.desktop", "konsole", "alacritty", "gnome-terminal", "xterm", "x-terminal-emulator"],
    "commandprompt": ["cutefish-terminal.desktop", "cutefish-terminal", "org.kde.konsole.desktop", "konsole", "alacritty", "gnome-terminal", "xterm", "x-terminal-emulator"],
    "settings": ["cutefish-settings.desktop", "systemsettings.desktop", "org.kde.systemsettings.desktop", "org.kde.plasma.settings.open.desktop"],
    "systemsettings": ["cutefish-settings.desktop", "systemsettings.desktop", "org.kde.systemsettings.desktop", "org.kde.plasma.settings.open.desktop"],
    "preferences": ["cutefish-settings.desktop", "systemsettings.desktop", "org.kde.systemsettings.desktop", "org.kde.plasma.settings.open.desktop"],
    "controlpanel": ["cutefish-settings.desktop", "systemsettings.desktop", "org.kde.systemsettings.desktop", "org.kde.plasma.settings.open.desktop"],
    "editor": ["cutefish-texteditor.desktop", "cutefish-text-editor.desktop", "org.kde.kate.desktop", "org.kde.kwrite.desktop"],
    "texteditor": ["cutefish-texteditor.desktop", "cutefish-text-editor.desktop", "org.kde.kate.desktop", "org.kde.kwrite.desktop"],
    "notepad": ["cutefish-texteditor.desktop", "cutefish-text-editor.desktop", "org.kde.kate.desktop", "org.kde.kwrite.desktop"],
    "monitor": ["cutefish-system-monitor.desktop", "cutefish-systemmonitor.desktop", "org.kde.systemmonitor.desktop"],
    "systemmonitor": ["cutefish-system-monitor.desktop", "cutefish-systemmonitor.desktop", "org.kde.systemmonitor.desktop"],
    "taskmanager": ["cutefish-system-monitor.desktop", "cutefish-systemmonitor.desktop", "org.kde.systemmonitor.desktop"],
    "calculator": ["cutefish-calculator.desktop", "cutefish-calculator"],
    "calc": ["cutefish-calculator.desktop", "cutefish-calculator"],
    "calendar": ["cutefish-calendar.desktop", "cutefish-calendar"],
    "clock": ["cutefish-clock.desktop", "cutefish-clock"],
    "video": ["cutefish-videoplayer.desktop", "cutefish-video-player.desktop"],
    "videoplayer": ["cutefish-videoplayer.desktop", "cutefish-video-player.desktop"],
    "player": ["cutefish-videoplayer.desktop", "cutefish-video-player.desktop"],
    "summon": ["odyssey-summon.desktop"],
    "chat": ["odyssey-chat.desktop"],
    "assistant": ["odyssey-chat.desktop"],
    "odyssey": ["odyssey-chat.desktop"],
    "odysseychat": ["odyssey-chat.desktop"],
    "odysseyassistant": ["odyssey-chat.desktop"],
    "store": ["odyssey-store.desktop"],
    "appstore": ["odyssey-store.desktop"],
    "softwarecenter": ["odyssey-store.desktop"],
    "software": ["odyssey-store.desktop"],
    "odysseystore": ["odyssey-store.desktop"],
    "browser": ["chromium.desktop", "chromium", "firefox.desktop", "firefox_firefox.desktop", "google-chrome.desktop", "org.gnome.Epiphany.desktop", "org.kde.falkon.desktop"],
    "web": ["chromium.desktop", "chromium", "firefox.desktop", "firefox_firefox.desktop", "google-chrome.desktop", "org.gnome.Epiphany.desktop", "org.kde.falkon.desktop"],
    "webbrowser": ["chromium.desktop", "chromium", "firefox.desktop", "firefox_firefox.desktop", "google-chrome.desktop", "org.gnome.Epiphany.desktop", "org.kde.falkon.desktop"],
    "android": ["odyssey-android.desktop", "Waydroid.desktop", "waydroid.desktop"],
    "waydroid": ["odyssey-android.desktop", "Waydroid.desktop", "waydroid.desktop"],
}

_PROTECTED_BINARIES = {
    "plasmashell",
    "cutefish-compositor",
    "cutefish-core",
    "cutefish-services",
    "cutefish-dm",
    "cutefish-dock",
    "cutefish-statusbar",
    "cutefish-session",
    "cutefish-shell",
    "cutefish-launcher",
    "cutefish-settings-daemon",
    "xwayland",
    "pipewire",
    "wireplumber",
    "kwin_x11",
    "kwin_wayland",
    "systemd",
    "sshd",
    "xorg",
    "sddm",
    "dbus-daemon",
    "odyssey-daemon",
    "python3",
    "bash",
    "sh",
}


@dataclass
class DesktopApp:
    """Parsed freedesktop .desktop application entry."""

    desktop_id: str
    stem: str
    name: str
    generic_name: str
    keywords: List[str]
    exec_cmd: List[str]
    binary: str
    no_display: bool
    terminal: bool
    path: Path


def _normalize_compact(value: str) -> str:
    return re.sub(r"[^a-z0-9]+", "", value.lower())


def _extract_binary(exec_cmd: List[str]) -> str:
    """Return executable basename, skipping leading `env` and KEY=VAL assignments."""
    idx = 0
    if exec_cmd and Path(exec_cmd[0]).name == "env":
        idx = 1
        while idx < len(exec_cmd) and "=" in exec_cmd[idx] and not exec_cmd[idx].startswith("-"):
            idx += 1
    if idx < len(exec_cmd):
        return Path(exec_cmd[idx]).name
    return Path(exec_cmd[0]).name if exec_cmd else ""


def _parse_desktop_file(path: Path) -> Optional[DesktopApp]:
    """Parse the [Desktop Entry] section of a .desktop file."""
    try:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return None

    in_entry = False
    fields: Dict[str, str] = {}
    for raw_line in lines:
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("[") and line.endswith("]"):
            if line == "[Desktop Entry]":
                in_entry = True
                continue
            if in_entry:
                break
            continue
        if not in_entry or "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        # Ignore localized keys such as Name[fr]
        if "[" in key:
            continue
        fields[key] = value.strip()

    if fields.get("Type", "") != "Application":
        return None
    if fields.get("Hidden", "").lower() == "true":
        return None

    exec_raw = fields.get("Exec", "").strip()
    if not exec_raw:
        return None
    try:
        tokens = shlex.split(exec_raw)
    except ValueError:
        return None

    exec_cmd: List[str] = []
    for tok in tokens:
        if _FIELD_CODE_RE.match(tok):
            continue
        cleaned = _INLINE_FIELD_CODE_RE.sub("", tok).strip()
        if cleaned:
            exec_cmd.append(cleaned)
    if not exec_cmd:
        return None

    binary = _extract_binary(exec_cmd)
    if not binary:
        return None

    keywords_raw = fields.get("Keywords", "")
    keywords = [kw.strip().lower() for kw in keywords_raw.split(";") if kw.strip()]
    return DesktopApp(
        desktop_id=path.name,
        stem=path.stem,
        name=fields.get("Name", path.stem),
        generic_name=fields.get("GenericName", ""),
        keywords=keywords,
        exec_cmd=exec_cmd,
        binary=binary,
        no_display=fields.get("NoDisplay", "").lower() == "true",
        terminal=fields.get("Terminal", "").lower() == "true",
        path=path,
    )


def _discover_desktop_apps(apps_dirs: Optional[List[Path]] = None) -> List[DesktopApp]:
    """Discover installed .desktop applications; user directory entries override system entries."""
    dirs = apps_dirs or [
        Path("/usr/share/applications"),
        Path("/var/lib/flatpak/exports/share/applications"),
        Path.home() / ".local/share/applications",
        Path.home() / ".local/share/flatpak/exports/share/applications",
    ]
    by_id: Dict[str, DesktopApp] = {}
    for app_dir in dirs:
        if not app_dir.exists():
            continue
        for desktop in sorted(app_dir.glob("*.desktop")):
            parsed = _parse_desktop_file(desktop)
            if parsed is not None:
                by_id[parsed.desktop_id] = parsed
    return sorted(by_id.values(), key=lambda app: app.desktop_id)


def _is_visible_app(app: DesktopApp) -> bool:
    return not app.no_display and not app.stem.lower().startswith("kcm_")


def _resolve_app(query: str, apps: Optional[List[DesktopApp]] = None) -> Optional[DesktopApp]:
    """Resolve an application name, generic name, alias, or .desktop ID to a DesktopApp."""
    cleaned = query.strip()
    if not cleaned:
        return None
    q_lower = cleaned.lower()
    q_compact = _normalize_compact(cleaned)
    discovered = _discover_desktop_apps() if apps is None else apps

    # Tier 1: exact desktop_id or stem match (even if no_display=True for explicit IDs).
    for app in discovered:
        if q_lower in {app.desktop_id.lower(), app.stem.lower()}:
            return app

    visible = [app for app in discovered if _is_visible_app(app)]
    visible_non_term = [app for app in visible if not app.terminal]
    search_pool = visible_non_term or visible

    # Tier 2: exact match on name, binary, or generic_name among visible apps.
    for app in search_pool:
        candidates = {
            app.name.lower(),
            _normalize_compact(app.name),
            app.binary.lower(),
            app.generic_name.lower(),
            _normalize_compact(app.generic_name),
        }
        candidates.discard("")
        if q_lower in candidates or (q_compact and q_compact in candidates):
            return app

    # Tier 3: alias lookup against installed desktop entries.
    alias_candidates = _APP_ALIASES.get(q_compact, [])
    for candidate in alias_candidates:
        cand_lower = candidate.lower()
        for app in discovered:
            if cand_lower in {app.desktop_id.lower(), app.stem.lower(), app.binary.lower()}:
                return app

    # Tier 4: exact keyword match among visible non-terminal apps.
    for app in search_pool:
        kw_compact = {_normalize_compact(kw) for kw in app.keywords}
        if q_lower in app.keywords or (q_compact and q_compact in kw_compact):
            return app

    # Tier 5: substring match on name, generic_name, stem, or binary (prefer shorter matches).
    matches: List[tuple] = []
    for app in search_pool:
        fields = [app.name, app.generic_name, app.stem, app.binary]
        for field in fields:
            f_lower = field.lower()
            f_compact = _normalize_compact(field)
            if (q_lower and q_lower in f_lower) or (q_compact and q_compact in f_compact):
                matches.append((len(f_lower), app))
                break
    if matches:
        matches.sort(key=lambda item: (item[0], item[1].desktop_id))
        return matches[0][1]

    # Fallback: check alias binaries or query itself on PATH.
    bin_candidates = [*alias_candidates, cleaned]
    for candidate in bin_candidates:
        if candidate.endswith(".desktop"):
            continue
        if not re.fullmatch(r"[A-Za-z0-9._+-]+", candidate):
            continue
        if shutil.which(candidate) is not None:
            return DesktopApp(
                desktop_id=candidate,
                stem=candidate,
                name=candidate,
                generic_name="",
                keywords=[],
                exec_cmd=[candidate],
                binary=Path(candidate).name,
                no_display=False,
                terminal=False,
                path=Path(candidate),
            )
    return None


def _launch_detached(cmd: List[str], dry_run: bool) -> Dict[str, Any]:
    """Launch a desktop GUI application detached without blocking the daemon."""
    if dry_run:
        return {"executed": False, "dry_run": True, "command": cmd}
    exe = cmd[0]
    exe_exists = Path(exe).is_file() if Path(exe).is_absolute() else shutil.which(exe) is not None
    if not exe_exists:
        return {"executed": False, "command": cmd, "error": f"Executable not found: {exe}"}
    try:
        proc = subprocess.Popen(
            cmd,
            start_new_session=True,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    except OSError as exc:
        return {"executed": False, "command": cmd, "error": str(exc)}

    try:
        proc.wait(timeout=0.15)
    except subprocess.TimeoutExpired:
        return {"executed": True, "pid": proc.pid, "command": cmd}

    if proc.returncode == 0:
        return {"executed": True, "pid": proc.pid, "returncode": 0, "command": cmd}
    return {
        "executed": False,
        "returncode": proc.returncode,
        "command": cmd,
        "error": f"Exited immediately with code {proc.returncode}",
    }


@dataclass
class ToolDefinition:
    """OpenAI-compatible tool specification plus risk level and handler."""

    name: str
    description: str
    risk_level: RiskLevel
    parameters: Dict[str, Any]
    handler: Callable[[Dict[str, Any], bool], Dict[str, Any]]

    def to_openai_schema(self) -> Dict[str, Any]:
        return {
            "type": "function",
            "function": {
                "name": self.name,
                "description": self.description,
                "parameters": self.parameters,
            },
        }


def _run_command(cmd: List[str], dry_run: bool, timeout: int = 10) -> Dict[str, Any]:
    if dry_run or shutil.which(cmd[0]) is None:
        return {"executed": False, "dry_run": True, "command": cmd}
    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=False)
    return {
        "executed": proc.returncode == 0,
        "returncode": proc.returncode,
        "stdout": proc.stdout.strip(),
        "stderr": proc.stderr.strip(),
    }


def _is_cutefish_session(dry_run: bool) -> bool:
    desktop = os.environ.get("XDG_CURRENT_DESKTOP", "").strip().lower()
    if "cutefish" in desktop:
        return True
    if not dry_run and (Path.home() / ".config/cutefish/services.conf").exists():
        return True
    if not dry_run and shutil.which("busctl") is not None:
        probe = _run_command(["busctl", "--user", "status", "org.cutefish.Services"], dry_run=False, timeout=3)
        return bool(probe.get("executed"))
    return False


def _handle_set_dark_mode(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    enabled = bool(args.get("enabled", True))
    bool_str = "true" if enabled else "false"
    if _is_cutefish_session(dry_run):
        theme = "CutefishDark" if enabled else "CutefishLight"
        icon_theme = "Cutefish"
        cmd = [
            "busctl",
            "--user",
            "call",
            "org.cutefish.Services",
            "/org/cutefish/Services/Appearance",
            "org.cutefish.Services.Appearance",
            "setDarkMode",
            "b",
            bool_str,
        ]
        result = _run_command(cmd, dry_run=dry_run)
        if not dry_run and not result.get("executed"):
            # Fallback to gdbus or qdbus6 if busctl is unavailable
            if shutil.which("gdbus") is not None:
                result = _run_command(
                    [
                        "gdbus",
                        "call",
                        "--session",
                        "--dest",
                        "org.cutefish.Services",
                        "--object-path",
                        "/org/cutefish/Services/Appearance",
                        "--method",
                        "org.cutefish.Services.Appearance.setDarkMode",
                        bool_str,
                    ],
                    dry_run=False,
                )
            elif shutil.which("qdbus6") is not None:
                result = _run_command(
                    [
                        "qdbus6",
                        "org.cutefish.Services",
                        "/org/cutefish/Services/Appearance",
                        "org.cutefish.Services.Appearance.setDarkMode",
                        bool_str,
                    ],
                    dry_run=False,
                )
        return {
            "dark_mode": enabled,
            "theme": theme,
            "icon_theme": icon_theme,
            **result,
        }

    theme = "BreezeDark" if enabled else "BreezeLight"
    desktop_theme = "breeze-dark" if enabled else "breeze-light"
    icon_theme = "Papirus-Dark" if enabled else "Papirus-Light"
    result = _run_command(["plasma-apply-colorscheme", theme], dry_run=dry_run)
    if result.get("executed"):
        if shutil.which("plasma-apply-desktoptheme") is not None:
            _run_command(["plasma-apply-desktoptheme", desktop_theme], dry_run=dry_run)
        _run_command(
            ["kwriteconfig5", "--file", "kdeglobals", "--group", "Icons", "--key", "Theme", icon_theme],
            dry_run=dry_run,
        )
    return {
        "dark_mode": enabled,
        "theme": theme,
        "desktop_theme": desktop_theme,
        "icon_theme": icon_theme,
        **result,
    }


def set_accent_color(accent_index: int, dry_run: bool = False) -> Dict[str, Any]:
    """Set Cutefish 1.0 appearance accent color index (0-6) via D-Bus."""
    idx = max(0, min(6, int(accent_index)))
    if _is_cutefish_session(dry_run):
        cmd = [
            "busctl",
            "--user",
            "call",
            "org.cutefish.Services",
            "/org/cutefish/Services/Appearance",
            "org.cutefish.Services.Appearance",
            "setAccentColor",
            "i",
            str(idx),
        ]
        result = _run_command(cmd, dry_run=dry_run)
        if not dry_run and not result.get("executed") and shutil.which("gdbus") is not None:
            result = _run_command(
                [
                    "gdbus",
                    "call",
                    "--session",
                    "--dest",
                    "org.cutefish.Services",
                    "--object-path",
                    "/org/cutefish/Services/Appearance",
                    "--method",
                    "org.cutefish.Services.Appearance.setAccentColor",
                    str(idx),
                ],
                dry_run=False,
            )
        return {"accent_index": idx, **result}
    return {"accent_index": idx, "executed": False, "dry_run": dry_run}


def _handle_set_brightness(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    percent = max(5, min(100, int(args.get("percent", 70))))
    if _is_cutefish_session(dry_run):
        result = _run_command(
            [
                "busctl",
                "--user",
                "call",
                "org.cutefish.Services",
                "/org/cutefish/Services/Brightness",
                "org.cutefish.Services.Brightness",
                "setValue",
                "i",
                str(percent),
            ],
            dry_run=dry_run,
        )
        if dry_run or result.get("executed"):
            return {"brightness_percent": percent, **result}
    result = _run_command(["brightnessctl", "set", f"{percent}%"], dry_run=dry_run)
    return {"brightness_percent": percent, **result}


def _handle_open_app(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    app_name = str(args.get("app_name", "")).strip()
    if not app_name:
        return {"ok": False, "executed": False, "error": "app_name is required"}
    app = _resolve_app(app_name)
    if app is None:
        return {
            "app_name": app_name,
            "executed": False,
            "error": f"Could not find an installed application matching '{app_name}'.",
        }
    result = _launch_detached(app.exec_cmd, dry_run=dry_run)
    return {
        "app_name": app_name,
        "resolved_name": app.name,
        "desktop_id": app.desktop_id,
        **result,
    }


def _close_cutefish_filemanager(dry_run: bool) -> Dict[str, Any]:
    """Close windowed Cutefish File Manager instances without killing `--desktop`/`--daemon`."""
    pattern = r"(^|/)cutefish-filemanager( |$)"
    if dry_run or shutil.which("pgrep") is None:
        return {"executed": False, "dry_run": True, "command": ["pgrep", "-a", "-f", pattern]}
    proc = subprocess.run(
        ["pgrep", "-a", "-f", pattern],
        capture_output=True,
        text=True,
        timeout=5,
        check=False,
    )
    closed_pids: List[int] = []
    for line in proc.stdout.splitlines():
        if "--desktop" in line or "--daemon" in line:
            continue
        parts = line.strip().split(None, 1)
        if not parts:
            continue
        try:
            pid = int(parts[0])
        except ValueError:
            continue
        if pid == os.getpid():
            continue
        try:
            os.kill(pid, signal.SIGTERM)
            closed_pids.append(pid)
        except OSError:
            pass
    if not closed_pids:
        return {
            "executed": False,
            "returncode": 1,
            "error": "Cutefish File Manager is not currently running.",
        }
    return {"executed": True, "returncode": 0, "pids": closed_pids}


def _handle_close_app(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    app_name = str(args.get("app_name", "")).strip()
    if not app_name:
        return {"ok": False, "executed": False, "error": "app_name is required"}
    app = _resolve_app(app_name)
    if app is None:
        return {
            "app_name": app_name,
            "executed": False,
            "error": f"Could not find an application matching '{app_name}'.",
        }
    if app.binary == "cutefish-filemanager":
        result = _close_cutefish_filemanager(dry_run=dry_run)
        return {
            "app_name": app_name,
            "resolved_name": app.name,
            "desktop_id": app.desktop_id,
            **result,
        }
    if app.binary in {"qmlscene", "qml6", "qml", "odyssey-qml", "odyssey-qml.sh"} and len(app.exec_cmd) >= 2:
        script = app.exec_cmd[-1]
        pattern = f"[q]ml.*{re.escape(script)}"
        cmd = ["pkill", "-TERM", "-f", pattern]
    elif app.binary.lower() in _PROTECTED_BINARIES:
        return {
            "app_name": app_name,
            "resolved_name": app.name,
            "executed": False,
            "error": f"Refusing to close protected system process '{app.binary}'.",
        }
    elif len(app.binary) > 15:
        # Linux pkill -x matches 15-char kernel comm names; match full binary token via -f instead.
        cmd = ["pkill", "-TERM", "-f", f"(^|/){re.escape(app.binary)}( |$)"]
    else:
        cmd = ["pkill", "-TERM", "-x", app.binary]

    result = _run_command(cmd, dry_run=dry_run)
    if not dry_run and result.get("returncode") == 1:
        return {
            "app_name": app_name,
            "resolved_name": app.name,
            "desktop_id": app.desktop_id,
            **result,
            "executed": False,
            "error": f"{app.name} is not currently running.",
        }
    return {
        "app_name": app_name,
        "resolved_name": app.name,
        "desktop_id": app.desktop_id,
        **result,
    }


def _handle_search_files(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    query = str(args.get("query", "")).strip()
    search_root = Path(args.get("directory") or Path.home()).expanduser()
    if not query:
        return {"matches": [], "error": "query is required"}
    if dry_run or not search_root.exists():
        return {"query": query, "directory": str(search_root), "matches": [], "dry_run": dry_run}
    matches: List[str] = []
    lowered = query.lower()
    for path in search_root.rglob("*"):
        if lowered in path.name.lower():
            matches.append(str(path))
            if len(matches) >= 20:
                break
    return {"query": query, "directory": str(search_root), "matches": matches}


def _handle_set_timer(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    minutes = max(1, min(1440, int(args.get("minutes", 5))))
    label = str(args.get("label", "Odyssey Timer")).strip() or "Odyssey Timer"
    seconds = minutes * 60
    cmd = ["systemd-run", "--user", f"--on-active={seconds}s", "notify-send", "Odyssey Timer", label]
    result = _run_command(cmd, dry_run=dry_run)
    return {"minutes": minutes, "label": label, **result}


def _handle_rewrite_text(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    text = str(args.get("text", ""))
    style = str(args.get("style", "clear"))
    return {"style": style, "original_length": len(text), "dry_run": dry_run}


def _handle_toggle_wifi(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    enabled = bool(args.get("enabled", True))
    state_arg = "on" if enabled else "off"
    result = _run_command(["nmcli", "radio", "wifi", state_arg], dry_run=dry_run)
    return {"wifi_enabled": enabled, **result}


def _handle_get_recent_files(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    limit = max(1, min(30, int(args.get("limit", 10))))
    xbel_path = Path.home() / ".local/share/recently-used.xbel"
    if not dry_run and xbel_path.exists():
        try:
            tree = ET.parse(str(xbel_path))
            files = [
                elem.attrib.get("href", "")
                for elem in tree.getroot().findall(".//bookmark")
                if elem.attrib.get("href")
            ]
            return {"files": files[-limit:][::-1], "source": str(xbel_path)}
        except ET.ParseError:
            pass

    home = Path.home()
    if dry_run or not home.exists():
        return {"files": [], "dry_run": dry_run}
    candidates = [p for p in home.iterdir() if p.is_file() and not p.name.startswith(".")]
    candidates.sort(key=lambda p: p.stat().st_mtime, reverse=True)
    return {"files": [str(p) for p in candidates[:limit]], "source": str(home)}


def _handle_list_apps(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    query = str(args.get("query", "")).strip().lower()
    apps: List[Dict[str, str]] = []
    if not dry_run:
        for app in _discover_desktop_apps():
            if not _is_visible_app(app):
                continue
            searchable = " ".join([app.desktop_id, app.name, app.generic_name, " ".join(app.keywords)]).lower()
            if query and query not in searchable:
                continue
            apps.append({"id": app.desktop_id, "name": app.name, "generic_name": app.generic_name})
            if len(apps) >= 25:
                break
    return {"query": query, "apps": apps, "dry_run": dry_run}


_PACKAGE_NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9.+:_-]{0,127}$")

_ICON_SEARCH_DIRS = (
    Path("/usr/share/icons/hicolor/scalable/apps"),
    Path("/usr/share/icons/hicolor/128x128/apps"),
    Path("/usr/share/icons/hicolor/64x64/apps"),
    Path("/usr/share/icons/hicolor/48x48/apps"),
    Path("/usr/share/pixmaps"),
    Path("/var/lib/flatpak/exports/share/icons/hicolor/scalable/apps"),
    Path("/var/lib/flatpak/exports/share/icons/hicolor/128x128/apps"),
    Path("/var/lib/flatpak/exports/share/icons/hicolor/64x64/apps"),
    Path.home() / ".local/share/flatpak/exports/share/icons/hicolor/scalable/apps",
    Path.home() / ".local/share/flatpak/exports/share/icons/hicolor/128x128/apps",
)


def resolve_package_icon(package_name: str, app_name: str = "") -> str:
    """Resolve an icon path as a file:// URL from standard Linux/Flatpak icon directories."""
    candidates: List[str] = []
    for raw in (package_name, app_name):
        cleaned = (raw or "").strip()
        if not cleaned:
            continue
        candidates.append(cleaned)
        lowered = cleaned.lower()
        if lowered not in candidates:
            candidates.append(lowered)
        short = lowered.split(".")[-1]
        if short and short not in candidates:
            candidates.append(short)
        hyphen = lowered.replace(" ", "-")
        if hyphen and hyphen not in candidates:
            candidates.append(hyphen)

    for icon_dir in _ICON_SEARCH_DIRS:
        if not icon_dir.exists():
            continue
        for stem in candidates:
            for ext in (".svg", ".png", ".xpm"):
                candidate = icon_dir / f"{stem}{ext}"
                if candidate.is_file():
                    return candidate.as_uri()
    return ""


def _parse_desktop_kv(desktop_file: Path) -> Dict[str, str]:
    values: Dict[str, str] = {}
    try:
        for line in desktop_file.read_text(encoding="utf-8", errors="replace").splitlines():
            line = line.strip()
            if not line or line.startswith("#") or line.startswith("[") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            values.setdefault(k.strip(), v.strip())
    except OSError:
        pass
    return values


def _list_installed_appimages() -> List[Dict[str, str]]:
    """Discover AppImages installed into the desktop app drawer."""
    home = Path.home().resolve()
    desktop_dir = home / ".local/share/applications"
    icons_dir = home / ".local/share/icons/hicolor/scalable/apps"
    items: List[Dict[str, str]] = []
    if not desktop_dir.is_dir():
        return items

    for desktop_file in sorted(desktop_dir.glob("odyssey-appimage-*.desktop")):
        kv = _parse_desktop_kv(desktop_file)
        name = kv.get("Name") or desktop_file.stem.replace("odyssey-appimage-", "").replace("-", " ").title()
        raw_exec = kv.get("Exec", "").strip()
        if raw_exec.startswith('"') and raw_exec.endswith('"') and len(raw_exec) >= 2:
            raw_exec = raw_exec[1:-1]
        icon_val = kv.get("Icon", "").strip()
        icon_url = ""
        if icon_val:
            if icon_dir_hit := next(
                (p for ext in (".svg", ".png", ".xpm") if (p := icons_dir / f"{icon_val}{ext}").is_file()),
                None,
            ):
                icon_url = icon_dir_hit.as_uri()
            else:
                icon_url = resolve_package_icon(icon_val, name)
        items.append(
            {
                "name": name,
                "package_name": desktop_file.stem,
                "source": "appimage",
                "installed_path": raw_exec,
                "desktop_file": str(desktop_file),
                "icon": icon_url,
            }
        )
    return items


def list_installed_packages(dry_run: bool = False) -> Dict[str, Any]:
    """List installed Debian APT packages, Flatpak application IDs, and AppImages."""
    if dry_run:
        return {"apt": [], "flatpak": [], "appimage": _list_installed_appimages(), "dry_run": True}

    apt_pkgs: List[str] = []
    if shutil.which("dpkg-query") is not None:
        proc = _run_command(["dpkg-query", "-W", "-f=${Package}\n"], dry_run=False, timeout=15)
        if proc.get("executed") and proc.get("stdout"):
            apt_pkgs = [line.strip() for line in str(proc["stdout"]).splitlines() if line.strip()]

    flatpak_apps: List[str] = []
    if shutil.which("flatpak") is not None:
        proc = _run_command(["flatpak", "list", "--app", "--columns=application"], dry_run=False, timeout=10)
        if proc.get("executed") and proc.get("stdout"):
            flatpak_apps = [
                line.strip()
                for line in str(proc["stdout"]).splitlines()
                if line.strip() and line.strip().lower() != "application id"
            ]

    return {"apt": apt_pkgs, "flatpak": flatpak_apps, "appimage": _list_installed_appimages(), "dry_run": False}


def capture_screen(dry_run: bool = False) -> Dict[str, Any]:
    """Capture a temporary desktop screenshot via Cutefish Screenshot and optional OCR."""
    if dry_run:
        return {
            "ok": True,
            "dry_run": True,
            "image_base64": "",
            "ocr_text": "[dry-run screen capture]",
            "method": "dry_run",
        }

    tmp_fd, tmp_name = tempfile.mkstemp(prefix="odyssey-screen-", suffix=".png")
    os.close(tmp_fd)
    tmp_path = Path(tmp_name)
    try:
        method = ""
        captured = False
        if shutil.which("cutefish-screenshot") is not None:
            proc = _run_command(["cutefish-screenshot", str(tmp_path)], dry_run=False, timeout=15)
            captured = bool(proc.get("executed")) and tmp_path.exists() and tmp_path.stat().st_size > 0
            method = "cutefish-screenshot"

        if not captured and shutil.which("gdbus") is not None:
            proc = _run_command(
                [
                    "gdbus",
                    "call",
                    "--session",
                    "--dest",
                    "org.cutefish.Screenshot",
                    "--object-path",
                    "/Screenshot",
                    "--method",
                    "org.cutefish.Screenshot.captureOutput",
                    str(tmp_path),
                ],
                dry_run=False,
                timeout=15,
            )
            captured = bool(proc.get("executed")) and tmp_path.exists() and tmp_path.stat().st_size > 0
            method = "org.cutefish.Screenshot"

        if not captured:
            return {
                "ok": False,
                "dry_run": False,
                "image_base64": "",
                "ocr_text": "",
                "error": "Screen capture failed (cutefish-screenshot unavailable or denied).",
            }

        raw_bytes = tmp_path.read_bytes()
        b64 = base64.b64encode(raw_bytes).decode("ascii")
        ocr_text = ""
        if shutil.which("tesseract") is not None:
            ocr_proc = _run_command(["tesseract", str(tmp_path), "stdout", "--psm", "6"], dry_run=False, timeout=15)
            if ocr_proc.get("executed"):
                ocr_text = str(ocr_proc.get("stdout") or "").strip()

        return {
            "ok": True,
            "dry_run": False,
            "image_base64": b64,
            "ocr_text": ocr_text,
            "method": method,
        }
    finally:
        try:
            tmp_path.unlink(missing_ok=True)
        except OSError:
            pass


def search_packages(
    query: str,
    source: str = "all",
    limit: int = 25,
    dry_run: bool = False,
) -> Dict[str, Any]:
    """Search Ubuntu APT and/or Flathub repositories cleanly via stdlib subprocess."""
    cleaned = query.strip()
    norm_source = source.strip().lower() if source else "all"
    if norm_source not in {"all", "apt", "flatpak"}:
        norm_source = "all"
    if not cleaned:
        return {"query": "", "source": norm_source, "packages": [], "dry_run": dry_run}
    if dry_run:
        return {"query": cleaned, "source": norm_source, "packages": [], "dry_run": True}

    packages: List[Dict[str, str]] = []
    if norm_source in {"all", "apt"} and shutil.which("apt-cache") is not None:
        proc = _run_command(["apt-cache", "search", "--", cleaned], dry_run=False, timeout=10)
        if proc.get("executed") and proc.get("stdout"):
            for line in str(proc["stdout"]).splitlines():
                if " - " not in line:
                    continue
                pkg_name, summary = line.split(" - ", 1)
                packages.append(
                    {
                        "name": pkg_name.strip(),
                        "package_name": pkg_name.strip(),
                        "source": "apt",
                        "summary": summary.strip(),
                        "icon": resolve_package_icon(pkg_name.strip(), pkg_name.strip()),
                    }
                )
                if len(packages) >= limit:
                    break

    if len(packages) < limit and norm_source in {"all", "flatpak"} and shutil.which("flatpak") is not None:
        proc = _run_command(
            ["flatpak", "search", "--columns=name,application,description", cleaned],
            dry_run=False,
            timeout=12,
        )
        if proc.get("executed") and proc.get("stdout"):
            for line in str(proc["stdout"]).splitlines():
                parts = line.split("\t")
                if len(parts) < 2:
                    continue
                display_name = parts[0].strip()
                app_id = parts[1].strip()
                desc = parts[2].strip() if len(parts) > 2 else ""
                if not app_id or app_id.lower() == "application id":
                    continue
                packages.append(
                    {
                        "name": display_name or app_id,
                        "package_name": app_id,
                        "source": "flatpak",
                        "summary": desc,
                        "icon": resolve_package_icon(app_id, display_name),
                    }
                )
                if len(packages) >= limit:
                    break

    return {"query": cleaned, "source": norm_source, "packages": packages[:limit], "dry_run": False}


_SITE_SHORTCUTS: Dict[str, str] = {
    "youtube": "https://www.youtube.com",
    "yt": "https://www.youtube.com",
    "google": "https://www.google.com",
    "github": "https://github.com",
    "gmail": "https://mail.google.com",
    "reddit": "https://www.reddit.com",
    "wikipedia": "https://www.wikipedia.org",
    "spotify": "https://open.spotify.com",
    "netflix": "https://www.netflix.com",
    "x": "https://x.com",
    "twitter": "https://x.com",
    "chatgpt": "https://chatgpt.com",
    "gemini": "https://gemini.google.com",
    "claude": "https://claude.ai",
    "twitch": "https://www.twitch.tv",
    "duckduckgo": "https://duckduckgo.com",
}


def normalize_target_url(raw: str) -> Optional[str]:
    """Normalize a website name or domain into a safe http/https URL."""
    cleaned = raw.strip().strip("\"'")
    if not cleaned:
        return None

    lowered = cleaned.lower()
    if lowered in _SITE_SHORTCUTS:
        return _SITE_SHORTCUTS[lowered]

    if "://" in cleaned:
        parsed = urlparse(cleaned)
        if parsed.scheme.lower() in {"http", "https"} and parsed.netloc:
            return cleaned
        return None

    # Reject dangerous inline schemes like javascript:alert(1) or file:/etc/passwd
    if re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:", cleaned):
        return None

    if " " not in cleaned and "." in cleaned:
        candidate = f"https://{cleaned}"
        parsed = urlparse(candidate)
        if parsed.netloc:
            return candidate
    return None


def _handle_open_url(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    raw_url = str(args.get("url", "")).strip()
    target = normalize_target_url(raw_url)
    if target is None:
        return {
            "url": raw_url,
            "executed": False,
            "error": f"Invalid or unsupported URL '{raw_url}'.",
        }

    browser_bin = next(
        (cand for cand in ("chromium", "chromium-browser", "google-chrome", "firefox-esr", "firefox", "xdg-open") if shutil.which(cand) is not None),
        "chromium",
    )
    if dry_run:
        return {
            "url": target,
            "browser": browser_bin,
            "executed": False,
            "dry_run": True,
            "command": [browser_bin, target],
        }
    result = _launch_detached([browser_bin, target], dry_run=False)
    return {"url": target, "browser": browser_bin, **result}


def _handle_read_file_preview(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    raw_path = str(args.get("path", "")).strip()
    if not raw_path:
        return {"executed": False, "error": "path is required"}
    if dry_run:
        return {"path": raw_path, "content": "[dry-run file preview]", "truncated": False, "dry_run": True}

    home = Path.home().resolve()
    expanded = Path(raw_path).expanduser()
    candidate = expanded if expanded.is_absolute() else (home / expanded)
    try:
        resolved = candidate.resolve(strict=True)
    except OSError:
        return {"path": raw_path, "executed": False, "error": f"File not found: '{raw_path}'."}

    if resolved != home and home not in resolved.parents:
        return {"path": raw_path, "executed": False, "error": "Access denied outside home directory."}
    if not resolved.is_file():
        return {"path": str(resolved), "executed": False, "error": "Target is not a regular file."}

    try:
        raw_bytes = resolved.read_bytes()
    except OSError as exc:
        return {"path": str(resolved), "executed": False, "error": str(exc)}

    limit = 8192
    truncated = len(raw_bytes) > limit
    snippet = raw_bytes[:limit].decode("utf-8", errors="replace")
    return {
        "path": str(resolved),
        "content": snippet,
        "truncated": truncated,
        "executed": True,
    }


def _handle_install_package(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    pkg = str(args.get("package_name", "")).strip()
    source = str(args.get("source", "")).strip().lower()
    if not pkg or not _PACKAGE_NAME_RE.fullmatch(pkg):
        return {
            "package_name": pkg,
            "source": source,
            "executed": False,
            "error": f"Invalid package name '{pkg}'.",
        }
    if source not in {"apt", "flatpak"}:
        return {
            "package_name": pkg,
            "source": source,
            "executed": False,
            "error": f"Unsupported package source '{source}'.",
        }
    if dry_run:
        return {
            "package_name": pkg,
            "source": source,
            "queued": True,
            "dry_run": True,
        }

    if source == "flatpak":
        # Install into user scope so non-root desktop sessions never hit Polkit auth failures.
        _run_command(
            [
                "flatpak",
                "remote-add",
                "--user",
                "--if-not-exists",
                "flathub",
                "https://dl.flathub.org/repo/flathub.flatpakrepo",
            ],
            dry_run=False,
            timeout=30,
        )
        cmd = ["flatpak", "install", "--user", "-y", "--noninteractive", "flathub", pkg]
        result = _run_command(cmd, dry_run=False, timeout=600)
        return {"package_name": pkg, "source": source, **result}

    if shutil.which("sudo") is not None:
        _run_command(["sudo", "-n", "apt-get", "update", "-qq"], dry_run=False, timeout=60)
        cmd = ["sudo", "-n", "env", "DEBIAN_FRONTEND=noninteractive", "apt-get", "install", "-y", pkg]
    else:
        cmd = ["pkexec", "env", "DEBIAN_FRONTEND=noninteractive", "apt-get", "install", "-y", pkg]

    result = _run_command(cmd, dry_run=False, timeout=300)
    return {"package_name": pkg, "source": source, **result}


_PROTECTED_SYSTEM_PREFIXES = (
    "cutefish-",
    "odyssey-",
    "systemd",
    "linux-",
    "libc",
    "python3",
    "qt6-",
    "qml",
    "openssh-",
    "dbus",
    "apt",
    "dpkg",
)
_PROTECTED_SYSTEM_EXACT = {"bash", "sudo", "network-manager", "cutefish", "systemd", "dbus", "apt", "dpkg"}


def _is_protected_system_package(pkg: str) -> bool:
    lowered = pkg.strip().lower()
    if lowered in _PROTECTED_SYSTEM_EXACT:
        return True
    return any(lowered.startswith(prefix) for prefix in _PROTECTED_SYSTEM_PREFIXES)


def _sync_sys_applications(desktop_dir: Path | None = None) -> None:
    if desktop_dir is not None and shutil.which("update-desktop-database") is not None:
        _run_command(["update-desktop-database", str(desktop_dir)], dry_run=False, timeout=10)
    sys_apps = Path("/Applications")
    if sys_apps.is_dir() and os.access(sys_apps, os.W_OK | os.X_OK):
        for sync_script in (
            Path("/mnt/odyssey/desktop/scripts/sync-applications-folder.py"),
            Path("/usr/share/odyssey/sync-applications-folder.py"),
        ):
            if sync_script.is_file():
                _run_command(["python3", str(sync_script), str(sys_apps)], dry_run=False, timeout=10)
                break


def _uninstall_appimage(pkg: str, dry_run: bool) -> Dict[str, Any]:
    home = Path.home().resolve()
    desktop_dir = home / ".local/share/applications"
    icons_dir = home / ".local/share/icons/hicolor/scalable/apps"
    query = pkg.strip().lower()
    slug_query = re.sub(r"[^a-z0-9]+", "-", query).strip("-")

    matched: Path | None = None
    kv: Dict[str, str] = {}
    if desktop_dir.is_dir():
        for cand in sorted(desktop_dir.glob("odyssey-appimage-*.desktop")):
            entry_kv = _parse_desktop_kv(cand)
            app_name = entry_kv.get("Name", "").strip().lower()
            stem_slug = cand.stem.replace("odyssey-appimage-", "").lower()
            if (
                cand.stem.lower() == query
                or app_name == query
                or stem_slug == slug_query
            ):
                matched = cand
                kv = entry_kv
                break

    if matched is None:
        return {"package_name": pkg, "source": "appimage", "executed": False, "error": f"Installed AppImage '{pkg}' not found."}

    display_name = kv.get("Name") or pkg
    if dry_run:
        return {"package_name": matched.stem, "name": display_name, "source": "appimage", "executed": False, "dry_run": True}

    raw_exec = kv.get("Exec", "").strip()
    if raw_exec.startswith('"') and raw_exec.endswith('"') and len(raw_exec) >= 2:
        raw_exec = raw_exec[1:-1]

    removed_binary = False
    if raw_exec:
        bin_path = Path(raw_exec)
        try:
            resolved_bin = bin_path.resolve(strict=False)
        except OSError:
            resolved_bin = bin_path
        home_apps = home / "Applications"
        sys_apps = Path("/Applications")
        allowed_app_roots = [home_apps, sys_apps]
        for root in list(allowed_app_roots):
            try:
                allowed_app_roots.append(root.resolve(strict=False))
            except OSError:
                pass
        if any(root in resolved_bin.parents for root in allowed_app_roots) and resolved_bin.is_file():
            resolved_bin.unlink()
            removed_binary = True

    icon_val = kv.get("Icon", "").strip()
    slug = matched.stem.replace("odyssey-appimage-", "")
    if icons_dir.is_dir():
        for pat_base in {icon_val, f"odyssey-appimage-{slug}"} - {""}:
            for icon_file in icons_dir.glob(f"{pat_base}.*"):
                try:
                    if icon_file.is_file():
                        icon_file.unlink()
                except OSError:
                    pass

    try:
        matched.unlink()
    except OSError as exc:
        return {"package_name": matched.stem, "source": "appimage", "executed": False, "error": str(exc)}

    sys_apps = Path("/Applications")
    if sys_apps.is_dir() and os.access(sys_apps, os.W_OK | os.X_OK):
        safe_link = re.sub(r"[/\x00]+", "-", display_name).strip()
        if safe_link:
            link_path = sys_apps / f"{safe_link}.desktop"
            if link_path.is_symlink():
                try:
                    link_path.unlink()
                except OSError:
                    pass

    _sync_sys_applications(desktop_dir)
    return {
        "package_name": matched.stem,
        "name": display_name,
        "source": "appimage",
        "executed": True,
        "removed_binary": removed_binary,
    }


def _handle_uninstall_package(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    pkg = str(args.get("package_name", "")).strip()
    source = str(args.get("source", "")).strip().lower()
    if not pkg:
        return {"executed": False, "error": "package_name is required"}

    # Check if targeting an installed AppImage explicitly or by matching desktop entry
    if source == "appimage" or (not source and pkg.lower().startswith("odyssey-appimage-")):
        return _uninstall_appimage(pkg, dry_run=dry_run)

    if not source:
        res_app = _uninstall_appimage(pkg, dry_run=dry_run)
        if res_app.get("executed") or res_app.get("dry_run"):
            return res_app
        source = "apt"

    if not _PACKAGE_NAME_RE.fullmatch(pkg):
        return {"package_name": pkg, "executed": False, "error": f"Invalid package name '{pkg}'."}

    if _is_protected_system_package(pkg):
        return {
            "package_name": pkg,
            "source": source,
            "executed": False,
            "error": f"Protected system package '{pkg}' cannot be uninstalled.",
        }

    if source not in {"apt", "flatpak"}:
        return {"package_name": pkg, "executed": False, "error": f"Unsupported package source '{source}'."}

    if dry_run:
        return {"package_name": pkg, "source": source, "queued": True, "dry_run": True}

    if source == "flatpak":
        res = _run_command(["flatpak", "uninstall", "--user", "-y", "--noninteractive", pkg], dry_run=False, timeout=180)
        if not res.get("executed"):
            res = _run_command(["flatpak", "uninstall", "-y", "--noninteractive", pkg], dry_run=False, timeout=180)
        if res.get("executed"):
            _sync_sys_applications()
        return {"package_name": pkg, "source": source, **res}

    if shutil.which("sudo") is not None:
        cmd = ["sudo", "-n", "env", "DEBIAN_FRONTEND=noninteractive", "apt-get", "remove", "-y", pkg]
    else:
        cmd = ["pkexec", "env", "DEBIAN_FRONTEND=noninteractive", "apt-get", "remove", "-y", pkg]

    res = _run_command(cmd, dry_run=False, timeout=300)
    if res.get("executed"):
        _sync_sys_applications()
    return {"package_name": pkg, "source": source, **res}


def summarize_tool_results(tool_results: List[Dict[str, Any]]) -> str:
    """Synthesize a concise human-readable reply when the model returns tool calls with empty text."""
    if not tool_results:
        return ""
    parts: List[str] = []
    for item in tool_results:
        tool = str(item.get("tool", "action"))
        status = str(item.get("status", ""))
        output = item.get("output") or {}
        failed_live = output.get("executed") is False and not output.get("dry_run")
        if status == "confirmation_required":
            parts.append(f"Confirmation required before running {tool}.")
        elif status == "blocked":
            parts.append(f"Blocked {tool}: {item.get('reason', 'not allowed')}.")
        elif tool == "set_dark_mode":
            if failed_live:
                parts.append(
                    f"Failed to run {tool}: {output.get('stderr') or output.get('error') or 'command failed'}."
                )
            else:
                mode = "dark" if output.get("dark_mode") else "light"
                parts.append(f"Switched to {mode} mode.")
        elif tool == "set_brightness":
            if failed_live:
                parts.append(
                    f"Failed to run {tool}: {output.get('stderr') or output.get('error') or 'command failed'}."
                )
            else:
                parts.append(f"Set brightness to {output.get('brightness_percent')}%.")
        elif tool == "set_timer":
            if failed_live:
                parts.append(
                    f"Failed to run {tool}: {output.get('stderr') or output.get('error') or 'command failed'}."
                )
            else:
                parts.append(f"Set timer for {output.get('minutes')} minute(s) ({output.get('label')}).")
        elif tool == "open_app":
            if failed_live:
                parts.append(
                    f"Couldn't open {output.get('app_name')}: {output.get('error') or 'launch failed'}."
                )
            else:
                label = output.get("resolved_name") or output.get("app_name")
                parts.append(f"Opened {label}.")
        elif tool == "close_app":
            if failed_live:
                label = output.get("resolved_name") or output.get("app_name")
                parts.append(f"Couldn't close {label}: {output.get('error') or 'not running'}.")
            else:
                label = output.get("resolved_name") or output.get("app_name")
                parts.append(f"Closed {label}.")
        elif tool == "search_files":
            count = len(output.get("matches") or [])
            parts.append(f"Found {count} matching file(s) for '{output.get('query')}'.")
        elif tool == "get_recent_files":
            count = len(output.get("files") or [])
            parts.append(f"Found {count} recent file(s).")
        elif tool == "list_apps":
            count = len(output.get("apps") or [])
            parts.append(f"Found {count} matching app(s).")
        elif tool == "toggle_wifi":
            if failed_live:
                parts.append(
                    f"Failed to run {tool}: {output.get('stderr') or output.get('error') or 'command failed'}."
                )
            else:
                state = "on" if output.get("wifi_enabled") else "off"
                parts.append(f"Turned Wi-Fi {state}.")
        elif tool == "install_package":
            if failed_live:
                parts.append(
                    f"Couldn't install {output.get('package_name')}: "
                    f"{output.get('stderr') or output.get('error') or 'install failed'}."
                )
            else:
                parts.append(f"Installed {output.get('package_name')} ({output.get('source')}).")
        elif tool == "open_url":
            if failed_live:
                parts.append(f"Couldn't open {output.get('url')}: {output.get('error') or 'launch failed'}.")
            else:
                parts.append(f"Opened {output.get('url')} in {output.get('browser', 'browser')}.")
        elif tool == "read_file_preview":
            if failed_live:
                parts.append(f"Couldn't read {output.get('path')}: {output.get('error') or 'read failed'}.")
            else:
                parts.append(f"Read preview of {output.get('path')}.")
        elif tool == "install_appimage":
            if failed_live:
                parts.append(f"Couldn't add AppImage: {output.get('error') or 'install failed'}.")
            else:
                parts.append(f"Added {output.get('name', 'AppImage')} to the app drawer.")
        elif tool == "uninstall_package":
            if failed_live:
                parts.append(f"Couldn't remove {output.get('package_name')}: {output.get('error') or 'uninstall failed'}.")
            else:
                parts.append(f"Uninstalled {output.get('name') or output.get('package_name', 'app')}.")
        else:
            parts.append(f"Completed {tool}.")
    return " ".join(parts)


def _extract_appimage_icon(appimage_path: Path, slug: str) -> str:
    """Best-effort extract an icon from an AppImage into ~/.local/share/icons."""
    extract_root = Path(tempfile.mkdtemp(prefix="odyssey-appimage-"))
    try:
        subprocess.run(
            [str(appimage_path), "--appimage-extract"],
            cwd=str(extract_root),
            capture_output=True,
            text=True,
            timeout=15,
            check=False,
        )
        squash = extract_root / "squashfs-root"
        if not squash.is_dir():
            return "application-x-executable"

        candidates: List[Path] = []
        dir_icon = squash / ".DirIcon"
        if dir_icon.is_file():
            candidates.append(dir_icon)
        for pattern in ("*.svg", "*.png", "usr/share/icons/**/apps/*.svg", "usr/share/icons/**/apps/*.png"):
            candidates.extend(p for p in squash.glob(pattern) if p.is_file())

        chosen = next((p for p in candidates if p.is_file()), None)
        if chosen is None:
            return "application-x-executable"

        ext = chosen.suffix.lower() if chosen.suffix.lower() in {".svg", ".png"} else ".png"
        icons_dir = Path.home() / ".local/share/icons/hicolor/scalable/apps"
        icons_dir.mkdir(parents=True, exist_ok=True)
        icon_name = f"odyssey-appimage-{slug}"
        shutil.copy2(chosen.resolve(), icons_dir / f"{icon_name}{ext}")
        return icon_name
    except (OSError, subprocess.SubprocessError):
        return "application-x-executable"
    finally:
        shutil.rmtree(extract_root, ignore_errors=True)


def _is_allowed_appimage_path(path: Path) -> bool:
    """Allow AppImage files inside $HOME, /Applications, /tmp, or removable media."""
    home = Path.home().resolve()
    allowed_roots = [home, Path("/Applications"), Path("/tmp"), Path("/media"), Path("/run/media")]
    resolved_roots: list[Path] = []
    for root in allowed_roots:
        resolved_roots.append(root)
        try:
            resolved_roots.append(root.resolve(strict=False))
        except OSError:
            pass

    candidates = [path]
    try:
        candidates.append(path.resolve(strict=False))
    except OSError:
        pass

    for cand in candidates:
        for root in resolved_roots:
            if cand == root or root in cand.parents:
                return True
    return False


def _resolve_appimage_path(raw_path: str, custom_name: str = "") -> tuple[Path | None, str | None]:
    """Locate an existing .AppImage across allowed folders, handling LLM placeholders."""
    home = Path.home().resolve()
    expanded = Path(raw_path).expanduser()

    if expanded.is_absolute():
        if not _is_allowed_appimage_path(expanded):
            return None, "Access denied outside allowed directories."
        direct_candidates = [expanded]
    else:
        direct_candidates = [
            home / "Downloads" / expanded,
            home / expanded,
            Path("/Applications") / expanded,
            home / "Desktop" / expanded,
            home / "Applications" / expanded,
        ]

    for cand in direct_candidates:
        try:
            if cand.exists():
                resolved = cand.resolve(strict=True)
                if not _is_allowed_appimage_path(resolved):
                    return None, "Access denied outside allowed directories."
                if resolved.is_file():
                    return resolved, None
                return None, f"Target is not a regular file: '{resolved}'."
        except OSError:
            continue

    # Model sometimes invents placeholder paths like applications/appname.AppImage;
    # scan standard AppImage locations before failing.
    search_dirs = [Path("/Applications"), home / "Downloads", home / "Desktop", home / "Applications"]
    discovered: list[Path] = []
    seen: set[Path] = set()
    for folder in search_dirs:
        if not folder.is_dir():
            continue
        for item in sorted(folder.iterdir()):
            try:
                if item.is_file() and item.name.lower().endswith(".appimage"):
                    res = item.resolve(strict=True)
                    if res not in seen and _is_allowed_appimage_path(res):
                        seen.add(res)
                        discovered.append(res)
            except OSError:
                continue

    if not discovered:
        return None, f"AppImage not found: '{raw_path}'."

    hints = [h for h in (custom_name.strip().lower(), Path(raw_path).stem.lower()) if h and h not in {"app", "appname", "appimage", "appimagefile", "your-appimage-file"}]
    for hint in hints:
        matched = [p for p in discovered if hint in p.stem.lower()]
        if len(matched) == 1:
            return matched[0], None

    if len(discovered) == 1:
        return discovered[0], None

    available = ", ".join(str(p) for p in discovered[:8])
    return None, f"AppImage not found: '{raw_path}'. Available AppImages: {available}"


def _clean_appimage_display_name(dest: Path, custom_name: str) -> str:
    if custom_name:
        return custom_name
    stem = re.sub(
        r"[-_ ]+(?:v?\d+(?:\.\d+)+|aarch64|arm64|x86_64|amd64|linux).*$",
        "",
        dest.stem,
        flags=re.IGNORECASE,
    )
    cleaned = re.sub(r"[-_]+", " ", stem or dest.stem).strip()
    return cleaned or dest.stem


def _handle_install_appimage(args: Dict[str, Any], dry_run: bool) -> Dict[str, Any]:
    raw_path = str(args.get("path", "")).strip()
    custom_name = str(args.get("name", "")).strip()
    if not raw_path:
        return {"executed": False, "error": "path is required"}

    if not raw_path.lower().endswith(".appimage"):
        return {"path": raw_path, "executed": False, "error": "Target file must end with .AppImage."}

    expanded = Path(raw_path).expanduser()
    if expanded.is_absolute() and not _is_allowed_appimage_path(expanded):
        return {"path": raw_path, "executed": False, "error": "Access denied outside allowed directories."}

    if dry_run:
        stem = Path(raw_path).stem
        return {
            "path": raw_path,
            "name": custom_name or stem,
            "queued": True,
            "dry_run": True,
        }

    resolved, err = _resolve_appimage_path(raw_path, custom_name=custom_name)
    if err or resolved is None:
        return {"path": raw_path, "executed": False, "error": err or f"AppImage not found: '{raw_path}'."}

    home = Path.home().resolve()
    apps_dir = home / "Applications"
    apps_dir.mkdir(parents=True, exist_ok=True)
    dest = apps_dir / resolved.name
    if resolved != dest.resolve(strict=False):
        try:
            shutil.move(str(resolved), str(dest))
        except OSError:
            shutil.copy2(str(resolved), str(dest))
    dest.chmod(0o755)

    display_name = _clean_appimage_display_name(dest, custom_name)
    slug = re.sub(r"[^a-z0-9]+", "-", display_name.lower()).strip("-") or "app"
    icon_name = _extract_appimage_icon(dest, slug=slug)

    desktop_dir = home / ".local/share/applications"
    desktop_dir.mkdir(parents=True, exist_ok=True)
    desktop_file = desktop_dir / f"odyssey-appimage-{slug}.desktop"
    desktop_file.write_text(
        f"[Desktop Entry]\n"
        f"Type=Application\n"
        f"Name={display_name}\n"
        f"Exec=\"{dest}\"\n"
        f"Icon={icon_name}\n"
        f"Categories=Utility;\n"
        f"StartupNotify=false\n",
        encoding="utf-8",
    )
    desktop_file.chmod(0o644)

    sys_apps = Path("/Applications")
    if sys_apps.is_dir() and os.access(sys_apps, os.W_OK | os.X_OK):
        safe_link = re.sub(r"[/\x00]+", "-", display_name).strip() or slug
        link_path = sys_apps / f"{safe_link}.desktop"
        try:
            if link_path.is_symlink():
                link_path.unlink()
            if not link_path.exists():
                link_path.symlink_to(desktop_file)
        except OSError:
            pass
    _sync_sys_applications(desktop_dir)

    return {
        "executed": True,
        "name": display_name,
        "installed_path": str(dest),
        "desktop_file": str(desktop_file),
        "icon": icon_name,
    }


def run_appimage_once(raw_path: str, dry_run: bool = False) -> Dict[str, Any]:
    """Validate an .AppImage inside allowed dirs, make it executable, and launch it detached once."""
    cleaned = (raw_path or "").strip()
    if not cleaned:
        return {"executed": False, "error": "path is required"}
    if not cleaned.lower().endswith(".appimage"):
        return {"path": cleaned, "executed": False, "error": "Target file must end with .AppImage."}

    expanded = Path(cleaned).expanduser()
    if expanded.is_absolute() and not _is_allowed_appimage_path(expanded):
        return {"path": cleaned, "executed": False, "error": "Access denied outside allowed directories."}

    if dry_run:
        return {"path": cleaned, "executed": False, "dry_run": True, "command": [str(expanded)]}

    resolved, err = _resolve_appimage_path(cleaned)
    if err or resolved is None:
        return {"path": cleaned, "executed": False, "error": err or f"AppImage not found: '{cleaned}'."}

    resolved.chmod(0o755)
    result = _launch_detached([str(resolved)], dry_run=False)
    return {"path": str(resolved), **result}


class ToolRegistry:
    """Registry of whitelisted tools exposed to the agent daemon."""

    def __init__(self, tools: List[ToolDefinition]) -> None:
        self._tools: Dict[str, ToolDefinition] = {tool.name: tool for tool in tools}

    def get(self, name: str) -> ToolDefinition | None:
        return self._tools.get(name)

    def risk_map(self) -> Dict[str, RiskLevel]:
        return {name: tool.risk_level for name, tool in self._tools.items()}

    def openai_schemas(self) -> List[Dict[str, Any]]:
        return [tool.to_openai_schema() for tool in self._tools.values()]

    def list_metadata(self) -> List[Dict[str, Any]]:
        return [
            {
                "name": tool.name,
                "description": tool.description,
                "risk_level": tool.risk_level.value,
                "parameters": tool.parameters,
            }
            for tool in self._tools.values()
        ]

    def execute(self, name: str, arguments: Dict[str, Any], dry_run: bool = False) -> Dict[str, Any]:
        tool = self._tools.get(name)
        if tool is None:
            raise KeyError(f"Unknown tool: {name}")
        return tool.handler(arguments, dry_run)


def build_default_registry() -> ToolRegistry:
    """Create the default MVP tool registry for Odyssey OS."""
    return ToolRegistry(
        [
            ToolDefinition(
                name="set_dark_mode",
                description="Switch desktop between dark mode and light mode.",
                risk_level=RiskLevel.SAFE_WRITE,
                parameters={
                    "type": "object",
                    "properties": {
                        "enabled": {
                            "type": "boolean",
                            "description": "Use true to switch to dark mode, or false to switch back to light mode.",
                        }
                    },
                    "required": ["enabled"],
                    "additionalProperties": False,
                },
                handler=_handle_set_dark_mode,
            ),
            ToolDefinition(
                name="set_brightness",
                description="Set display brightness percentage (5 to 100).",
                risk_level=RiskLevel.SAFE_WRITE,
                parameters={
                    "type": "object",
                    "properties": {
                        "percent": {"type": "integer", "minimum": 5, "maximum": 100}
                    },
                    "required": ["percent"],
                    "additionalProperties": False,
                },
                handler=_handle_set_brightness,
            ),
            ToolDefinition(
                name="open_app",
                description=(
                    "Launch an installed desktop application by name, generic name "
                    "(e.g. 'file manager', 'terminal', 'settings'), or .desktop ID."
                ),
                risk_level=RiskLevel.SAFE_WRITE,
                parameters={
                    "type": "object",
                    "properties": {
                        "app_name": {
                            "type": "string",
                            "description": "Application name or generic name, e.g. 'dolphin', 'file manager', 'konsole', 'terminal'.",
                        }
                    },
                    "required": ["app_name"],
                    "additionalProperties": False,
                },
                handler=_handle_open_app,
            ),
            ToolDefinition(
                name="close_app",
                description=(
                    "Close a running desktop application by name or generic name "
                    "(e.g. 'file manager', 'dolphin', 'terminal', 'konsole')."
                ),
                risk_level=RiskLevel.SAFE_WRITE,
                parameters={
                    "type": "object",
                    "properties": {
                        "app_name": {
                            "type": "string",
                            "description": "Application name or generic name to close, e.g. 'file manager', 'dolphin', 'terminal'.",
                        }
                    },
                    "required": ["app_name"],
                    "additionalProperties": False,
                },
                handler=_handle_close_app,
            ),
            ToolDefinition(
                name="search_files",
                description="Search user files by filename substring.",
                risk_level=RiskLevel.READ,
                parameters={
                    "type": "object",
                    "properties": {
                        "query": {"type": "string"},
                        "directory": {"type": "string", "description": "Optional starting folder."}
                    },
                    "required": ["query"],
                    "additionalProperties": False,
                },
                handler=_handle_search_files,
            ),
            ToolDefinition(
                name="set_timer",
                description="Schedule a local desktop timer notification.",
                risk_level=RiskLevel.SAFE_WRITE,
                parameters={
                    "type": "object",
                    "properties": {
                        "minutes": {"type": "integer", "minimum": 1, "maximum": 1440},
                        "label": {"type": "string"}
                    },
                    "required": ["minutes"],
                    "additionalProperties": False,
                },
                handler=_handle_set_timer,
            ),
            ToolDefinition(
                name="rewrite_text",
                description=(
                    "Rewrite existing text provided or selected by the user in a requested style "
                    "(concise, formal, grammar). Do NOT call this to draft new emails, essays, or replies from scratch."
                ),
                risk_level=RiskLevel.READ,
                parameters={
                    "type": "object",
                    "properties": {
                        "text": {"type": "string"},
                        "style": {"type": "string", "enum": ["clear", "concise", "formal", "grammar"]}
                    },
                    "required": ["text", "style"],
                    "additionalProperties": False,
                },
                handler=_handle_rewrite_text,
            ),
            ToolDefinition(
                name="install_package",
                description="Install an application via APT or Flatpak (requires user confirmation).",
                risk_level=RiskLevel.CONFIRM_REQUIRED,
                parameters={
                    "type": "object",
                    "properties": {
                        "package_name": {"type": "string"},
                        "source": {"type": "string", "enum": ["apt", "flatpak"]}
                    },
                    "required": ["package_name", "source"],
                    "additionalProperties": False,
                },
                handler=_handle_install_package,
            ),
            ToolDefinition(
                name="toggle_wifi",
                description="Turn Wi-Fi radio on or off via NetworkManager (requires user confirmation).",
                risk_level=RiskLevel.CONFIRM_REQUIRED,
                parameters={
                    "type": "object",
                    "properties": {
                        "enabled": {"type": "boolean", "description": "True to turn Wi-Fi on, False to turn it off."}
                    },
                    "required": ["enabled"],
                    "additionalProperties": False,
                },
                handler=_handle_toggle_wifi,
            ),
            ToolDefinition(
                name="get_recent_files",
                description=(
                    "List recently opened or modified documents in the user's home directory "
                    "(do NOT use for opening or closing apps)."
                ),
                risk_level=RiskLevel.READ,
                parameters={
                    "type": "object",
                    "properties": {
                        "limit": {"type": "integer", "minimum": 1, "maximum": 30}
                    },
                    "additionalProperties": False,
                },
                handler=_handle_get_recent_files,
            ),
            ToolDefinition(
                name="list_apps",
                description="List installed desktop applications, optionally filtered by query.",
                risk_level=RiskLevel.READ,
                parameters={
                    "type": "object",
                    "properties": {
                        "query": {"type": "string"}
                    },
                    "additionalProperties": False,
                },
                handler=_handle_list_apps,
            ),
            ToolDefinition(
                name="open_url",
                description=(
                    "Open a website or URL in the default web browser. "
                    "Accepts full URLs (https://...) or common site names like 'youtube', 'github', 'google', 'gmail', 'reddit'."
                ),
                risk_level=RiskLevel.SAFE_WRITE,
                parameters={
                    "type": "object",
                    "properties": {
                        "url": {
                            "type": "string",
                            "description": "Website name (e.g. 'youtube') or URL (e.g. 'https://youtube.com').",
                        }
                    },
                    "required": ["url"],
                    "additionalProperties": False,
                },
                handler=_handle_open_url,
            ),
            ToolDefinition(
                name="read_file_preview",
                description="Read up to 8 KB of a text file inside the user's home directory.",
                risk_level=RiskLevel.READ,
                parameters={
                    "type": "object",
                    "properties": {
                        "path": {"type": "string", "description": "Path to file inside home directory."}
                    },
                    "required": ["path"],
                    "additionalProperties": False,
                },
                handler=_handle_read_file_preview,
            ),
            ToolDefinition(
                name="install_appimage",
                description=(
                    "Install an .AppImage file into ~/Applications, make it executable, and add it to the desktop "
                    "app drawer (requires user confirmation). Check /Applications, ~/Downloads, or ~/Desktop for real "
                    ".AppImage files and never invent placeholder filenames."
                ),
                risk_level=RiskLevel.CONFIRM_REQUIRED,
                parameters={
                    "type": "object",
                    "properties": {
                        "path": {
                            "type": "string",
                            "description": "Filename (in ~/Downloads or /Applications) or full path ending in .AppImage.",
                        },
                        "name": {
                            "type": "string",
                            "description": "Optional friendly app name for the app drawer.",
                        },
                    },
                    "required": ["path"],
                    "additionalProperties": False,
                },
                handler=_handle_install_appimage,
            ),
            ToolDefinition(
                name="uninstall_package",
                description=(
                    "Uninstall or delete a user-installed application (APT package, Flatpak app, or installed AppImage). "
                    "Requires user confirmation and blocks removing core system packages."
                ),
                risk_level=RiskLevel.CONFIRM_REQUIRED,
                parameters={
                    "type": "object",
                    "properties": {
                        "package_name": {
                            "type": "string",
                            "description": "Package name, Flatpak ID, or installed AppImage name/ID.",
                        },
                        "source": {
                            "type": "string",
                            "enum": ["apt", "flatpak", "appimage"],
                            "description": "Optional package source ('apt', 'flatpak', or 'appimage').",
                        },
                    },
                    "required": ["package_name"],
                    "additionalProperties": False,
                },
                handler=_handle_uninstall_package,
            ),
        ]
    )
