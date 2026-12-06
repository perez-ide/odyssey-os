#!/usr/bin/env python3
"""Generate a Cutefish-inspired coastal ocean & beach wallpaper (stdlib only)."""

from __future__ import annotations

import json
import math
import struct
import sys
import zlib
from pathlib import Path


def _png_chunk(tag: bytes, data: bytes) -> bytes:
    return (
        struct.pack(">I", len(data))
        + tag
        + data
        + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    )


def _clamp_u8(val: float) -> int:
    if val <= 0.0:
        return 0
    if val >= 255.0:
        return 255
    return int(val)


def generate_wallpaper(output_dir: Path, width: int = 1440, height: int = 900) -> Path:
    images_dir = output_dir / "contents" / "images"
    images_dir.mkdir(parents=True, exist_ok=True)
    png_path = images_dir / "odyssey-light.png"

    inv_w = 1.0 / float(width - 1)
    inv_h = 1.0 / float(height - 1)
    sin = math.sin
    cos = math.cos
    exp = math.exp
    tau = math.pi * 2.0

    # Precompute vertical terms and shoreline contour so 1440x900 renders in ~1-2s.
    ny_list = [y * inv_h for y in range(height)]
    shore_list = [
        0.64 + 0.08 * sin(ny * 3.1 - 0.5) + 0.025 * cos(ny * 8.5)
        for ny in ny_list
    ]
    nx_list = [x * inv_w for x in range(width)]

    rows = bytearray()
    append = rows.append
    extend = rows.extend

    for y in range(height):
        ny = ny_list[y]
        shore_x = shore_list[y]
        append(0)  # PNG filter type 0
        line = bytearray(width * 3)
        idx = 0
        for x in range(width):
            nx = nx_list[x]
            dist = nx - shore_x  # < 0: ocean, >= 0: beach sand

            # Subtle water ripples & coastal texture
            ripple = sin((nx * 24.0 + ny * 10.0) * 1.4) * cos((ny * 18.0 - nx * 8.0) * 1.1)
            swell = sin(nx * tau * 3.2 + ny * 4.5)

            if dist < -0.02:
                # Deep cerulean left -> bright turquoise shallows approaching shoreline
                depth = min(1.0, max(0.0, -dist / 0.68))
                shallow = 1.0 - depth
                r = 12.0 + 96.0 * (shallow ** 1.7) + 7.0 * ripple
                g = 72.0 + 128.0 * (shallow ** 1.15) + 9.0 * ripple + 4.0 * swell
                b = 128.0 + 88.0 * (shallow ** 0.9) + 6.0 * ripple - 12.0 * (depth * ny)
            elif dist < 0.022:
                # Translucent teal surf & crisp white sea-foam band along coastline
                foam_t = exp(-((dist / 0.011) ** 2))
                foam_noise = 0.5 + 0.5 * sin(ny * 70.0 + nx * 90.0) * cos(ny * 43.0)
                foam = min(1.0, foam_t * (0.72 + 0.35 * foam_noise))
                sand_t = min(1.0, max(0.0, (dist + 0.02) / 0.042))
                base_r = 108.0 + 114.0 * sand_t
                base_g = 198.0 + 2.0 * (1.0 - sand_t) - 6.0 * sand_t
                base_b = 212.0 - 44.0 * sand_t
                r = base_r + (248.0 - base_r) * foam
                g = base_g + (250.0 - base_g) * foam
                b = base_b + (252.0 - base_b) * foam
            else:
                # Warm golden-peach coastal sand with soft dune shading
                sand_depth = min(1.0, dist / 0.36)
                grain = 0.5 + 0.5 * sin(nx * 190.0 + ny * 130.0)
                dune = sin(ny * 6.5 + nx * 11.0) * 0.5 + 0.5
                r = 224.0 + 18.0 * sand_depth - 6.0 * dune + 3.0 * grain
                g = 192.0 + 14.0 * sand_depth - 8.0 * dune + 2.0 * grain
                b = 162.0 + 8.0 * sand_depth - 10.0 * dune + 2.0 * grain

            line[idx] = _clamp_u8(r)
            line[idx + 1] = _clamp_u8(g)
            line[idx + 2] = _clamp_u8(b)
            idx += 3
        extend(line)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    idat = zlib.compress(bytes(rows), level=4)
    png_bytes = (
        b"\x89PNG\r\n\x1a\n"
        + _png_chunk(b"IHDR", ihdr)
        + _png_chunk(b"IDAT", idat)
        + _png_chunk(b"IEND", b"")
    )
    png_path.write_bytes(png_bytes)

    metadata = {
        "KPlugin": {
            "Id": "OdysseyLight",
            "Name": "Odyssey Light",
            "Authors": [{"Name": "Odyssey OS"}],
            "License": "GPL-3.0",
        }
    }
    (output_dir / "metadata.json").write_text(json.dumps(metadata, indent=2), encoding="utf-8")
    return png_path


def main() -> int:
    target = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("/usr/share/wallpapers/OdysseyLight")
    png_path = generate_wallpaper(target)
    print(f"Generated wallpaper: {png_path} ({png_path.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
