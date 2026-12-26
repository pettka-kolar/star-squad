#!/usr/bin/env python3
"""
Optimize comic PNG import settings for dual Desktop & Web (HTML5 / WebGL 2.0) builds.

Updates ONLY assets/comics/**/*.png.import to use Lossy WebP compression
(compress/mode=1, compress/lossy_quality=0.82 by default). Keeps icons, portraits,
and seamless hex textures lossless, and preserves all source PNGs and UIDs.
"""
from __future__ import annotations

import argparse
import re
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
COMICS_DIR = ROOT_DIR / "assets" / "comics"


def optimize_import_file(path: Path, quality: float, dry_run: bool) -> bool:
    text = path.read_text(encoding="utf-8")
    new_text = text

    mode_re = re.compile(r"^compress/mode=\d+$", re.MULTILINE)
    qual_re = re.compile(r"^compress/lossy_quality=[0-9.]+$", re.MULTILINE)
    qual_str = f"{quality:.2f}".rstrip("0").rstrip(".")
    if "." not in qual_str:
        qual_str += ".0"

    if mode_re.search(new_text):
        new_text = mode_re.sub("compress/mode=1", new_text)
    if qual_re.search(new_text):
        new_text = qual_re.sub(f"compress/lossy_quality={qual_str}", new_text)

    if new_text == text:
        return False
    if not dry_run:
        path.write_text(new_text, encoding="utf-8", newline="\n")
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description="Set Lossy WebP import settings on assets/comics/**/*.png.import")
    parser.add_argument("--quality", type=float, default=0.82, help="Lossy WebP quality (0.1 - 1.0, default 0.82)")
    parser.add_argument("--dry-run", action="store_true", help="Report changes without modifying files")
    args = parser.parse_args()

    if not COMICS_DIR.is_dir():
        print(f"ERROR: Comics directory not found: {COMICS_DIR}")
        return 1

    quality = max(0.1, min(1.0, args.quality))
    import_files = sorted(COMICS_DIR.rglob("*.png.import"))
    updated = 0
    unchanged = 0
    for imp in import_files:
        if optimize_import_file(imp, quality, args.dry_run):
            updated += 1
        else:
            unchanged += 1

    mode_label = "DRY RUN" if args.dry_run else "UPDATED"
    print(f"=== Comic Import Web Optimization ({mode_label}) ===")
    print(f"Directory : {COMICS_DIR}")
    print(f"Settings  : compress/mode=1 (Lossy), compress/lossy_quality={quality:.2f}")
    print(f"Total     : {len(import_files)} | Updated: {updated} | Unchanged: {unchanged}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
