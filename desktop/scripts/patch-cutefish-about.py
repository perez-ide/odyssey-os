#!/usr/bin/env python3
"""Remove the hardcoded 'Cutefish' About wordmark and widen the logo box in cutefish-settings."""

from __future__ import annotations

import os
import stat
import struct
import sys
import tempfile

EM_X86_64 = 62
EM_AARCH64 = 183

NEW_LOGO_WIDTH = 260.0
NEW_LOGO_HEIGHT = 68.0


def _atomic_write(path: str, payload: bytes) -> None:
    st = os.stat(path)
    parent = os.path.dirname(os.path.abspath(path)) or "."
    fd, tmp_path = tempfile.mkstemp(prefix=".patch-cutefish-", dir=parent)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(payload)
        os.chmod(tmp_path, stat.S_IMODE(st.st_mode) or 0o755)
        os.replace(tmp_path, path)
    except Exception:
        if os.path.exists(tmp_path):
            os.unlink(tmp_path)
        raise


def _patch_arm64(buf: bytearray) -> tuple[bool, bool]:
    """Return (changed, already_patched) for aarch64 cutefish-settings."""
    orig_lbl = bytes.fromhex("62a88ed2030180d282aeacf2fa0300aac22ccdf2e10316aa620eedf2")
    new_lbl = bytes.fromhex("020080d2030080d21f2003d5fa0300aa1f2003d5e10316aa1f2003d5")

    orig_fs = bytes.fromhex("e0f300b2a007e8f2")
    new_fs = bytes.fromhex("000080d21f2003d5")

    orig_hints = struct.pack("<9d", 0.0, 1.0, 0.0, 140.0, 72.0, -1.0, -1.0, -1.0, -1.0)
    new_hints = struct.pack("<9d", 0.0, 1.0, 0.0, NEW_LOGO_WIDTH, NEW_LOGO_HEIGHT, -1.0, -1.0, -1.0, -1.0)

    changed = False

    idx = buf.find(orig_lbl)
    if idx != -1:
        if buf.find(orig_lbl, idx + 1) != -1:
            raise RuntimeError("Ambiguous ARM64 Cutefish label instruction sequence")
        buf[idx : idx + len(orig_lbl)] = new_lbl
        changed = True
    else:
        idx = buf.find(new_lbl)
        if idx == -1:
            raise RuntimeError("ARM64 Cutefish label sequence not found")

    window_end = min(len(buf), idx + 160)
    fs_rel = buf.find(orig_fs, idx, window_end)
    if fs_rel != -1:
        buf[fs_rel : fs_rel + len(orig_fs)] = new_fs
        changed = True
    elif buf.find(new_fs, idx, window_end) == -1:
        raise RuntimeError("ARM64 setFontSize constant sequence not found near About label")

    hints_idx = buf.find(orig_hints)
    if hints_idx != -1:
        if buf.find(orig_hints, hints_idx + 1) != -1:
            raise RuntimeError("Ambiguous ARM64 LayoutHints struct")
        buf[hints_idx : hints_idx + len(orig_hints)] = new_hints
        changed = True
    elif buf.find(new_hints) == -1:
        raise RuntimeError("ARM64 logo LayoutHints struct not found")

    return changed, not changed


