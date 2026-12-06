#!/usr/bin/env python3
"""Generate crisp anti-aliased Odyssey OS PNG icons using Python stdlib only."""

from __future__ import annotations

import math
import struct
import sys
import zlib
from pathlib import Path


def _png_chunk(tag: bytes, data: bytes) -> bytes:
    return (
        struct.pack("!I", len(data))
        + tag
        + data
        + struct.pack("!I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    )


def write_rgba_png(path: Path, width: int, height: int, rgba_rows: bytes) -> None:
    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        raw.extend(rgba_rows[y * stride : (y + 1) * stride])
    ihdr = struct.pack("!IIBBBBB", width, height, 8, 6, 0, 0, 0)
    compressed = zlib.compress(bytes(raw), level=9)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", compressed)
        + _png_chunk(b"IEND", b"")
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(png)


def _clamp(v: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return lo if v < lo else (hi if v > hi else v)


def _smoothstep(edge0: float, edge1: float, x: float) -> float:
    t = _clamp((x - edge0) / (edge1 - edge0))
    return t * t * (3.0 - 2.0 * t)


def render_odyssey_logo(size: int, with_squircle_bg: bool = False) -> bytes:
    """Render an Odyssey orbital ring + inner luminous core icon."""
    buf = bytearray(size * size * 4)
    half = (size - 1) / 2.0
    inv = 1.0 / (size * 0.5)
    aa = 2.5 * inv

    for y in range(size):
        ny = (y - half) * inv
        row_offset = y * size * 4
        for x in range(size):
            nx = (x - half) * inv
            r = math.hypot(nx, ny)
            idx = row_offset + x * 4

            # Outer rounded-square plate when building a macOS AppIcon
            bg_alpha = 0.0
            bg_r, bg_g, bg_b = 245, 246, 250
            if with_squircle_bg:
                squircle = (abs(nx) ** 4.5 + abs(ny) ** 4.5) ** (1.0 / 4.5)
                bg_alpha = 1.0 - _smoothstep(0.92 - aa, 0.92 + aa, squircle)
                t = _clamp((nx + ny + 1.6) / 3.2)
                bg_r = int(28 + 14 * (1.0 - t))
                bg_g = int(32 + 18 * (1.0 - t))
                bg_b = int(46 + 26 * (1.0 - t))

            # Glowing Odyssey outer orbital ring
            ring_dist = abs(r - 0.56)
            ring_alpha = 1.0 - _smoothstep(0.11 - aa, 0.11 + aa, ring_dist)

            # Diagonal sheen gradient on ring (#3385FF -> #6BA6FF)
            grad = _clamp((nx - ny + 1.2) / 2.4)
            ring_r = int(51 + (130 - 51) * grad)
            ring_g = int(133 + (192 - 133) * grad)
            ring_b = 255

            # Inner AI spark core
            core_alpha = 1.0 - _smoothstep(0.22 - aa, 0.22 + aa, r)
            core_r, core_g, core_b = 51, 133, 255
            if with_squircle_bg:
                core_r, core_g, core_b = 115, 178, 255

            # Composite over background
            out_r, out_g, out_b, out_a = bg_r, bg_g, bg_b, bg_alpha
            for fg_r, fg_g, fg_b, fg_a in (
                (ring_r, ring_g, ring_b, ring_alpha),
                (core_r, core_g, core_b, core_alpha),
            ):
                if fg_a <= 0.0:
                    continue
                inv_a = 1.0 - fg_a
                total_a = fg_a + out_a * inv_a
                if total_a > 1e-6:
                    out_r = (fg_r * fg_a + out_r * out_a * inv_a) / total_a
                    out_g = (fg_g * fg_a + out_g * out_a * inv_a) / total_a
                    out_b = (fg_b * fg_a + out_b * out_a * inv_a) / total_a
                out_a = total_a

            buf[idx] = int(_clamp(out_r, 0, 255))
            buf[idx + 1] = int(_clamp(out_g, 0, 255))
            buf[idx + 2] = int(_clamp(out_b, 0, 255))
            buf[idx + 3] = int(_clamp(out_a * 255.0, 0, 255))
    return bytes(buf)


def main() -> int:
    out_path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent / "logo.png"
    size = int(sys.argv[2]) if len(sys.argv) > 2 else 192
    with_bg = len(sys.argv) > 3 and sys.argv[3] == "--app-icon"
    pixels = render_odyssey_logo(size=size, with_squircle_bg=with_bg)
    write_rgba_png(out_path, size, size, pixels)
    print(f"[odyssey-logo] Wrote {out_path} ({size}x{size}, app_icon={with_bg})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
