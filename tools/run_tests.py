#!/usr/bin/env python3
"""
Cross-platform automated QA orchestrator for Project Star Squad (Godot 4 / GDScript).

Executes four gated QA stages in order and saves raw logs under .qa_logs/:
  1. Data & Schema Gate        : python tools/validate_data.py --data-dir data --strict
  2. Godot Import Refresh      : <godot> --headless --path . --import
  3. GDScript Unit/Integ Gate  : <godot> --headless --path . --script res://tests/test_runner.gd
  4. Main Scene Smoke Test     : <godot> --headless --path . --quit-after 30 res://scenes/main.tscn

Exit codes:
  0 - All executed gates passed with 0 errors and valid QA_SUMMARY
  1 - One or more gates failed, timed out, or logged engine/script errors
  2 - Godot 4 executable could not be located (never a false pass)
"""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
LOGS_DIR = ROOT_DIR / ".qa_logs"

QA_SUMMARY_RE = re.compile(r"QA_SUMMARY:\s*passed=(\d+)\s+failed=(\d+)\s+suites=(\d+)")

ENGINE_ERROR_PATTERNS: list[tuple[str, re.Pattern[str]]] = [
    ("SCRIPT ERROR", re.compile(r"SCRIPT ERROR", re.IGNORECASE)),
    ("Parse Error:", re.compile(r"Parse Error:", re.IGNORECASE)),
    ("ERROR:", re.compile(r"(?:^|\s)ERROR:", re.MULTILINE)),
    ("Orphan/Leak", re.compile(r"(orphan node|ObjectDB instances leaked|Leaked instance)", re.IGNORECASE)),
]


def find_godot_executable(cli_godot: str | None) -> Path | None:
    """Locate a Godot 4 executable via --godot, GODOT_BIN, PATH, or standard install folders."""
    # 1. Explicit CLI flag
    if cli_godot:
        p = Path(cli_godot).expanduser()
        if p.is_file():
            return p.resolve()
        resolved = shutil.which(cli_godot)
        if resolved:
            return Path(resolved).resolve()
        return None

    # 2. GODOT_BIN environment variable
    env_bin = os.environ.get("GODOT_BIN", "").strip()
    if env_bin:
        p = Path(env_bin).expanduser()
        if p.is_file():
            return p.resolve()
        resolved = shutil.which(env_bin)
        if resolved:
            return Path(resolved).resolve()

    # 3. Standard command names on PATH
    for name in ("godot4", "godot"):
        resolved = shutil.which(name)
        if resolved:
            return Path(resolved).resolve()

    # 4. Windows PATH scan + common local folders (preferring *_console.exe for reliable stdio)
    if os.name == "nt":
        search_dirs: list[Path] = []
        for entry in os.environ.get("PATH", "").split(os.pathsep):
            if entry.strip():
                search_dirs.append(Path(entry.strip()))

        user_profile = Path(os.environ.get("USERPROFILE", str(Path.home())))
        for candidate_dir in (
            Path("D:/Godot"),
            Path("C:/Godot"),
            Path("C:/Tools/Godot"),
            Path(os.environ.get("ProgramFiles", "C:/Program Files")) / "Godot",
            Path(os.environ.get("LOCALAPPDATA", str(user_profile / "AppData/Local"))) / "Godot",
            user_profile / "Downloads",
            user_profile / "scoop/shims",
        ):
            if candidate_dir.is_dir():
                search_dirs.append(candidate_dir)

        console_matches: list[Path] = []
        gui_matches: list[Path] = []
        seen: set[Path] = set()
        for folder in search_dirs:
            if not folder.is_dir():
                continue
            try:
                for exe in folder.glob("Godot_v4*.exe"):
                    rp = exe.resolve()
                    if rp in seen:
                        continue
                    seen.add(rp)
                    if exe.name.lower().endswith("_console.exe"):
                        console_matches.append(rp)
                    else:
                        gui_matches.append(rp)
            except OSError:
                continue

        if console_matches:
            console_matches.sort(reverse=True)
            return console_matches[0]
        if gui_matches:
            gui_matches.sort(reverse=True)
            return gui_matches[0]

    return None


def detect_engine_errors(output: str) -> list[str]:
    """Return matching error/leak lines found in Godot stdout/stderr."""
    hits: list[str] = []
    for line in output.splitlines():
        for label, pattern in ENGINE_ERROR_PATTERNS:
            if pattern.search(line):
                hits.append(f"[{label}] {line.strip()}")
                break
    return hits


