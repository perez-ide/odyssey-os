"""Local HTTP/IPC server for odyssey-daemon."""

from __future__ import annotations

import argparse
import json
import re
import threading
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Dict, List, Optional, Tuple
from urllib.parse import parse_qs, quote_plus, urlparse

from . import __version__
from .config import DaemonConfig, load_config
from .history import HistoryStore
from .model_manager import ModelManager, _detect_current_theme, strip_think_tags
from .permissions import PermissionGate, wrap_untrusted_text
from .setup_manager import SetupManager
from .tools import (
    _PACKAGE_NAME_RE,
    _SITE_SHORTCUTS,
    _handle_install_appimage,
    _handle_set_dark_mode,
    _resolve_app,
    ToolRegistry,
    build_default_registry,
    capture_screen,
    list_installed_packages,
    normalize_target_url,
    run_appimage_once,
    search_packages,
    set_accent_color,
    summarize_tool_results,
)


_REVERT_PHRASES = {
    "switch back",
    "change back",
    "go back",
    "revert",
    "revert that",
    "undo",
    "undo that",
    "turn it off",
    "turn it back",
    "back to normal",
    "it didn't switch back",
    "it didn't change back",
    "didn't switch back",
    "switch it back",
    "change it back",
}

_QUESTION_PREFIXES = ("what is ", "what's ", "how does ", "how do ", "why ", "explain ", "tell me about ")


_SYSTEM_KEYWORDS = (
    "open",
    "launch",
    "start",
    "close",
    "quit",
    "kill",
    "exit",
    "dark",
    "light",
    "theme",
    "mode",
    "bright",
    "dim",
    "wifi",
    "wi-fi",
    "timer",
    "remind",
    "alarm",
    "file",
    "folder",
    "document",
    "recent",
    "app",
    "install",
    "package",
    "switch",
    "revert",
    "undo",
    "turn on",
    "turn off",
    "browser",
    "website",
    "youtube",
    "google",
    "github",
    "gmail",
    "reddit",
    "netflix",
    "http",
    "read",
    "appimage",
    ".com",
    ".org",
)


def _should_offer_tools(prompt: str, session_entries: List[Dict[str, Any]]) -> bool:
    """Offer desktop tools unless the prompt is purely creative writing or general Q&A."""
    lowered = prompt.strip().lower()
    if any(kw in lowered for kw in _SYSTEM_KEYWORDS):
        return True
    if lowered in _REVERT_PHRASES or _last_assistant_involved_theme(session_entries):
        if len(lowered.split()) <= 5:
            return True
    # Default: skip tools on clearly pure drafting / knowledge queries so small models don't hallucinate open_app.
    if re.match(r"^(write|draft|compose|explain|summarize|translate|tell me|what is|what's|who is|why |how )\b", lowered):
        return False
    return True


def _last_assistant_involved_theme(session_entries: List[Dict[str, Any]]) -> bool:
    for entry in reversed(session_entries):
        if entry.get("role") != "assistant":
            continue
        for tr in entry.get("tool_results") or []:
            if isinstance(tr, dict) and tr.get("tool") == "set_dark_mode":
                return True
        content = str(entry.get("content") or "").lower()
        return "dark mode" in content or "light mode" in content
    return False


def _resolve_theme_tool_fallback(
    prompt: str,
    session_entries: List[Dict[str, Any]],
    tool_calls: List[Dict[str, Any]],
    current_theme: str,
) -> List[Dict[str, Any]]:
    """Ensure explicit theme requests and short revert follow-ups invoke `set_dark_mode` accurately."""
    p = re.sub(r"[.!?,]+$", "", prompt.strip().lower()).strip()
    if not p or p.startswith(_QUESTION_PREFIXES):
        return tool_calls

    desired_enabled: Optional[bool] = None
    light_markers = (
        "light mode",
        "turn off dark mode",
        "disable dark mode",
        "exit dark mode",
        "switch to light",
        "go back to light",
    )
    dark_markers = (
        "dark mode",
        "turn on dark mode",
        "enable dark mode",
        "switch to dark",
        "go to dark",
    )

    if any(marker in p for marker in light_markers):
        desired_enabled = False
    elif any(marker in p for marker in dark_markers) and not any(
        neg in p for neg in ("turn off dark", "disable dark", "exit dark", "not dark")
    ):
        desired_enabled = True
    elif p in _REVERT_PHRASES and _last_assistant_involved_theme(session_entries):
        desired_enabled = current_theme != "dark"

    if desired_enabled is None:
        return tool_calls

    updated: List[Dict[str, Any]] = []
    saw_dark_mode = False
    for call in tool_calls:
        fn = call.get("function") or {}
        if fn.get("name") == "set_dark_mode":
            saw_dark_mode = True
            raw_args = fn.get("arguments", "{}")
            try:
                parsed = json.loads(raw_args) if isinstance(raw_args, str) else dict(raw_args)
            except (ValueError, TypeError):
                parsed = {}
            if bool(parsed.get("enabled")) != desired_enabled:
                updated.append(
                    {
                        **call,
                        "function": {
                            **fn,
                            "name": "set_dark_mode",
                            "arguments": json.dumps({"enabled": desired_enabled}),
                        },
                    }
                )
            else:
                updated.append(call)
        else:
            updated.append(call)

    if saw_dark_mode:
        return updated
    if not tool_calls:
        return [{"function": {"name": "set_dark_mode", "arguments": json.dumps({"enabled": desired_enabled})}}]
    return tool_calls


