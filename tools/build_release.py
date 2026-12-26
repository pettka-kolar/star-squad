#!/usr/bin/env python3
"""
Release Builder for Project Star Squad (Desktop & Web HTML5 / WebGL 2.0).

Usage:
  python tools/build_release.py --target windows|linux|desktop|web|all [--godot <path>] [--skip-tests] [--no-zip]

Exit codes:
  0 = all requested targets exported & passed size audit
  1 = build/export/size-limit/test failure
  2 = one or more requested targets skipped due to missing matching Godot export templates
"""
from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
BUILDS_DIR = ROOT_DIR / "builds"

WARN_SIZE_MB = 150.0
WEB_FAIL_SIZE_MB = 200.0

TARGETS = {
    "windows": {
        "preset": "Windows Desktop",
        "out_dir": BUILDS_DIR / "windows",
        "out_file": BUILDS_DIR / "windows" / "ProjectStarSquad.exe",
        "template_file": "windows_release_x86_64.exe",
        "zip_name": "ProjectStarSquad_Windows.zip",
    },
    "linux": {
        "preset": "Linux Desktop",
        "out_dir": BUILDS_DIR / "linux",
        "out_file": BUILDS_DIR / "linux" / "ProjectStarSquad.x86_64",
        "template_file": "linux_release.x86_64",
        "zip_name": "ProjectStarSquad_Linux.zip",
    },
    "web": {
        "preset": "Web",
        "out_dir": BUILDS_DIR / "web",
        "out_file": BUILDS_DIR / "web" / "index.html",
        "template_file": "web_nothreads_release.zip",
        "zip_name": "ProjectStarSquad_Web.zip",
    },
}


def find_godot(explicit: str | None) -> Path | None:
    if explicit:
        p = Path(explicit)
        return p if p.is_file() else None
    env_bin = os.environ.get("GODOT_BIN", "").strip()
    if env_bin and Path(env_bin).is_file():
        return Path(env_bin)
    for name in ("godot4", "godot", "Godot_v4.7.2-stable_win64_console.exe"):
        found = shutil.which(name)
        if found:
            return Path(found)
    win_candidates = [
        Path(r"D:\Godot\Godot_v4.7.2-stable_win64_console.exe"),
        Path(r"D:\Godot\Godot_v4.7.2-stable_win64.exe"),
    ]
    for cand in win_candidates:
        if cand.is_file():
            return cand
    return None


def get_godot_version_tag(godot_bin: Path) -> str:
    res = subprocess.run([str(godot_bin), "--version"], capture_output=True, text=True, check=False)
    out = (res.stdout or res.stderr).strip()
    m = re.match(r"^(\d+\.\d+(?:\.\d+)?\.(?:stable|rc\d+|beta\d+|alpha\d+|dev\d*))", out)
    return m.group(1) if m else out.split(".")[0]


def get_templates_root() -> Path:
    if sys.platform == "win32":
        appdata = os.environ.get("APPDATA", "")
        return Path(appdata) / "Godot" / "export_templates"
    if sys.platform == "darwin":
        return Path.home() / "Library" / "Application Support" / "Godot" / "export_templates"
    return Path.home() / ".local" / "share" / "godot" / "export_templates"


def dir_size_bytes(path: Path) -> int:
    total = 0
    for f in path.rglob("*"):
        if f.is_file():
            total += f.stat().st_size
    return total


def zip_directory(src_dir: Path, zip_path: Path) -> None:
    if zip_path.exists():
        zip_path.unlink()
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for item in sorted(src_dir.rglob("*")):
            if item.is_file():
                zf.write(item, arcname=item.relative_to(src_dir).as_posix())


def expand_targets(target_arg: str) -> list[str]:
    if target_arg == "all":
        return ["windows", "linux", "web"]
    if target_arg == "desktop":
        return ["windows", "linux"]
    return [target_arg]