def run_stage(
    stage_name: str,
    log_filename: str,
    cmd: list[str],
    timeout_sec: int,
) -> tuple[int, str, float, bool]:
    """Execute one subprocess gate with timeout watchdog and write raw output to .qa_logs/."""
    LOGS_DIR.mkdir(parents=True, exist_ok=True)
    log_path = LOGS_DIR / log_filename
    start = time.monotonic()
    timed_out = False
    returncode = 1
    combined_output = ""

    try:
        proc = subprocess.run(
            cmd,
            cwd=str(ROOT_DIR),
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout_sec,
            check=False,
        )
        returncode = proc.returncode
        combined_output = proc.stdout or ""
    except subprocess.TimeoutExpired as exc:
        timed_out = True
        partial = exc.stdout
        if isinstance(partial, bytes):
            partial = partial.decode("utf-8", errors="replace")
        combined_output = (partial or "") + f"\n[TIMEOUT] {stage_name} exceeded {timeout_sec}s watchdog.\n"
    except OSError as exc:
        combined_output = f"[OS_ERROR] Failed to launch {cmd[0]}: {exc}\n"

    elapsed = time.monotonic() - start
    header = (
        f"# Stage: {stage_name}\n"
        f"# Command: {' '.join(cmd)}\n"
        f"# ExitCode: {returncode} (timed_out={timed_out}, elapsed={elapsed:.2f}s)\n"
        f"{'-' * 72}\n"
    )
    log_path.write_text(header + combined_output, encoding="utf-8")
    return returncode, combined_output, elapsed, timed_out


