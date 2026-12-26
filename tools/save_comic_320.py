#!/usr/bin/env python3
"""Center-crop and downscale generated comic images to exact 320x320 PNG files."""
from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image


def save_320_png(src_path: str, dst_path: str) -> None:
    src = Path(src_path)
    dst = Path(dst_path)
    dst.parent.mkdir(parents=True, exist_ok=True)
    with Image.open(src) as img:
        img = img.convert("RGB")
        w, h = img.size
        side = min(w, h)
        left = (w - side) // 2
        top = (h - side) // 2
        cropped = img.crop((left, top, left + side, top + side))
        resized = cropped.resize((320, 320), Image.Resampling.LANCZOS)
        resized.save(dst, format="PNG", optimize=True)
        print(f"Saved {dst} ({resized.size[0]}x{resized.size[1]}, {dst.stat().st_size} bytes)")


def main() -> int:
    if len(sys.argv) < 3 or len(sys.argv) % 2 != 1:
        print("Usage: python tools/save_comic_320.py <src1> <dst1> [<src2> <dst2> ...]")
        return 1
    for i in range(1, len(sys.argv), 2):
        save_320_png(sys.argv[i], sys.argv[i + 1])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
