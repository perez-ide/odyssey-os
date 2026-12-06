"""Local JSONL chat history storage for Odyssey OS."""

from __future__ import annotations

import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, List, Optional


class HistoryStore:
    """Append-only local JSONL store supporting per-session lookup and deletion."""

    def __init__(self, path: Path) -> None:
        self._path = path

    @property
    def path(self) -> Path:
        return self._path

    def _read_all(self) -> List[Dict[str, Any]]:
        if not self._path.exists():
            return []
        entries: List[Dict[str, Any]] = []
        try:
            for line in self._path.read_text(encoding="utf-8", errors="ignore").splitlines():
                line = line.strip()
                if not line:
                    continue
                try:
                    item = json.loads(line)
                    if isinstance(item, dict):
                        entries.append(item)
                except ValueError:
                    continue
        except OSError:
            return []
        return entries

    def _write_all(self, entries: List[Dict[str, Any]]) -> None:
        self._path.parent.mkdir(parents=True, exist_ok=True)
        payload = "\n".join(json.dumps(item) for item in entries)
        if payload:
            payload += "\n"
        self._path.write_text(payload, encoding="utf-8")

    def append(
        self,
        session_id: str,
        role: str,
        content: str,
        model: Optional[str] = None,
        tool_results: Optional[List[Dict[str, Any]]] = None,
    ) -> Dict[str, Any]:
        entry: Dict[str, Any] = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "session_id": session_id or "default",
            "role": role,
            "content": content,
            "model": model,
            "tool_results": list(tool_results or []),
        }
        try:
            self._path.parent.mkdir(parents=True, exist_ok=True)
            with self._path.open("a", encoding="utf-8") as handle:
                handle.write(json.dumps(entry) + "\n")
        except OSError:
            pass
        return entry

    def get_session(self, session_id: str = "default", limit: int = 50) -> List[Dict[str, Any]]:
        target = session_id or "default"
        matched = [item for item in self._read_all() if item.get("session_id") == target]
        if limit > 0:
            return matched[-limit:]
        return matched

    def list_sessions(self) -> List[str]:
        seen: List[str] = []
        for item in self._read_all():
            sid = str(item.get("session_id") or "default")
            if sid not in seen:
                seen.append(sid)
        return seen

    def clear(self, session_id: Optional[str] = None) -> int:
        entries = self._read_all()
        if session_id is None:
            removed = len(entries)
            try:
                if self._path.exists():
                    self._path.unlink()
            except OSError:
                pass
            return removed

        kept = [item for item in entries if item.get("session_id") != session_id]
        removed = len(entries) - len(kept)
        try:
            self._write_all(kept)
        except OSError:
            pass
        return removed