def main() -> int:
    parser = argparse.ArgumentParser(description="Run Project Star Squad automated 4-gate QA suite.")
    parser.add_argument("--godot", type=str, default=None, help="Explicit path to Godot 4 executable.")
    parser.add_argument("--skip-smoke", action="store_true", help="Skip Gate 4 (main.tscn headless smoke test).")
    parser.add_argument("--timeout", type=int, default=90, help="Per-stage timeout in seconds (default: 90).")
    args = parser.parse_args()

    print("=== Project Star Squad Automated QA Suite ===")

    godot_exe = find_godot_executable(args.godot)
    if godot_exe is None:
        print(
            "\n[BLOCKED] Could not locate a Godot 4 executable.\n"
            "Provide it using one of:\n"
            "  - CLI flag   : python tools/run_tests.py --godot \"D:\\Godot\\Godot_v4.x_console.exe\"\n"
            "  - Env var    : $env:GODOT_BIN = \"D:\\Godot\\Godot_v4.x_console.exe\"\n"
            "  - System PATH: add `godot` / `godot4` / `Godot_v4*_console.exe` to PATH\n"
            "\nExiting with code 2 (unverified)."
        )
        return 2

    print(f"Workspace  : {ROOT_DIR}")
    print(f"Godot 4    : {godot_exe}")
    print(f"Logs dir   : {LOGS_DIR}")
    print(f"Timeout    : {args.timeout}s per stage\n")

    # ------------------------------------------------------------------
    # Gate 1: Data & Schema Validation
    # ------------------------------------------------------------------
    rc1, out1, dt1, to1 = run_stage(
        "Gate 1: Data & Schema Validation",
        "gate1_validate_data.log",
        [sys.executable, "tools/validate_data.py", "--data-dir", "data", "--strict"],
        args.timeout,
    )
    if to1 or rc1 != 0:
        print(f"[FAIL] Gate 1: Data & Schema Validation ({dt1:.2f}s, exit={rc1})")
        print(out1.strip())
        return 1
    print(f"[PASS] Gate 1: Data & Schema Validation ({dt1:.2f}s)")

    # ------------------------------------------------------------------
    # Gate 1b: Localization Catalog & Static UI Validation
    # ------------------------------------------------------------------
    rc1b, out1b, dt1b, to1b = run_stage(
        "Gate 1b: Localization Validation",
        "gate1b_validate_localization.log",
        [sys.executable, "tools/validate_localization.py", "--strict"],
        args.timeout,
    )
    if to1b or rc1b != 0:
        print(f"[FAIL] Gate 1b: Localization Validation ({dt1b:.2f}s, exit={rc1b})")
        print(out1b.strip())
        return 1
    print(f"[PASS] Gate 1b: Localization Validation ({dt1b:.2f}s)")

    # ------------------------------------------------------------------
    # Gate 1c: Tutorial Voice-Over Validation
    # ------------------------------------------------------------------
    rc1c, out1c, dt1c, to1c = run_stage(
        "Gate 1c: Tutorial VO Validation",
        "gate1c_validate_vo.log",
        [sys.executable, "tools/validate_vo.py", "--strict-hashes"],
        args.timeout,
    )
    if to1c or rc1c != 0:
        print(f"[FAIL] Gate 1c: Tutorial VO Validation ({dt1c:.2f}s, exit={rc1c})")
        print(out1c.strip())
        return 1
    print(f"[PASS] Gate 1c: Tutorial VO Validation ({dt1c:.2f}s)")

    # ------------------------------------------------------------------
    # Gate 2: Godot Import Refresh
    # ------------------------------------------------------------------
    rc2, out2, dt2, to2 = run_stage(
        "Gate 2: Godot Import Refresh",
        "gate2_godot_import.log",
        [str(godot_exe), "--headless", "--path", ".", "--import"],
        args.timeout,
    )
    errs2 = detect_engine_errors(out2)
    if to2 or rc2 != 0 or errs2:
        print(f"[FAIL] Gate 2: Godot Import Refresh ({dt2:.2f}s, exit={rc2}, errors={len(errs2)})")
        for line in errs2[:10]:
            print(f"  {line}")
        print(f"  See full log: {LOGS_DIR / 'gate2_godot_import.log'}")
        return 1
    print(f"[PASS] Gate 2: Godot Import Refresh ({dt2:.2f}s)")

    # ------------------------------------------------------------------
    # Gate 3: GDScript Unit & Integration Tests
    # ------------------------------------------------------------------
    rc3, out3, dt3, to3 = run_stage(
        "Gate 3: GDScript Unit & Integration Tests",
        "gate3_gdscript_tests.log",
        [str(godot_exe), "--headless", "--path", ".", "--script", "res://tests/test_runner.gd"],
        args.timeout,
    )
    errs3 = detect_engine_errors(out3)
    summary_match = QA_SUMMARY_RE.search(out3)
    passed = int(summary_match.group(1)) if summary_match else 0
    failed = int(summary_match.group(2)) if summary_match else -1
    suites = int(summary_match.group(3)) if summary_match else 0

    gate3_failed = to3 or rc3 != 0 or summary_match is None or failed > 0 or passed <= 0 or bool(errs3)
    if gate3_failed:
        print(f"[FAIL] Gate 3: GDScript Unit & Integration Tests ({dt3:.2f}s, exit={rc3})")
        if summary_match:
            print(f"  {summary_match.group(0)}")
        else:
            print("  Missing QA_SUMMARY line in runner output!")
        for line in out3.splitlines():
            if line.strip().startswith("[FAIL]"):
                print(f"  {line.strip()}")
        for line in errs3[:10]:
            print(f"  {line}")
        print(f"  See full log: {LOGS_DIR / 'gate3_gdscript_tests.log'}")
        return 1
    print(f"[PASS] Gate 3: GDScript Unit & Integration Tests ({dt3:.2f}s) -> {summary_match.group(0)}")

    # ------------------------------------------------------------------
    # Gate 4: Main Scene Smoke Test
    # ------------------------------------------------------------------
    if args.skip_smoke:
        print("[SKIP] Gate 4: Main Scene Smoke Test (--skip-smoke)")
    else:
        rc4, out4, dt4, to4 = run_stage(
            "Gate 4: Main Scene Smoke Test",
            "gate4_main_scene_smoke.log",
            [str(godot_exe), "--headless", "--path", ".", "--quit-after", "30", "res://scenes/main.tscn"],
            args.timeout,
        )
        errs4 = detect_engine_errors(out4)
        if to4 or rc4 != 0 or errs4:
            print(f"[FAIL] Gate 4: Main Scene Smoke Test ({dt4:.2f}s, exit={rc4}, errors={len(errs4)})")
            for line in errs4[:10]:
                print(f"  {line}")
            print(f"  See full log: {LOGS_DIR / 'gate4_main_scene_smoke.log'}")
            return 1
        print(f"[PASS] Gate 4: Main Scene Smoke Test ({dt4:.2f}s)")

    print("\nALL QA GATES PASSED.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