_READ_SYNTHESIS_TOOLS = {"search_files", "get_recent_files", "list_apps", "read_file_preview"}


def _resolve_url_tool_fallback(prompt: str, tool_calls: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    """Route website requests and misrouted `open_app(site)` calls to `open_url`."""
    rewritten: List[Dict[str, Any]] = []
    saw_open_url = False
    for call in tool_calls:
        fn = call.get("function") or {}
        name = fn.get("name")
        if name == "open_url":
            saw_open_url = True
            rewritten.append(call)
            continue
        if name == "open_app":
            raw_args = fn.get("arguments", "{}")
            try:
                parsed = json.loads(raw_args) if isinstance(raw_args, str) else dict(raw_args)
            except (ValueError, TypeError):
                parsed = {}
            app_val = str(parsed.get("app_name", "")).strip()
            site_url = normalize_target_url(app_val)
            if site_url:
                saw_open_url = True
                rewritten.append(
                    {
                        **call,
                        "function": {
                            "name": "open_url",
                            "arguments": json.dumps({"url": site_url}),
                        },
                    }
                )
                continue
        rewritten.append(call)

    if saw_open_url:
        return rewritten

    lowered = prompt.strip().lower()
    # Match explicit web search like "search google for cats" or "search youtube for lo-fi"
    m_search = re.search(r"\bsearch\s+(google|youtube|duckduckgo)\s+for\s+(.+)$", lowered)
    if m_search:
        site, q = m_search.group(1), quote_plus(m_search.group(2).strip())
        if site == "youtube":
            target = f"https://www.youtube.com/results?search_query={q}"
        elif site == "duckduckgo":
            target = f"https://duckduckgo.com/?q={q}"
        else:
            target = f"https://www.google.com/search?q={q}"
        return [{"function": {"name": "open_url", "arguments": json.dumps({"url": target})}}]

    if not rewritten and re.search(r"\b(open|go to|visit|browse|launch|watch|load)\b", lowered):
        # Explicit URL or domain in prompt
        m_url = re.search(r"(https?://\S+|[a-zA-Z0-9-]+\.(?:com|org|net|io|dev|edu|ai|tv)(?:/\S*)?)", prompt.strip())
        if m_url:
            target = normalize_target_url(m_url.group(1).rstrip(".,!?"))
            if target:
                return [{"function": {"name": "open_url", "arguments": json.dumps({"url": target})}}]
        # Known website shortcut word (e.g. "open youtube on browser")
        for site_key, site_url in _SITE_SHORTCUTS.items():
            if re.search(rf"\b{re.escape(site_key)}\b", lowered):
                return [{"function": {"name": "open_url", "arguments": json.dumps({"url": site_url})}}]

    return rewritten


_MULTI_STEP_RE = re.compile(r"\b(and then|then|after that|also|while|because|summarize|explain|write|draft)\b")
_TOGGLE_THEME_RE = re.compile(r"^(?:please\s+)?(?:toggle|switch)\s+(?:the\s+)?(?:dark\s+mode|theme|appearance)$")
_OPEN_APP_RE = re.compile(r"^(?:please\s+)?(?:open|launch|start|run)\s+(.+?)(?:\s+app(?:lication)?)?$")
_CLOSE_APP_RE = re.compile(r"^(?:please\s+)?(?:close|quit|kill|exit|stop)\s+(.+?)(?:\s+app(?:lication)?)?$")
_BRIGHTNESS_RE = re.compile(
    r"^(?:please\s+)?(?:set\s+)?(?:screen\s+)?brightness(?:\s+(?:to|at))?\s+(\d{1,3})\s*%?$"
)
_WIFI_ON_RE = re.compile(r"^(?:please\s+)?(?:turn\s+on|enable|connect)\s+wi-?fi$")
_WIFI_OFF_RE = re.compile(r"^(?:please\s+)?(?:turn\s+off|disable|disconnect)\s+wi-?fi$")


def _try_fast_path_tool_calls(
    prompt: str,
    session_entries: List[Dict[str, Any]],
    current_theme: str,
) -> List[Dict[str, Any]]:
    """Resolve clear single-intent OS commands deterministically without invoking the LLM."""
    cleaned = re.sub(r"[.!?,]+$", "", prompt.strip()).strip()
    lowered = cleaned.lower()
    if not lowered or lowered.startswith(_QUESTION_PREFIXES) or "?" in prompt:
        return []
    if _MULTI_STEP_RE.search(lowered):
        return []

    if _TOGGLE_THEME_RE.match(lowered):
        return [{"function": {"name": "set_dark_mode", "arguments": json.dumps({"enabled": current_theme != "dark"})}}]

    theme_calls = _resolve_theme_tool_fallback(cleaned, session_entries, [], current_theme)
    if theme_calls:
        return theme_calls

    url_calls = _resolve_url_tool_fallback(cleaned, [])
    if url_calls:
        return url_calls

    m_bright = _BRIGHTNESS_RE.match(lowered)
    if m_bright:
        pct = max(0, min(100, int(m_bright.group(1))))
        return [{"function": {"name": "set_brightness", "arguments": json.dumps({"percent": pct})}}]

    if _WIFI_ON_RE.match(lowered):
        return [{"function": {"name": "toggle_wifi", "arguments": json.dumps({"enabled": True})}}]
    if _WIFI_OFF_RE.match(lowered):
        return [{"function": {"name": "toggle_wifi", "arguments": json.dumps({"enabled": False})}}]

    m_open = _OPEN_APP_RE.match(lowered)
    if m_open:
        candidate = m_open.group(1).strip()
        if candidate and _resolve_app(candidate) is not None:
            return [{"function": {"name": "open_app", "arguments": json.dumps({"app_name": candidate})}}]

    m_close = _CLOSE_APP_RE.match(lowered)
    if m_close:
        candidate = m_close.group(1).strip()
        if candidate and _resolve_app(candidate) is not None:
            return [{"function": {"name": "close_app", "arguments": json.dumps({"app_name": candidate})}}]

    return []


_MULTI_STEP_RE = re.compile(r"\b(and then|then|after that|also|while|because|summarize|explain|write|draft)\b")
_TOGGLE_THEME_RE = re.compile(r"^(?:please\s+)?(?:toggle|switch)\s+(?:the\s+)?(?:dark\s+mode|theme|appearance)$")
_OPEN_APP_RE = re.compile(r"^(?:please\s+)?(?:open|launch|start|run)\s+(.+?)(?:\s+app(?:lication)?)?$")
_CLOSE_APP_RE = re.compile(r"^(?:please\s+)?(?:close|quit|kill|exit|stop)\s+(.+?)(?:\s+app(?:lication)?)?$")
_BRIGHTNESS_RE = re.compile(
    r"^(?:please\s+)?(?:set\s+)?(?:screen\s+)?brightness(?:\s+(?:to|at))?\s+(\d{1,3})\s*%?$"
)
_WIFI_ON_RE = re.compile(r"^(?:please\s+)?(?:turn\s+on|enable|connect)\s+wi-?fi$")
_WIFI_OFF_RE = re.compile(r"^(?:please\s+)?(?:turn\s+off|disable|disconnect)\s+wi-?fi$")


def _try_fast_path_tool_calls(
    prompt: str,
    session_entries: List[Dict[str, Any]],
    current_theme: str,
) -> List[Dict[str, Any]]:
    """Resolve clear single-intent OS commands deterministically without invoking the LLM."""
    cleaned = re.sub(r"[.!?,]+$", "", prompt.strip()).strip()
    lowered = cleaned.lower()
    if not lowered or lowered.startswith(_QUESTION_PREFIXES) or "?" in prompt:
        return []
    if _MULTI_STEP_RE.search(lowered):
        return []

    if _TOGGLE_THEME_RE.match(lowered):
        return [{"function": {"name": "set_dark_mode", "arguments": json.dumps({"enabled": current_theme != "dark"})}}]

    theme_calls = _resolve_theme_tool_fallback(cleaned, session_entries, [], current_theme)
    if theme_calls:
        return theme_calls

    url_calls = _resolve_url_tool_fallback(cleaned, [])
    if url_calls:
        return url_calls

    m_bright = _BRIGHTNESS_RE.match(lowered)
    if m_bright:
        pct = max(0, min(100, int(m_bright.group(1))))
        return [{"function": {"name": "set_brightness", "arguments": json.dumps({"percent": pct})}}]

    if _WIFI_ON_RE.match(lowered):
        return [{"function": {"name": "toggle_wifi", "arguments": json.dumps({"enabled": True})}}]
    if _WIFI_OFF_RE.match(lowered):
        return [{"function": {"name": "toggle_wifi", "arguments": json.dumps({"enabled": False})}}]

    m_open = _OPEN_APP_RE.match(lowered)
    if m_open:
        candidate = m_open.group(1).strip()
        if candidate and _resolve_app(candidate) is not None:
            return [{"function": {"name": "open_app", "arguments": json.dumps({"app_name": candidate})}}]

    m_close = _CLOSE_APP_RE.match(lowered)
    if m_close:
        candidate = m_close.group(1).strip()
        if candidate and _resolve_app(candidate) is not None:
            return [{"function": {"name": "close_app", "arguments": json.dumps({"app_name": candidate})}}]

    return []


class OdysseyAgentService:
    """Coordinates model inference, tool calls, and permission checks."""

    def __init__(
        self,
        config: DaemonConfig,
        registry: Optional[ToolRegistry] = None,
    ) -> None:
        self.config = config
        self.registry = registry or build_default_registry()
        self.gate = PermissionGate(
            whitelist=self.registry.risk_map(),
            audit_log_path=config.audit_log_path,
        )
        self.models = ModelManager(config)
        self.history = HistoryStore(config.history_path)
        self.setup = SetupManager(models_dir=config.models_dir, dry_run=config.dry_run)
        self._install_lock = threading.Lock()
        self._install_state: Dict[str, Any] = {
            "status": "idle",
            "package_name": "",
            "source": "",
            "message": "",
        }
        self._pending_appimage_path: str = ""

    def handle_chat(self, body: Dict[str, Any]) -> Dict[str, Any]:
        prompt = str(body.get("prompt", "")).strip()
        if not prompt:
            raise ValueError("'prompt' is required")
        session_id = str(body.get("session_id", "default")).strip() or "default"
        model_tier = str(body.get("model_tier", "fast"))
        include_screen = bool(body.get("include_screen", False))
        raw_history = body.get("history") or []
        messages: List[Dict[str, Any]] = [
            {"role": str(item["role"]), "content": str(item["content"])}
            for item in raw_history
            if isinstance(item, dict) and "role" in item and "content" in item
        ]

        screen_attached = False
        screen_mode = "none"
        user_content: Any = prompt
        if include_screen:
            cap = capture_screen(dry_run=self.config.dry_run)
            if cap.get("ok"):
                if self.config.dry_run:
                    screen_attached = True
                    screen_mode = "dry_run"
                    user_content = f"{prompt}\n\n{wrap_untrusted_text('screen_ocr', str(cap.get('ocr_text', '')))}"
                elif self.models.vision_capable() and cap.get("image_base64"):
                    screen_attached = True
                    screen_mode = "vision"
                    user_content = [
                        {"type": "text", "text": prompt},
                        {
                            "type": "image_url",
                            "image_url": {"url": f"data:image/png;base64,{cap['image_base64']}"},
                        },
                    ]
                elif cap.get("ocr_text"):
                    screen_attached = True
                    screen_mode = "ocr"
                    user_content = f"{prompt}\n\n{wrap_untrusted_text('screen_ocr', str(cap['ocr_text']))}"
                else:
                    screen_mode = "unavailable"
                    user_content = (
                        f"{prompt}\n\n[Note: Screen screenshot was captured, but no Vision model or OCR text was available. "
                        "Advise the user to enable a Vision model or install tesseract-ocr.]"
                    )

        messages.append({"role": "user", "content": user_content})
        prior_entries = self.history.get_session(session_id)
        self.history.append(session_id=session_id, role="user", content=prompt)

        fast_path_calls = (
            _try_fast_path_tool_calls(prompt, prior_entries, _detect_current_theme())
            if not include_screen and not screen_attached
            else []
        )
        if fast_path_calls:
            tool_results = self._execute_tool_calls(fast_path_calls)
            reply_text = summarize_tool_results(tool_results)
            self.history.append(
                session_id=session_id,
                role="assistant",
                content=reply_text,
                model=self.models.active_model.name,
                tool_results=tool_results,
            )
            return {
                "session_id": session_id,
                "reply": reply_text,
                "thinking": "",
                "model": self.models.active_model.name,
                "state": self.models.status_snapshot(),
                "tool_results": tool_results,
                "screen_attached": screen_attached,
                "screen_mode": screen_mode,
                "fast_path": True,
            }

        offer_tools = (
            _should_offer_tools(prompt, prior_entries)
            if not screen_attached or any(kw in prompt.lower() for kw in _SYSTEM_KEYWORDS)
            else False
        )
        chat_tools = (
            [
                schema
                for schema in self.registry.openai_schemas()
                if (schema.get("function") or {}).get("name") != "rewrite_text"
            ]
            if offer_tools
            else None
        )
        completion = self.models.chat_completion(
            messages=messages,
            tools=chat_tools,
            model_tier=model_tier,
        )
        message = completion.get("choices", [{}])[0].get("message", {})
        original_tool_calls = list(message.get("tool_calls") or [])
        raw_tool_calls = (
            original_tool_calls
            if self.config.dry_run
            else _resolve_url_tool_fallback(
                prompt,
                _resolve_theme_tool_fallback(prompt, prior_entries, original_tool_calls, _detect_current_theme()),
            )
        )
        fallback_applied = raw_tool_calls != original_tool_calls
        tool_results = self._execute_tool_calls(raw_tool_calls)

        raw_reply = str(message.get("content") or "").strip()
        reply_text, thinking_text = strip_think_tags(raw_reply)

        # Multi-step tool reasoning pass: feed executed read-tool outputs back to the LLM in live mode.
        executed_reads = [
            tr for tr in tool_results
            if tr.get("status") == "executed" and tr.get("tool") in _READ_SYNTHESIS_TOOLS
        ]
        if not self.config.dry_run and executed_reads and not fallback_applied:
            tool_blob = wrap_untrusted_text(
                "tool_results",
                json.dumps(executed_reads, ensure_ascii=False)[:6000],
            )
            followup_messages = [
                *messages,
                {"role": "assistant", "content": reply_text or "Checking that for you."},
                {
                    "role": "user",
                    "content": (
                        f"Tool results for my request:\n{tool_blob}\n\n"
                        "Use these results to answer my previous message clearly and concisely."
                    ),
                },
            ]
            synth = self.models.chat_completion(
                messages=followup_messages,
                tools=None,
                model_tier=model_tier,
            )
            synth_raw = str(synth.get("choices", [{}])[0].get("message", {}).get("content") or "").strip()
            synth_clean, synth_think = strip_think_tags(synth_raw)
            if synth_clean:
                reply_text = synth_clean
            if synth_think:
                thinking_text = f"{thinking_text}\n{synth_think}".strip()

        if (fallback_applied or not reply_text) and tool_results:
            reply_text = summarize_tool_results(tool_results)

        self.history.append(
            session_id=session_id,
            role="assistant",
            content=reply_text,
            model=self.models.active_model.name,
            tool_results=tool_results,
        )

        return {
            "session_id": session_id,
            "reply": reply_text,
            "thinking": thinking_text,
            "model": self.models.active_model.name,
            "state": self.models.status_snapshot(),
            "tool_results": tool_results,
            "screen_attached": screen_attached,
            "screen_mode": screen_mode,
        }

    def _execute_tool_calls(self, raw_tool_calls: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
        """Evaluate permissions and execute each requested tool call."""
        tool_results: List[Dict[str, Any]] = []
        for tool_call in raw_tool_calls:
            fn = tool_call.get("function") or {}
            tool_name = str(fn.get("name", ""))
            raw_args = fn.get("arguments", "{}")
            try:
                parsed_args = json.loads(raw_args) if isinstance(raw_args, str) else dict(raw_args)
            except (ValueError, TypeError):
                parsed_args = {}

            decision = self.gate.evaluate(tool_name, parsed_args)
            if decision.allowed:
                output = self.registry.execute(tool_name, parsed_args, dry_run=self.config.dry_run)
                self.gate.record_audit(tool_name, parsed_args, status="executed")
                tool_results.append({"tool": tool_name, "status": "executed", "output": output})
            elif decision.requires_confirmation:
                tool_results.append(
                    {
                        "tool": tool_name,
                        "status": "confirmation_required",
                        "confirmation_id": decision.confirmation_id,
                        "reason": decision.reason,
                        "arguments": parsed_args,
                    }
                )
            else:
                tool_results.append({"tool": tool_name, "status": "blocked", "reason": decision.reason})
        return tool_results

    def handle_check_update(self) -> Dict[str, Any]:
        """Query GitHub Releases for a newer Odyssey OS release."""
        import subprocess
        import urllib.request

        current = "0.2.0"
        if not self.config.dry_run:
            try:
                proc = subprocess.run(
                    ["dpkg-query", "-W", "-f=${Version}", "odyssey-daemon"],
                    capture_output=True,
                    text=True,
                    timeout=5,
                )
                if proc.returncode == 0 and proc.stdout.strip():
                    current = proc.stdout.strip().lstrip("v")
            except OSError:
                pass

        if self.config.dry_run:
            return {
                "current_version": current,
                "latest_version": current,
                "update_available": False,
                "release_url": "https://github.com/perez-ide/odyssey-os/releases/latest",
                "deb_assets": [],
                "dry_run": True,
            }

        req = urllib.request.Request(
            "https://api.github.com/repos/perez-ide/odyssey-os/releases/latest",
            headers={"Accept": "application/vnd.github+json", "User-Agent": "odyssey-daemon"},
        )
        with urllib.request.urlopen(req, timeout=15) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        latest = str(data.get("tag_name", "")).lstrip("v")
        debs = [
            {"name": a.get("name", ""), "url": a.get("browser_download_url", "")}
            for a in (data.get("assets") or [])
            if str(a.get("name", "")).endswith(".deb")
        ]
        return {
            "current_version": current,
            "latest_version": latest,
            "update_available": bool(latest and latest != current),
            "release_url": data.get("html_url", ""),
            "deb_assets": debs,
        }

    def handle_apply_update(self) -> Dict[str, Any]:
        """Download and install the latest Odyssey .deb packages from GitHub Releases."""
        import subprocess
        import tempfile
        import urllib.request

        info = self.handle_check_update()
        if self.config.dry_run:
            return {"updated": False, "dry_run": True, **info}
        if not info.get("update_available") or not info.get("deb_assets"):
            return {"updated": False, "message": "Already up to date.", **info}

        with tempfile.TemporaryDirectory() as tmpdir:
            deb_paths: List[str] = []
            for asset in info["deb_assets"]:
                dest = str(Path(tmpdir) / asset["name"])
                urllib.request.urlretrieve(asset["url"], dest)
                deb_paths.append(dest)
            proc = subprocess.run(
                ["sudo", "apt-get", "install", "-y", *deb_paths],
                capture_output=True,
                text=True,
                timeout=180,
            )
            return {
                "updated": proc.returncode == 0,
                "returncode": proc.returncode,
                "stdout": proc.stdout[-1000:],
                "stderr": proc.stderr[-1000:],
                **info,
            }

    def handle_open_app(self, body: Dict[str, Any]) -> Dict[str, Any]:
        """Launch a desktop app directly without invoking the LLM."""
        app_name = str(body.get("app_name", "")).strip()
        if not app_name:
            raise ValueError("'app_name' is required")
        args = {"app_name": app_name}
        decision = self.gate.evaluate("open_app", args)
        if not decision.allowed:
            return {"executed": False, "app_name": app_name, "error": decision.reason}
        output = self.registry.execute("open_app", args, dry_run=self.config.dry_run)
        self.gate.record_audit("open_app", args, status="executed")
        return output

    def handle_appearance_theme(self, body: Dict[str, Any]) -> Dict[str, Any]:
        """Update desktop dark mode and/or Cutefish accent color index safely."""
        results: Dict[str, Any] = {}
        if "dark_mode" in body and body["dark_mode"] is not None:
            enabled = bool(body["dark_mode"])
            results["dark_mode"] = _handle_set_dark_mode({"enabled": enabled}, dry_run=self.config.dry_run)
            self.gate.record_audit("set_dark_mode", {"enabled": enabled}, status="executed")
        if "accent_index" in body and body["accent_index"] is not None:
            idx = int(body["accent_index"])
            results["accent_color"] = set_accent_color(idx, dry_run=self.config.dry_run)
            self.gate.record_audit("set_accent_color", {"accent_index": idx}, status="executed")
        return {
            "ok": True,
            "results": results,
            "state": self.models.status_snapshot(),
        }

    def handle_package_install(self, body: Dict[str, Any]) -> Dict[str, Any]:
        """Queue a package installation directly through PermissionGate (CONFIRM_REQUIRED)."""
        pkg = str(body.get("package_name", "")).strip()
        source = str(body.get("source", "")).strip().lower()
        if not pkg or not _PACKAGE_NAME_RE.fullmatch(pkg):
            raise ValueError(f"Invalid package_name '{pkg}'")
        if source not in {"apt", "flatpak"}:
            raise ValueError(f"Unsupported source '{source}' (must be 'apt' or 'flatpak')")

        args = {"package_name": pkg, "source": source}
        decision = self.gate.evaluate("install_package", args)
        if decision.requires_confirmation:
            return {
                "status": "confirmation_required",
                "confirmation_id": decision.confirmation_id,
                "reason": decision.reason,
                "package_name": pkg,
                "source": source,
            }
        if decision.allowed:
            output = self.registry.execute("install_package", args, dry_run=self.config.dry_run)
            self.gate.record_audit("install_package", args, status="executed")
            return {"status": "executed", "package_name": pkg, "source": source, "output": output}
        return {"status": "blocked", "package_name": pkg, "source": source, "reason": decision.reason}

    def handle_package_uninstall(self, body: Dict[str, Any]) -> Dict[str, Any]:
        """Queue an app uninstall/delete directly through PermissionGate (CONFIRM_REQUIRED)."""
        pkg = str(body.get("package_name", "")).strip()
        source = str(body.get("source", "")).strip().lower()
        if not pkg:
            raise ValueError("package_name is required")
        if source not in {"apt", "flatpak", "appimage"}:
            raise ValueError(f"Unsupported source '{source}' (must be 'apt', 'flatpak', or 'appimage')")
        if source != "appimage" and not _PACKAGE_NAME_RE.fullmatch(pkg):
            raise ValueError(f"Invalid package_name '{pkg}'")

        args = {"package_name": pkg, "source": source}
        decision = self.gate.evaluate("uninstall_package", args)
        if decision.requires_confirmation:
            return {
                "status": "confirmation_required",
                "confirmation_id": decision.confirmation_id,
                "reason": decision.reason,
                "package_name": pkg,
                "source": source,
            }
        if decision.allowed:
            output = self.registry.execute("uninstall_package", args, dry_run=self.config.dry_run)
            self.gate.record_audit("uninstall_package", args, status="executed")
            return {"status": "executed", "package_name": pkg, "source": source, "output": output}
        return {"status": "blocked", "package_name": pkg, "source": source, "reason": decision.reason}

    def install_status(self) -> Dict[str, Any]:
        """Return non-blocking background package install progress."""
        with self._install_lock:
            return dict(self._install_state)

    def _run_install_async(self, args: Dict[str, Any]) -> None:
        pkg = str(args.get("package_name", ""))
        src = str(args.get("source", ""))
        try:
            output = self.registry.execute("install_package", args, dry_run=False)
            self.gate.record_audit("install_package", args, status="executed")
            with self._install_lock:
                if output.get("executed"):
                    self._install_state = {
                        "status": "installed",
                        "package_name": pkg,
                        "source": src,
                        "message": f"Installed {pkg} ({src}).",
                    }
                else:
                    detail = str(output.get("stderr") or output.get("error") or f"exit code {output.get('returncode')}")
                    self._install_state = {
                        "status": "error",
                        "package_name": pkg,
                        "source": src,
                        "message": f"Install failed for {pkg}: {detail}",
                    }
        except Exception as exc:  # pragma: no cover - defensive runtime guard
            with self._install_lock:
                self._install_state = {
                    "status": "error",
                    "package_name": pkg,
                    "source": src,
                    "message": f"Install failed for {pkg}: {exc}",
                }

    def handle_confirm(self, body: Dict[str, Any]) -> Dict[str, Any]:
        confirmation_id = str(body.get("confirmation_id", "")).strip()
        approved = bool(body.get("approved", False))
        if not confirmation_id:
            raise ValueError("'confirmation_id' is required")
        action = self.gate.resolve_confirmation(confirmation_id, approved=approved)
        if action is None:
            return {"confirmation_id": confirmation_id, "approved": approved, "executed": False}
        if action.tool_name == "install_package" and not self.config.dry_run:
            pkg = str(action.arguments.get("package_name", ""))
            src = str(action.arguments.get("source", ""))
            with self._install_lock:
                self._install_state = {
                    "status": "installing",
                    "package_name": pkg,
                    "source": src,
                    "message": f"Installing {pkg} ({src})...",
                }
            worker = threading.Thread(target=self._run_install_async, args=(action.arguments,), daemon=True)
            worker.start()
            return {
                "confirmation_id": confirmation_id,
                "approved": True,
                "executed": True,
                "async": True,
                "tool": action.tool_name,
                "output": {
                    "package_name": pkg,
                    "source": src,
                    "status": "installing",
                    "executed": True,
                },
            }
        output = self.registry.execute(action.tool_name, action.arguments, dry_run=self.config.dry_run)
        return {
            "confirmation_id": confirmation_id,
            "approved": True,
            "executed": True,
            "tool": action.tool_name,
            "output": output,
        }

    def set_pending_appimage(self, path: str) -> Dict[str, Any]:
        cleaned = path.strip()
        if not cleaned:
            raise ValueError("'path' is required")
        self._pending_appimage_path = cleaned
        return self.get_pending_appimage()

    def get_pending_appimage(self) -> Dict[str, Any]:
        p = self._pending_appimage_path
        filename = p.rsplit("/", 1)[-1] if p else ""
        return {"path": p, "filename": filename}

    def handle_appimage_install(self, body: Dict[str, Any]) -> Dict[str, Any]:
        raw_path = str(body.get("path", "") or self._pending_appimage_path).strip()
        if not raw_path:
            raise ValueError("'path' is required")
        args: Dict[str, Any] = {"path": raw_path}
        if body.get("name"):
            args["name"] = str(body["name"]).strip()
        result = _handle_install_appimage(args, dry_run=self.config.dry_run)
        if result.get("executed"):
            self.gate.record_audit("install_appimage", args, status="executed")
            if bool(body.get("launch", True)) and result.get("installed_path"):
                result["launch"] = run_appimage_once(str(result["installed_path"]), dry_run=self.config.dry_run)
        return result

    def handle_appimage_run(self, body: Dict[str, Any]) -> Dict[str, Any]:
        raw_path = str(body.get("path", "") or self._pending_appimage_path).strip()
        if not raw_path:
            raise ValueError("'path' is required")
        result = run_appimage_once(raw_path, dry_run=self.config.dry_run)
        if result.get("executed"):
            self.gate.record_audit("run_appimage_once", {"path": raw_path}, status="executed")
        return result


def make_handler(service: OdysseyAgentService):
    """Create a ThreadingHTTPServer request handler bound to OdysseyAgentService."""

    class OdysseyRequestHandler(BaseHTTPRequestHandler):
        def _send_json(self, status: int, payload: Dict[str, Any]) -> None:
            raw = json.dumps(payload).encode("utf-8")
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)

        def _read_json(self) -> Tuple[Optional[Dict[str, Any]], Optional[str]]:
            length = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(length) if length > 0 else b"{}"
            try:
                parsed = json.loads(raw.decode("utf-8"))
            except (ValueError, UnicodeDecodeError) as exc:
                return None, f"Invalid JSON body: {exc}"
            if not isinstance(parsed, dict):
                return None, "JSON body must be an object"
            return parsed, None

        def log_message(self, format: str, *args: Any) -> None:
            # Keep systemd journal clean; actions are logged to audit.jsonl.
            return

        def do_GET(self) -> None:
            parsed = urlparse(self.path)
            if parsed.path == "/health":
                self._send_json(HTTPStatus.OK, {"ok": True, "version": __version__})
                return
            if parsed.path == "/status":
                self._send_json(HTTPStatus.OK, service.models.status_snapshot())
                return
            if parsed.path == "/tools":
                self._send_json(HTTPStatus.OK, {"tools": service.registry.list_metadata()})
                return
            if parsed.path == "/packages/search":
                query = parse_qs(parsed.query)
                q = query.get("q", [""])[0]
                source = query.get("source", ["all"])[0]
                self._send_json(
                    HTTPStatus.OK,
                    search_packages(q, source=source, dry_run=service.config.dry_run),
                )
                return
            if parsed.path == "/packages/installed":
                self._send_json(HTTPStatus.OK, list_installed_packages(dry_run=service.config.dry_run))
                return
            if parsed.path == "/packages/install-status":
                self._send_json(HTTPStatus.OK, service.install_status())
                return
            if parsed.path == "/setup/hardware":
                self._send_json(HTTPStatus.OK, service.setup.hardware_summary())
                return
            if parsed.path == "/setup/progress":
                self._send_json(HTTPStatus.OK, service.setup.progress())
                return
            if parsed.path == "/appimage/pending":
                self._send_json(HTTPStatus.OK, service.get_pending_appimage())
                return
            if parsed.path == "/system/update":
                self._send_json(HTTPStatus.OK, service.handle_check_update())
                return
            if parsed.path == "/history":
                query = parse_qs(parsed.query)
                session_id = query.get("session_id", ["default"])[0]
                entries = service.history.get_session(session_id=session_id)
                self._send_json(
                    HTTPStatus.OK,
                    {
                        "session_id": session_id,
                        "sessions": service.history.list_sessions(),
                        "entries": entries,
                    },
                )
                return
            self._send_json(HTTPStatus.NOT_FOUND, {"error": f"Unknown path: {self.path}"})

        def do_DELETE(self) -> None:
            parsed = urlparse(self.path)
            if parsed.path == "/history":
                query = parse_qs(parsed.query)
                session_id = query.get("session_id", [None])[0]
                removed = service.history.clear(session_id=session_id)
                self._send_json(HTTPStatus.OK, {"cleared": True, "removed": removed, "session_id": session_id})
                return
            self._send_json(HTTPStatus.NOT_FOUND, {"error": f"Unknown path: {self.path}"})

        def do_POST(self) -> None:
            body, err = self._read_json()
            if err is not None or body is None:
                self._send_json(HTTPStatus.BAD_REQUEST, {"error": err or "Invalid body"})
                return
            try:
                if self.path == "/wake":
                    self._send_json(HTTPStatus.OK, service.models.wake())
                    return
                if self.path == "/chat":
                    self._send_json(HTTPStatus.OK, service.handle_chat(body))
                    return
                if self.path == "/rewrite":
                    text = str(body.get("text", ""))
                    style = str(body.get("style", "clear"))
                    self._send_json(HTTPStatus.OK, service.models.rewrite_text(text=text, style=style))
                    return
                if self.path == "/confirm":
                    self._send_json(HTTPStatus.OK, service.handle_confirm(body))
                    return
                if self.path == "/packages/install":
                    self._send_json(HTTPStatus.OK, service.handle_package_install(body))
                    return
                if self.path == "/packages/uninstall":
                    self._send_json(HTTPStatus.OK, service.handle_package_uninstall(body))
                    return
                if self.path == "/apps/open":
                    self._send_json(HTTPStatus.OK, service.handle_open_app(body))
                    return
                if self.path == "/setup/download":
                    tier = str(body.get("tier", "")).strip()
                    self._send_json(HTTPStatus.OK, service.setup.start_download(tier))
                    return
                if self.path == "/setup/skip":
                    self._send_json(HTTPStatus.OK, service.setup.skip())
                    return
                if self.path == "/appearance/theme":
                    self._send_json(HTTPStatus.OK, service.handle_appearance_theme(body))
                    return
                if self.path == "/appimage/pending":
                    self._send_json(HTTPStatus.OK, service.set_pending_appimage(str(body.get("path", ""))))
                    return
                if self.path == "/appimage/install":
                    self._send_json(HTTPStatus.OK, service.handle_appimage_install(body))
                    return
                if self.path == "/appimage/run":
                    self._send_json(HTTPStatus.OK, service.handle_appimage_run(body))
                    return
                if self.path == "/system/update":
                    self._send_json(HTTPStatus.OK, service.handle_apply_update())
                    return
                self._send_json(HTTPStatus.NOT_FOUND, {"error": f"Unknown path: {self.path}"})
            except ValueError as exc:
                self._send_json(HTTPStatus.BAD_REQUEST, {"error": str(exc)})
            except RuntimeError as exc:
                self._send_json(HTTPStatus.SERVICE_UNAVAILABLE, {"error": str(exc)})

    return OdysseyRequestHandler


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Odyssey OS local AI agent daemon")
    parser.add_argument("--host", default=None, help="Bind host (default 127.0.0.1)")
    parser.add_argument("--port", type=int, default=None, help="Bind port (default 11435)")
    parser.add_argument("--dry-run", action="store_true", help="Do not call llama-server or execute OS commands")
    args = parser.parse_args(argv)

    config = load_config(dry_run=args.dry_run)
    if args.host:
        config.host = args.host
    if args.port:
        config.port = args.port

    service = OdysseyAgentService(config=config)
    server = ThreadingHTTPServer((config.host, config.port), make_handler(service))
    print(
        f"odyssey-daemon v{__version__} listening on http://{config.host}:{config.port} "
        f"(tier={config.hardware_tier.value}, fast_model={config.fast_model.name}, dry_run={config.dry_run})"
    )
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
