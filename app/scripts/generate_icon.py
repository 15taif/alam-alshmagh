#!/usr/bin/env python3
"""Generate the app icon with the Python standard library only.

Design: red-and-white checked diamond (the shmagh pattern) with a
black agal ring over it. Flat, no text. Customer app: white gallery
background. Admin app: dark background with a blue dot badge, so the
two apps are easy to tell apart on the home screen.
PNGs are binary and generated in CI into ios/ and android/.

Usage: python3 scripts/generate_icon.py [project_root] [customer|admin]
"""

import json
import math
import struct
import sys
import zlib
from pathlib import Path


def png_bytes(size, pixel):
    rows = []
    for y in range(size):
        row = bytearray([0])
        for x in range(size):
            row += bytes(pixel(x, y, size))
        rows.append(bytes(row))
    raw = b"".join(rows)

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(raw, 9))
        + chunk(b"IEND", b"")
    )


VARIANT = "customer"


def icon_pixel(x, y, size):
    cx, cy = (x - size / 2) / size, (y - size / 2) / size
    # Checked diamond (rotated square).
    diamond = abs(cx) + abs(cy) < 0.34
    if diamond:
        cell = 0.085
        check = (math.floor((cx + cy) / cell) + math.floor((cx - cy) / cell)) % 2
        base = (178, 34, 52, 255) if check else (255, 255, 255, 255)
    else:
        base = (29, 29, 31, 255) if VARIANT == "admin" else (255, 255, 255, 255)
    # Black agal: ring near the top of the diamond.
    ring_r = math.hypot(cx, cy + 0.10)
    if 0.20 < ring_r < 0.255 and cy < 0.08:
        return (255, 255, 255, 255) if VARIANT == "admin" else (29, 29, 31, 255)
    # Admin badge: blue dot, bottom corner.
    if VARIANT == "admin" and math.hypot(cx - 0.30, cy - 0.30) < 0.11:
        return (0, 113, 227, 255)
    return base


def write_png(path, size):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(png_bytes(size, icon_pixel))


def main():
    global VARIANT
    root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).parent.parent
    if len(sys.argv) > 2:
        VARIANT = sys.argv[2]

    ios_dir = root / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    if ios_dir.exists():
        contents = json.loads((ios_dir / "Contents.json").read_text())
        for image in contents.get("images", []):
            filename = image.get("filename")
            if not filename:
                continue
            points = float(image["size"].split("x")[0])
            scale = int(image["scale"].replace("x", ""))
            write_png(ios_dir / filename, int(points * scale))
        print("iOS icons written.")

    android_res = root / "android/app/src/main/res"
    sizes = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    for density, size in sizes.items():
        folder = android_res / f"mipmap-{density}"
        if folder.exists():
            write_png(folder / "ic_launcher.png", size)
    print("Android icons written.")


if __name__ == "__main__":
    main()
