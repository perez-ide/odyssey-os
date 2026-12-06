"""Live end-to-end smoke test against a running odyssey-daemon + llama-server."""

from __future__ import annotations

import json
import sys
import time
import urllib.error
import urllib.request
from typing import Any, Dict, Optional


BASE_URL = "http://127.0.0.1:11435"


def _request(method: str, path: str, body: Optional[Dict[str, Any]] = None) -> Dict[str, Any]:
    url = f"{BASE_URL}{path}"
    data = json.dumps(body).encode("utf-8") if body is not None else None
    headers = {"Content-Type": "application/json"} if body is not None else {}
    req = urllib.request.Request(url, data=data, headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=60) as resp:
        return json.loads(resp.read().decode("utf-8"))


def main() -> int:
    print("1) Checking GET /status ...")
    t0 = time.monotonic()
    status = _request("GET", "/status")
    print(f"   ({time.monotonic() - t0:.2f}s) {json.dumps(status)}")

    print("2) Testing POST /chat -> 'Turn on dark mode' ...")
    t0 = time.monotonic()
    dark_res = _request("POST", "/chat", {"prompt": "Turn on dark mode", "model_tier": "fast"})
    print(f"   ({time.monotonic() - t0:.2f}s) {json.dumps(dark_res)}")
    dark_tools = [t.get("tool") for t in dark_res.get("tool_results", [])]
    if "set_dark_mode" not in dark_tools:
        print(f"FAIL: Expected set_dark_mode tool call, got: {dark_res}", file=sys.stderr)
        return 1

    print("3) Testing POST /chat -> 'Install gimp using flatpak' ...")
    t0 = time.monotonic()
    install_res = _request(
        "POST",
        "/chat",
        {"prompt": "Install gimp using flatpak", "model_tier": "fast"},
    )
    print(f"   ({time.monotonic() - t0:.2f}s) {json.dumps(install_res)}")
    install_tools = install_res.get("tool_results", [])
    confirm_match = [
        t
        for t in install_tools
        if t.get("tool") == "install_package"
        and t.get("status") == "confirmation_required"
        and t.get("confirmation_id")
    ]
    if not confirm_match:
        print(
            f"FAIL: Expected install_package with confirmation_required, got: {install_res}",
            file=sys.stderr,
        )
        return 1

    print("4) Testing POST /rewrite -> formal rewrite ...")
    t0 = time.monotonic()
    rewrite_res = _request(
        "POST",
        "/rewrite",
        {"text": "hey i cant make it to the meeting tmrw sry", "style": "formal"},
    )
    print(f"   ({time.monotonic() - t0:.2f}s) {json.dumps(rewrite_res)}")
    rewritten = rewrite_res.get("rewritten", "")
    if not rewritten or "<think>" in rewritten or "</think>" in rewritten:
        print(
            f"FAIL: Expected clean rewritten text without <think> tags, got: {rewrite_res}",
            file=sys.stderr,
        )
        return 1

    print("ALL LIVE SMOKE CHECKS PASSED.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
