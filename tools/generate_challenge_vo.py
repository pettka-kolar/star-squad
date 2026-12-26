#!/usr/bin/env python3
"""
Multi-provider English (en) & Czech (cs) Challenge Result Comic Voice-Over generator
for Project Star Squad (Priority 2: 15 panel archetypes x 2 locales = 30 clips).

Reads exact comic.vo.<panel_id> strings directly from localization/en.po and localization/cs.po,
outputs:
  - localization/challenge_vo_manifest.json
  - localization/challenge_vo_script.csv
  - assets/audio/vo/<locale>/comic_<panel_id>.<mp3|wav>

Providers:
  - edge (default) : Free Microsoft Neural TTS via edge-tts (.mp3, Godot-native)
  - elevenlabs     : Optional studio upgrade via ELEVENLABS_API_KEY + VO_VOICE_* env vars (.mp3)
  - placeholder    : Zero-dependency offline cartoon radio-comms synthesizer (.wav)
"""
from __future__ import annotations

import argparse
import asyncio
import csv
import hashlib
import json
import sys
from pathlib import Path
from typing import Any

ROOT_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT_DIR / "tools"))

from generate_tutorial_vo import (  # noqa: E402
    EDGE_CAST,
    LOC_DIR,
    LOCALES,
    VO_DIR,
    clean_for_speech,
    parse_po_messages,
    remove_sibling_audio,
    synth_edge,
    synth_elevenlabs,
    synth_placeholder_wav,
)

CHALLENGE_MANIFEST_PATH = LOC_DIR / "challenge_vo_manifest.json"
CHALLENGE_CSV_PATH = LOC_DIR / "challenge_vo_script.csv"

CHALLENGE_VO_CUES: list[dict[str, str]] = [
    {
        "panel_id": "combat_success",
        "cue_id": "comic_combat_success",
        "po_key": "comic.vo.combat_success",
        "speaker_id": "rex",
        "character_key": "assault_rex",
        "gender": "m",
        "voice_direction": "Bold, victorious frontline punch-through callout",
    },
    {
        "panel_id": "combat_fail",
        "cue_id": "comic_combat_fail",
        "po_key": "comic.vo.combat_fail",
        "speaker_id": "rex",
        "character_key": "assault_rex",
        "gender": "m",
        "voice_direction": "Surprised bounce-back, upbeat determined grit",
    },
    {
        "panel_id": "sniper_success",
        "cue_id": "comic_sniper_success",
        "po_key": "comic.vo.sniper_success",
        "speaker_id": "nova",
        "character_key": "sniper_nova",
        "gender": "f",
        "voice_direction": "Crisp, playful sharpshooter celebrating a bullseye",
    },
    {
        "panel_id": "sniper_fail",
        "cue_id": "comic_sniper_fail",
        "po_key": "comic.vo.sniper_fail",
        "speaker_id": "nova",
        "character_key": "sniper_nova",
        "gender": "f",
        "voice_direction": "Light-hearted recalibration after a ricochet",
    },
    {
        "panel_id": "agile_success",
        "cue_id": "comic_agile_success",
        "po_key": "comic.vo.agile_success",
        "speaker_id": "nova",
        "character_key": "sniper_nova",
        "gender": "f",
        "voice_direction": "Breezy, stylish acrobatic cheer",
    },
    {
        "panel_id": "agile_fail",
        "cue_id": "comic_agile_fail",
        "po_key": "comic.vo.agile_fail",
        "speaker_id": "nova",
        "character_key": "sniper_nova",
        "gender": "f",
        "voice_direction": "Goofy cartoon slip with upbeat laugh",
    },
    {
        "panel_id": "tech_success",
        "cue_id": "comic_tech_success",
        "po_key": "comic.vo.tech_success",
        "speaker_id": "pip",
        "character_key": "tech_pip",
        "gender": "m",
        "voice_direction": "Excited young engineer pulling off a slick hack",
    },
    {
        "panel_id": "tech_fail",
        "cue_id": "comic_tech_fail",
        "po_key": "comic.vo.tech_fail",
        "speaker_id": "pip",
        "character_key": "tech_pip",
        "gender": "m",
        "voice_direction": "Sparky cartoon fizzle, eager curiosity",
    },
    {
        "panel_id": "diplomacy_success",
        "cue_id": "comic_diplomacy_success",
        "po_key": "comic.vo.diplomacy_success",
        "speaker_id": "vega",
        "character_key": "pilot_vega",
        "gender": "f",
        "voice_direction": "Warm, thrilled commander celebrating friendly contact",
    },
    {
        "panel_id": "diplomacy_fail",
        "cue_id": "comic_diplomacy_fail",
        "po_key": "comic.vo.diplomacy_fail",
        "speaker_id": "vega",
        "character_key": "pilot_vega",
        "gender": "f",
        "voice_direction": "Playful oops after scrambled translator beep",
    },
    {
        "panel_id": "loot_success",
        "cue_id": "comic_loot_success",
        "po_key": "comic.vo.loot_success",
        "speaker_id": "pip",
        "character_key": "tech_pip",
        "gender": "m",
        "voice_direction": "Delighted treasure-chest jackpot cheer",
    },
    {
        "panel_id": "loot_fail",
        "cue_id": "comic_loot_fail",
        "po_key": "comic.vo.loot_fail",
        "speaker_id": "pip",
        "character_key": "tech_pip",
        "gender": "m",
        "voice_direction": "Cheeky static-zap surprise, ready to retry",
    },
    {
        "panel_id": "objective_success",
        "cue_id": "comic_objective_success",
        "po_key": "comic.vo.objective_success",
        "speaker_id": "vega",
        "character_key": "pilot_vega",
        "gender": "f",
        "voice_direction": "Triumphant mission-victory radio fanfare",
    },
    {
        "panel_id": "objective_fail",
        "cue_id": "comic_objective_fail",
        "po_key": "comic.vo.objective_fail",
        "speaker_id": "vega",
        "character_key": "pilot_vega",
        "gender": "f",
        "voice_direction": "Steady encouraging rally against core pulse",
    },
    {
        "panel_id": "soldier_ko",
        "cue_id": "comic_soldier_ko",
        "po_key": "comic.vo.soldier_ko",
        "speaker_id": "vega",
        "character_key": "pilot_vega",
        "gender": "f",
        "voice_direction": "Reassuring upbeat emergency beam-out callout",
    },
]