def _patch_amd64(buf: bytearray) -> tuple[bool, bool]:
    """Return (changed, already_patched) for x86_64 cutefish-settings."""
    # About page allocates Label (0x378 bytes) and initializes SSO std::string("Cutefish") len=8
    alloc_label = b"\xbf\x78\x03\x00\x00"
    movabs_cutefish = b"\x48\xb8Cutefish"
    movabs_zero = b"\x48\xb8" + (b"\x00" * 8)
    len_prefix = b"\x48\xc7\x84\x24\xb8\x01\x00\x00"
    len8_insn = len_prefix + b"\x08\x00\x00\x00"
    len0_insn = len_prefix + b"\x00\x00\x00\x00"

    def find_about_label(needle_mov: bytes, needle_len: bytes) -> list[tuple[int, int]]:
        found: list[tuple[int, int]] = []
        pos = 0
        while True:
            mov_idx = buf.find(needle_mov, pos)
            if mov_idx == -1:
                break
            alloc_start = max(0, mov_idx - 24)
            len_idx = buf.find(needle_len, mov_idx + 10, min(len(buf), mov_idx + 48))
            if buf.find(alloc_label, alloc_start, mov_idx) != -1 and len_idx != -1:
                found.append((mov_idx, len_idx))
            pos = mov_idx + 1
        return found

    changed = False
    matches = find_about_label(movabs_cutefish, len8_insn)
    if matches:
        if len(matches) != 1:
            raise RuntimeError(f"Expected 1 x86_64 About Label match, found {len(matches)}")
        mov_idx, len_idx = matches[0]
        buf[mov_idx + 2 : mov_idx + 10] = b"\x00" * 8
        buf[len_idx + 8 : len_idx + 12] = b"\x00\x00\x00\x00"
        search_start = len_idx + len(len0_insn)
        changed = True
    else:
        pmatches = find_about_label(movabs_zero, len0_insn)
        if not pmatches:
            raise RuntimeError("x86_64 About Label sequence not found")
        search_start = pmatches[0][1] + len(len0_insn)

    window_end = min(len(buf), search_start + 128)
    fs_call_suffix = b"\x4c\x89\xe7\xe8"
    fs_orig_prefix = b"\xf2\x0f\x10\x05"
    fs_patched_seq = b"\x66\x0f\x57\xc0\x90\x90\x90\x90\x4c\x89\xe7\xe8"

    fs_done = False
    pos = search_start
    while True:
        sfx_idx = buf.find(fs_call_suffix, pos, window_end)
        if sfx_idx == -1:
            break
        if sfx_idx >= 8 and buf[sfx_idx - 8 : sfx_idx - 4] == fs_orig_prefix:
            buf[sfx_idx - 8 : sfx_idx] = b"\x66\x0f\x57\xc0\x90\x90\x90\x90"
            changed = True
            fs_done = True
            break
        pos = sfx_idx + 1

    if not fs_done and buf.find(fs_patched_seq, search_start, window_end) == -1:
        raise RuntimeError("x86_64 setFontSize instruction sequence not found near About label")

    orig_size = struct.pack("<2d", 140.0, 72.0)
    new_size = struct.pack("<2d", NEW_LOGO_WIDTH, NEW_LOGO_HEIGHT)
    sz_idx = buf.find(orig_size)
    if sz_idx != -1:
        if buf.find(orig_size, sz_idx + 1) != -1:
            raise RuntimeError("Ambiguous x86_64 logo dimension pair")
        buf[sz_idx : sz_idx + len(orig_size)] = new_size
        changed = True
    elif buf.find(new_size) == -1:
        raise RuntimeError("x86_64 logo dimension pair (140x72) not found")

    return changed, not changed


def patch_binary(target_path: str) -> int:
    with open(target_path, "rb") as f:
        raw = f.read()

    if len(raw) < 24 or raw[:4] != b"\x7fELF":
        raise RuntimeError(f"{target_path} is not an ELF executable")

    e_machine = struct.unpack("<H", raw[18:20])[0]
    buf = bytearray(raw)

    if e_machine == EM_AARCH64:
        changed, already = _patch_arm64(buf)
        arch_name = "arm64"
    elif e_machine == EM_X86_64:
        changed, already = _patch_amd64(buf)
        arch_name = "amd64"
    else:
        raise RuntimeError(f"Unsupported ELF e_machine={e_machine} in {target_path}")

    if already and not changed:
        print(f"[patch-cutefish-about] {target_path} ({arch_name}) already patched.")
        return 0

    _atomic_write(target_path, bytes(buf))
    print(f"[patch-cutefish-about] Patched {target_path} ({arch_name}) successfully.")
    return 0


def main(argv: list[str]) -> int:
    target = argv[1] if len(argv) > 1 else "/usr/bin/cutefish-settings"
    return patch_binary(target)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
