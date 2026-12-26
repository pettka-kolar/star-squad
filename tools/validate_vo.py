#!/usr/bin/env python3
"""
Voice-Over Integrity Validator for Project Star Squad.

Checks both Priority 1 (tutorial VO, 22 clips) and Priority 2 (challenge result VO, 30 clips):
  1. Manifest exists and covers every expected (locale, cue_id) pair (52 clips total).
  2. Every cue has exactly ONE non-empty (>256 bytes) audio file (.ogg, .mp3, or .wav) on disk
     (reports format-priority collisions if multiple sibling extensions exist).
  3. Compares live localization/en.po and localization/cs.po SHA-256 text hashes against each manifest.
     Emits warnings by default; fails with exit code 1 under --strict-hashes.
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT_DIR / "tools"))

from generate_tutorial_vo import (  # noqa: E402
    LOC_DIR,
    LOCALES,
    MANIFEST_PATH,
    TUTORIAL_STEPS,
    VO_DIR,
    compute_hash,
    parse_po_messages,
)
from generate_challenge_vo import (  # noqa: E402
    CHALLENGE_MANIFEST_PATH,
    CHALLENGE_VO_CUES,
    compute_bark_hash,
)


def _check_audio_files(
    loc: str,
    cue_id: str,
    label: str,
    errors: list[str],
) -> None:
    matches: list[Path] = []
    for ext in (".ogg", ".mp3", ".wav"):
        cand = VO_DIR / loc / f"{cue_id}{ext}"
        if cand.is_file():
            matches.append(cand)
    if not matches:
        errors.append(f"Missing audio file for {label} ({loc}:{cue_id}) under assets/audio/vo/{loc}/")
        return
    if len(matches) > 1:
        names = ", ".join(m.name for m in matches)
        errors.append(f"Format collision for {label} ({loc}:{cue_id}): multiple files exist ({names})")
        return
    if matches[0].stat().st_size <= 256:
        errors.append(f"Empty/corrupt audio file for {label} ({loc}:{cue_id}): {matches[0].name} ({matches[0].stat().st_size} bytes)")


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate EN & CS tutorial and challenge result VO manifests and files.")
    parser.add_argument(
        "--strict-hashes",
        action="store_true",
        help="Treat stale PO-to-VO text SHA-256 mismatches as errors instead of warnings.",
    )
    args = parser.parse_args()

    print("=== Project Star Squad Voice-Over Validation ===")
    po_catalogs = {loc: parse_po_messages(LOC_DIR / f"{loc}.po") for loc in LOCALES}
    errors: list[str] = []
    warnings: list[str] = []

    # --- Priority 1: Tutorial VO (22 clips) ---
    if not MANIFEST_PATH.is_file():
        errors.append(f"Missing tutorial manifest: {MANIFEST_PATH}")
        tut_provider = "missing"
    else:
        tut_manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
        tut_provider = str(tut_manifest.get("provider", "unknown"))
        tut_by_key = {
            (str(e.get("locale", "")), str(e.get("step_id", ""))): e
            for e in tut_manifest.get("entries", [])
        }
        for loc in LOCALES:
            po_msgs = po_catalogs[loc]
            for step in TUTORIAL_STEPS:
                sid = step["step_id"]
                entry = tut_by_key.get((loc, sid))
                if entry is None:
                    errors.append(f"Missing tutorial manifest entry for {loc}:{sid}")
                    continue
                _check_audio_files(loc, sid, "tutorial", errors)
                title = po_msgs.get(("", step["title_key"]), "")
                body = po_msgs.get(("", step["body_key"]), "")
                live_hash = compute_hash(title, body)
                if str(entry.get("text_sha256", "")) != live_hash:
                    msg = f"Stale tutorial VO hash for {loc}:{sid} (re-run python tools/generate_tutorial_vo.py)"
                    if args.strict_hashes:
                        errors.append(msg)
                    else:
                        warnings.append(msg)

    # --- Priority 2: Challenge Result Comic VO (base + optional variants) ---
    ch_total_files = 0
    if not CHALLENGE_MANIFEST_PATH.is_file():
        errors.append(f"Missing challenge VO manifest: {CHALLENGE_MANIFEST_PATH}")
        ch_provider = "missing"
    else:
        ch_manifest = json.loads(CHALLENGE_MANIFEST_PATH.read_text(encoding="utf-8"))
        ch_provider = str(ch_manifest.get("provider", "unknown"))
        ch_by_key = {
            (str(e.get("locale", "")), str(e.get("cue_id", ""))): e
            for e in ch_manifest.get("entries", [])
        }
        for loc in LOCALES:
            po_msgs = po_catalogs[loc]
            for cue in CHALLENGE_VO_CUES:
                cid = cue["cue_id"]
                entry = ch_by_key.get((loc, cid))
                if entry is None:
                    errors.append(f"Missing challenge manifest entry for {loc}:{cid}")
                    continue
                _check_audio_files(loc, cid, "challenge_result", errors)
                ch_total_files += 1
                variants = entry.get("variants", [])
                if isinstance(variants, list):
                    for var in variants:
                        stem = str(var.get("cue_file_stem", ""))
                        if stem and stem != cid:
                            _check_audio_files(loc, stem, "challenge_result_variant", errors)
                            ch_total_files += 1
                raw_text = po_msgs.get(("", cue["po_key"]), "")
                live_hash = compute_bark_hash(raw_text)
                if str(entry.get("text_sha256", "")) != live_hash:
                    msg = f"Stale challenge VO hash for {loc}:{cid} (re-run python tools/generate_challenge_vo.py)"
                    if args.strict_hashes:
                        errors.append(msg)
                    else:
                        warnings.append(msg)

    tut_expected = len(TUTORIAL_STEPS) * len(LOCALES)
    ch_expected = ch_total_files if ch_total_files > 0 else len(CHALLENGE_VO_CUES) * len(LOCALES)
    total_expected = tut_expected + ch_expected

    print(f"Tutorial    : {MANIFEST_PATH.relative_to(ROOT_DIR)} (provider={tut_provider}, expected={tut_expected})")
    print(f"Challenges  : {CHALLENGE_MANIFEST_PATH.relative_to(ROOT_DIR)} (provider={ch_provider}, expected={ch_expected})")
    print(f"Total clips : {total_expected}")
    print(f"Errors      : {len(errors)}")
    print(f"Warnings    : {len(warnings)}")

    for w in warnings:
        print(f"  WARN  {w}")
    for e in errors:
        print(f"  FAIL  {e}")

    if errors:
        return 1
    print(f"\nPASS: All {total_expected} EN & CS VO files verified ({tut_expected} tutorial + {ch_expected} challenge results).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