def compute_bark_hash(raw_po_text: str) -> str:
    return hashlib.sha256(raw_po_text.encode("utf-8")).hexdigest()


def load_existing_challenge_manifest() -> dict[tuple[str, str], dict[str, Any]]:
    if not CHALLENGE_MANIFEST_PATH.is_file():
        return {}
    try:
        raw = json.loads(CHALLENGE_MANIFEST_PATH.read_text(encoding="utf-8"))
        out: dict[tuple[str, str], dict[str, Any]] = {}
        for entry in raw.get("entries", []):
            key = (str(entry.get("locale", "")), str(entry.get("cue_id", "")))
            out[key] = entry
        return out
    except Exception:
        return {}


def remove_sibling_audio_and_imports(locale_dir: Path, cue_id: str, keep_ext: str) -> None:
    remove_sibling_audio(locale_dir, cue_id, keep_ext)
    for ext in (".ogg", ".mp3", ".wav"):
        if ext == keep_ext:
            continue
        imp = locale_dir / f"{cue_id}{ext}.import"
        if imp.is_file():
            imp.unlink()


def generate_all(provider: str, force: bool) -> int:
    catalogs = {loc: parse_po_messages(LOC_DIR / f"{loc}.po") for loc in LOCALES}
    existing = load_existing_challenge_manifest()
    entries: list[dict[str, Any]] = []

    generated_count = 0
    cached_count = 0
    ext = ".wav" if provider == "placeholder" else ".mp3"

    for loc in LOCALES:
        po_msgs = catalogs[loc]
        for cue_idx, cue in enumerate(CHALLENGE_VO_CUES):
            cue_id = cue["cue_id"]
            panel_id = cue["panel_id"]
            po_key = cue["po_key"]
            speaker_id = cue["speaker_id"]
            character_key = cue["character_key"]
            gender = cue["gender"]

            raw_text = po_msgs.get(("", po_key), "")
            if not raw_text:
                print(f"[ERROR] Missing PO translation for {loc}:{po_key}")
                return 1

            text_hash = compute_bark_hash(raw_text)
            spoken = clean_for_speech(raw_text)
            out_path = VO_DIR / loc / f"{cue_id}{ext}"
            rel_path = out_path.relative_to(ROOT_DIR).as_posix()

            prev = existing.get((loc, cue_id))
            can_skip = (
                not force
                and prev is not None
                and prev.get("text_sha256") == text_hash
                and prev.get("generated_provider") == provider
                and out_path.is_file()
                and out_path.stat().st_size > 256
            )

            if can_skip:
                cached_count += 1
            else:
                if provider == "edge":
                    cast = EDGE_CAST[loc][speaker_id]
                    asyncio.run(synth_edge(spoken, cast, out_path))
                elif provider == "elevenlabs":
                    synth_elevenlabs(spoken, speaker_id, out_path)
                else:
                    seed_int = (cue_idx + 1) * 131 + (0 if loc == "en" else 71)
                    synth_placeholder_wav(speaker_id, spoken, seed_int, out_path)
                remove_sibling_audio_and_imports(VO_DIR / loc, cue_id, ext)
                generated_count += 1
                print(f"  [GEN] {loc}/{cue_id}{ext} ({provider}, {speaker_id})")

            entries.append({
                "cue_id": cue_id,
                "panel_id": panel_id,
                "locale": loc,
                "speaker_id": speaker_id,
                "character_key": character_key,
                "gender": gender,
                "po_key": po_key,
                "voice_direction": cue["voice_direction"],
                "spoken_text": spoken,
                "text_sha256": text_hash,
                "target_path": rel_path,
                "generated_provider": provider,
            })

    manifest = {
        "schema_version": 1,
        "provider": provider,
        "locales": list(LOCALES),
        "entries": entries,
    }
    LOC_DIR.mkdir(parents=True, exist_ok=True)
    CHALLENGE_MANIFEST_PATH.write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )

    with CHALLENGE_CSV_PATH.open("w", encoding="utf-8", newline="") as cf:
        writer = csv.DictWriter(
            cf,
            fieldnames=[
                "cue_id",
                "panel_id",
                "locale",
                "speaker_id",
                "character_key",
                "gender",
                "po_key",
                "voice_direction",
                "spoken_text",
                "text_sha256",
                "target_path",
                "generated_provider",
            ],
        )
        writer.writeheader()
        writer.writerows(entries)

    print(
        f"Challenge VO complete: provider={provider}, total={len(entries)}, "
        f"generated={generated_count}, cached={cached_count}"
    )
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Generate EN & CS Challenge Result comic voice-over assets."
    )
    parser.add_argument(
        "--provider",
        choices=("edge", "elevenlabs", "placeholder"),
        default="edge",
        help="TTS provider to use (default: edge).",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="Regenerate even when SHA-256 hash matches.",
    )
    args = parser.parse_args()
    try:
        return generate_all(args.provider, args.force)
    except ImportError as exc:
        print(f"[ERROR] Missing dependency for provider '{args.provider}': {exc}")
        return 2
    except Exception as exc:
        print(f"[ERROR] Challenge VO generation failed ({args.provider}): {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