def main() -> int:
    parser = argparse.ArgumentParser(description="Build Desktop and Web releases for Project Star Squad.")
    parser.add_argument("--target", choices=["windows", "linux", "desktop", "web", "all"], default="all")
    parser.add_argument("--godot", default=None, help="Explicit path to Godot 4 executable")
    parser.add_argument("--skip-tests", action="store_true", help="Skip running tools/run_tests.py before exporting")
    parser.add_argument("--no-zip", action="store_true", help="Skip creating ZIP archives under builds/")
    args = parser.parse_args()

    godot_bin = find_godot(args.godot)
    if godot_bin is None:
        print("ERROR: Godot 4 binary not found. Pass --godot <path> or set GODOT_BIN.")
        return 2

    ver_tag = get_godot_version_tag(godot_bin)
    templates_dir = get_templates_root() / ver_tag
    print("=== Project Star Squad Release Builder ===")
    print(f"Godot      : {godot_bin} ({ver_tag})")
    print(f"Templates  : {templates_dir}")
    print(f"Targets    : {', '.join(expand_targets(args.target))}")

    if not args.skip_tests:
        print("\n--- Running QA Suite ---")
        qa_res = subprocess.run([sys.executable, str(ROOT_DIR / "tools" / "run_tests.py")], cwd=ROOT_DIR, check=False)
        if qa_res.returncode != 0:
            print(f"ERROR: QA suite failed (exit {qa_res.returncode}). Aborting export.")
            return 1

    BUILDS_DIR.mkdir(parents=True, exist_ok=True)
    missing_templates: list[str] = []
    failed_targets: list[str] = []
    succeeded_targets: list[str] = []

    for tname in expand_targets(args.target):
        cfg = TARGETS[tname]
        tpl_path = templates_dir / cfg["template_file"]
        print(f"\n--- Target: {tname} ({cfg['preset']}) ---")
        if not tpl_path.is_file():
            print(f"[MISSING TEMPLATE] {tpl_path}")
            print(
                f"  Install Godot {ver_tag} Export Templates via Editor -> Manage Export Templates,\n"
                f"  or place '{cfg['template_file']}' in: {templates_dir}"
            )
            missing_templates.append(tname)
            continue

        out_dir: Path = cfg["out_dir"]
        if out_dir.exists():
            shutil.rmtree(out_dir)
        out_dir.mkdir(parents=True, exist_ok=True)

        cmd = [
            str(godot_bin),
            "--headless",
            "--path", str(ROOT_DIR),
            "--export-release", cfg["preset"],
            str(cfg["out_file"]),
        ]
        print(f"Running: {' '.join(cmd)}")
        exp_res = subprocess.run(cmd, cwd=ROOT_DIR, check=False)
        if exp_res.returncode != 0 or not cfg["out_file"].is_file():
            print(f"[FAIL] Export failed for {tname} (exit {exp_res.returncode})")
            failed_targets.append(tname)
            continue

        size_bytes = dir_size_bytes(out_dir)
        size_mb = size_bytes / (1024.0 * 1024.0)
        print(f"[OK] Exported {cfg['out_file']} | Total dir size: {size_mb:.2f} MB")

        if tname == "web" and size_mb > WEB_FAIL_SIZE_MB:
            print(f"[FAIL] Web build exceeds itch.io {WEB_FAIL_SIZE_MB:.0f} MB limit ({size_mb:.2f} MB)!")
            failed_targets.append(tname)
            continue
        if size_mb > WARN_SIZE_MB:
            print(f"[WARN] Build size {size_mb:.2f} MB exceeds {WARN_SIZE_MB:.0f} MB warning threshold.")

        if not args.no_zip:
            zip_path = BUILDS_DIR / cfg["zip_name"]
            zip_directory(out_dir, zip_path)
            zip_mb = zip_path.stat().st_size / (1024.0 * 1024.0)
            print(f"[ZIP] {zip_path} ({zip_mb:.2f} MB)")

        succeeded_targets.append(tname)

    print("\n=== Export Summary ===")
    print(f"Succeeded         : {', '.join(succeeded_targets) if succeeded_targets else 'none'}")
    print(f"Failed            : {', '.join(failed_targets) if failed_targets else 'none'}")
    print(f"Missing templates : {', '.join(missing_templates) if missing_templates else 'none'}")

    if failed_targets:
        return 1
    if missing_templates:
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
