#!/usr/bin/env python3
"""
Multi-provider English (en) & Czech (cs) Tutorial Voice-Over generator for Project Star Squad.

Reads exact tutorial step titles and bodies directly from localization/en.po and localization/cs.po
(never duplicating strings in Python), outputs:
  - localization/tutorial_vo_manifest.json
  - localization/tutorial_vo_script.csv
  - assets/audio/vo/<locale>/<step_id>.<mp3|wav>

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
import math
import os
import re
import struct
import sys
import urllib.error
import urllib.request
import wave
from pathlib import Path
from typing import Any

ROOT_DIR = Path(__file__).resolve().parent.parent
LOC_DIR = ROOT_DIR / "localization"
VO_DIR = ROOT_DIR / "assets" / "audio" / "vo"
MANIFEST_PATH = LOC_DIR / "tutorial_vo_manifest.json"
CSV_PATH = LOC_DIR / "tutorial_vo_script.csv"

LOCALES: tuple[str, ...] = ("en", "cs")

# Exact metadata matching scripts/ui/tutorial_manager.gd STEP_CATALOG
TUTORIAL_STEPS: list[dict[str, str]] = [
    {
        "step_id": "geo_radar_clock",
        "speaker_id": "vega",
        "gender": "f",
        "voice_direction": "Confident, warm starfighter pilot briefing HQ",
        "title_key": "tutorial.geo_radar_clock.title",
        "body_key": "tutorial.geo_radar_clock.body",
    },
    {
        "step_id": "geo_interception",
        "speaker_id": "vega",
        "gender": "f",
        "voice_direction": "Excited scramble alert, upbeat energy",
        "title_key": "tutorial.geo_interception.title",
        "body_key": "tutorial.geo_interception.body",
    },
    {
        "step_id": "geo_deploy_squad",
        "speaker_id": "vega",
        "gender": "f",
        "voice_direction": "Encouraging mission launch command",
        "title_key": "tutorial.geo_deploy_squad.title",
        "body_key": "tutorial.geo_deploy_squad.body",
    },
    {
        "step_id": "mission_hex_explore",
        "speaker_id": "nova",
        "gender": "f",
        "voice_direction": "Upbeat, curious recon scout whispering excitement",
        "title_key": "tutorial.mission_hex_explore.title",
        "body_key": "tutorial.mission_hex_explore.body",
    },
    {
        "step_id": "mission_skills_odds",
        "speaker_id": "rex",
        "gender": "m",
        "voice_direction": "Energetic, bold frontline trooper cheering squad",
        "title_key": "tutorial.mission_skills_odds.title",
        "body_key": "tutorial.mission_skills_odds.body",
    },
    {
        "step_id": "mission_retry_retreat",
        "speaker_id": "nova",
        "gender": "f",
        "voice_direction": "Reassuring, clever tactical coach",
        "title_key": "tutorial.mission_retry_retreat.title",
        "body_key": "tutorial.mission_retry_retreat.body",
    },
    {
        "step_id": "base_research_lab",
        "speaker_id": "pip",
        "gender": "m",
        "voice_direction": "Cheerful, nerdy young tech inventor thrilled about gadgets",
        "title_key": "tutorial.base_research_lab.title",
        "body_key": "tutorial.base_research_lab.body",
    },
    {
        "step_id": "base_workshop_storage",
        "speaker_id": "pip",
        "gender": "m",
        "voice_direction": "Bright, helpful engineer explaining crafting",
        "title_key": "tutorial.base_workshop_storage.title",
        "body_key": "tutorial.base_workshop_storage.body",
    },
    {
        "step_id": "base_roster_medbay",
        "speaker_id": "rex",
        "gender": "m",
        "voice_direction": "Bold, encouraging frontline hero celebrating gear and growth",
        "title_key": "tutorial.base_roster_medbay.title",
        "body_key": "tutorial.base_roster_medbay.body",
    },
    {
        "step_id": "interceptors_hangar",
        "speaker_id": "vega",
        "gender": "f",
        "voice_direction": "Confident, excited starfighter wing commander briefing the hangar",
        "title_key": "tutorial.interceptors_hangar.title",
        "body_key": "tutorial.interceptors_hangar.body",
    },
    {
        "step_id": "base_buildings_opedia",
        "speaker_id": "pip",
        "gender": "m",
        "voice_direction": "Cheerful young engineer proudly showing off bases and encyclopedia",
        "title_key": "tutorial.base_buildings_opedia.title",
        "body_key": "tutorial.base_buildings_opedia.body",
    },
]

# Character casting for free Microsoft Neural TTS (edge-tts)
EDGE_CAST: dict[str, dict[str, dict[str, str]]] = {
    "en": {
        "vega": {"voice": "en-US-AriaNeural", "rate": "+4%", "pitch": "+2Hz"},
        "nova": {"voice": "en-US-JennyNeural", "rate": "+6%", "pitch": "+4Hz"},
        "rex": {"voice": "en-US-GuyNeural", "rate": "+4%", "pitch": "-2Hz"},
        "pip": {"voice": "en-US-ChristopherNeural", "rate": "+8%", "pitch": "+6Hz"},
    },
    "cs": {
        "vega": {"voice": "cs-CZ-VlastaNeural", "rate": "+2%", "pitch": "-2Hz"},
        "nova": {"voice": "cs-CZ-VlastaNeural", "rate": "+6%", "pitch": "+4Hz"},
        "rex": {"voice": "cs-CZ-AntoninNeural", "rate": "+2%", "pitch": "-4Hz"},
        "pip": {"voice": "cs-CZ-AntoninNeural", "rate": "+8%", "pitch": "+5Hz"},
    },
}

# Offline placeholder radio-chatter base frequencies per speaker
PLACEHOLDER_FREQ: dict[str, tuple[float, float]] = {
    "vega": (330.0, 495.0),
    "nova": (392.0, 587.0),
    "rex": (196.0, 294.0),
    "pip": (440.0, 660.0),
}


def po_unescape(s: str) -> str:
    return (
        s.replace("\\n", "\n")
        .replace("\\t", "\t")
        .replace('\\"', '"')
        .replace("\\\\", "\\")
    )


def parse_po_messages(po_path: Path) -> dict[tuple[str, str], str]:
    """Minimal GNU gettext .po parser returning {(msgctxt, msgid): msgstr}."""
    messages: dict[tuple[str, str], str] = {}
    ctx = ""
    msgid = ""
    msgstr = ""
    mode: str | None = None

    def flush() -> None:
        nonlocal ctx, msgid, msgstr, mode
        if msgid != "":
            messages[(ctx, msgid)] = msgstr
        ctx = ""
        msgid = ""
        msgstr = ""
        mode = None

    for raw_line in po_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line:
            flush()
            continue
        if line.startswith("#"):
            continue
        if line.startswith("msgctxt "):
            m = re.match(r'^msgctxt\s+"(.*)"$', line)
            if m:
                ctx = po_unescape(m.group(1))
                mode = "ctx"
        elif line.startswith("msgid "):
            m = re.match(r'^msgid\s+"(.*)"$', line)
            if m:
                msgid = po_unescape(m.group(1))
                mode = "msgid"
        elif line.startswith("msgid_plural "):
            mode = "plural"
        elif line.startswith("msgstr "):
            m = re.match(r'^msgstr\s+"(.*)"$', line)
            if m:
                msgstr = po_unescape(m.group(1))
                mode = "msgstr"
        elif line.startswith("msgstr["):
            mode = "msgstr_plural"
        elif line.startswith('"') and line.endswith('"'):
            chunk = po_unescape(line[1:-1])
            if mode == "ctx":
                ctx += chunk
            elif mode == "msgid":
                msgid += chunk
            elif mode == "msgstr":
                msgstr += chunk
    flush()
    return messages


def clean_for_speech(text: str) -> str:
    """Normalize punctuation/symbols for natural TTS delivery."""
    cleaned = text.replace("—", ", ").replace("–", ", ")
    cleaned = re.sub(r"\[/?[^\]]+\]", "", cleaned)
    cleaned = cleaned.replace("!.", "!").replace("?.", "?").replace("..", ".")
    cleaned = cleaned.replace(" ,", ",").replace("+", " plus ")
    cleaned = cleaned.replace("1x", "1 x").replace("2x", "2 x").replace("4x", "4 x")
    cleaned = re.sub(r"\s+", " ", cleaned).strip()
    return cleaned


def compute_hash(title: str, body: str) -> str:
    payload = f"{title}\n{body}".encode("utf-8")
    return hashlib.sha256(payload).hexdigest()


def load_existing_manifest() -> dict[tuple[str, str], dict[str, Any]]:
    if not MANIFEST_PATH.is_file():
        return {}
    try:
        raw = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
        out: dict[tuple[str, str], dict[str, Any]] = {}
        for entry in raw.get("entries", []):
            key = (str(entry.get("locale", "")), str(entry.get("step_id", "")))
            out[key] = entry
        return out
    except Exception:
        return {}


def remove_sibling_audio(locale_dir: Path, step_id: str, keep_ext: str) -> None:
    for ext in (".ogg", ".mp3", ".wav"):
        if ext == keep_ext:
            continue
        cand = locale_dir / f"{step_id}{ext}"
        if cand.is_file():
            cand.unlink()


async def synth_edge(text: str, cast: dict[str, str], out_path: Path) -> None:
    import edge_tts  # type: ignore

    comm = edge_tts.Communicate(
        text=text,
        voice=cast["voice"],
        rate=cast["rate"],
        pitch=cast["pitch"],
    )
    out_path.parent.mkdir(parents=True, exist_ok=True)
    await comm.save(str(out_path))


def synth_elevenlabs(text: str, speaker_id: str, out_path: Path) -> None:
    api_key = os.environ.get("ELEVENLABS_API_KEY", "").strip()
    voice_id = os.environ.get(f"VO_VOICE_{speaker_id.upper()}", "").strip()
    if not api_key or not voice_id:
        raise RuntimeError(
            f"ElevenLabs requires ELEVENLABS_API_KEY and VO_VOICE_{speaker_id.upper()} env vars."
        )
    url = f"https://api.elevenlabs.io/v1/text-to-speech/{voice_id}"
    body = json.dumps({
        "text": text,
        "model_id": "eleven_multilingual_v2",
        "voice_settings": {"stability": 0.45, "similarity_boost": 0.78},
    }).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=body,
        headers={
            "xi-api-key": api_key,
            "Content-Type": "application/json",
            "Accept": "audio/mpeg",
        },
        method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=45) as resp:
            audio_bytes = resp.read()
    except urllib.error.URLError as exc:
        raise RuntimeError(f"ElevenLabs HTTP error: {exc}") from exc
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(audio_bytes)


def synth_placeholder_wav(speaker_id: str, text: str, seed_int: int, out_path: Path) -> None:
    """Zero-dependency cheerful cartoon radio-comms chirp clip (~2.0-2.8s, 16-bit mono PCM)."""
    sample_rate = 22050
    f_lo, f_hi = PLACEHOLDER_FREQ.get(speaker_id, (330.0, 495.0))
    words = max(6, min(14, len(text.split()) // 2))
    dur_total = min(3.0, max(1.8, words * 0.21))
    n_samples = int(round(dur_total * sample_rate))
    buf = [0.0] * n_samples

    # Soft intro radio-beep
    phase = 0.0
    beep_len = int(0.06 * sample_rate)
    for i in range(min(beep_len, n_samples)):
        t = i / sample_rate
        phase += (f_hi * 1.35) / sample_rate
        env = math.sin(math.pi * (i / max(1, beep_len - 1)))
        buf[i] += math.sin(2.0 * math.pi * phase) * env * 0.22

    # Playful rhythmic syllable blips pitched uniquely per speaker
    cursor = int(0.09 * sample_rate)
    syllable_idx = 0
    while cursor < n_samples - int(0.14 * sample_rate):
        h = ((seed_int + syllable_idx * 37) % 11) / 10.0
        freq = f_lo + (f_hi - f_lo) * h
        syl_sec = 0.075 + 0.035 * ((seed_int + syllable_idx * 13) % 3) / 2.0
        syl_n = int(syl_sec * sample_rate)
        ph = 0.0
        for i in range(syl_n):
            idx = cursor + i
            if idx >= n_samples:
                break
            u = i / max(1, syl_n - 1)
            f_inst = freq * (1.0 + 0.14 * math.sin(u * math.pi))
            ph += f_inst / sample_rate
            env = math.sin(u * math.pi) ** 1.3
            sig = 0.65 * math.sin(2.0 * math.pi * ph) + 0.35 * (1.0 if (ph % 1.0) < 0.5 else -1.0)
            buf[idx] += sig * env * 0.24
        cursor += syl_n + int((0.032 + 0.025 * (syllable_idx % 2)) * sample_rate)
        syllable_idx += 1

    # Soft outro chirp
    end_start = max(0, n_samples - int(0.09 * sample_rate))
    end_len = n_samples - end_start
    phase = 0.0
    for i in range(end_len):
        phase += (f_lo * 1.15) / sample_rate
        env = math.sin(math.pi * (i / max(1, end_len - 1)))
        buf[end_start + i] += math.sin(2.0 * math.pi * phase) * env * 0.16

    out_path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(out_path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        frames = struct.pack(
            "<" + "h" * len(buf),
            *(int(max(-0.95, min(0.95, s)) * 32767.0) for s in buf),
        )
        wf.writeframes(frames)


def generate_all(provider: str, force: bool) -> int:
    catalogs = {loc: parse_po_messages(LOC_DIR / f"{loc}.po") for loc in LOCALES}
    existing = load_existing_manifest()
    entries: list[dict[str, Any]] = []

    generated_count = 0
    cached_count = 0
    ext = ".wav" if provider == "placeholder" else ".mp3"

    for loc in LOCALES:
        po_msgs = catalogs[loc]
        for step_idx, step in enumerate(TUTORIAL_STEPS):
            step_id = step["step_id"]
            speaker_id = step["speaker_id"]
            gender = step["gender"]
            title = po_msgs.get(("", step["title_key"]), "")
            body = po_msgs.get(("", step["body_key"]), "")
            if not title or not body:
                print(f"[ERROR] Missing PO translation for {loc}:{step_id} ({step['title_key']} / {step['body_key']})")
                return 1

            text_hash = compute_hash(title, body)
            spoken = clean_for_speech(f"{title}. {body}")
            out_path = VO_DIR / loc / f"{step_id}{ext}"
            rel_path = out_path.relative_to(ROOT_DIR).as_posix()

            prev = existing.get((loc, step_id))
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
                    seed_int = (step_idx + 1) * 101 + (0 if loc == "en" else 53)
                    synth_placeholder_wav(speaker_id, spoken, seed_int, out_path)
                remove_sibling_audio(VO_DIR / loc, step_id, ext)
                generated_count += 1
                print(f"  [GEN] {loc}/{step_id}{ext} ({provider}, {speaker_id})")

            entries.append({
                "step_id": step_id,
                "locale": loc,
                "speaker_id": speaker_id,
                "gender": gender,
                "voice_direction": step["voice_direction"],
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
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    with CSV_PATH.open("w", encoding="utf-8", newline="") as cf:
        writer = csv.DictWriter(
            cf,
            fieldnames=[
                "step_id",
                "locale",
                "speaker_id",
                "gender",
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
        f"Tutorial VO complete: provider={provider}, total={len(entries)}, "
        f"generated={generated_count}, cached={cached_count}"
    )
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate EN & CS tutorial voice-over assets.")
    parser.add_argument(
        "--provider",
        choices=("edge", "elevenlabs", "placeholder"),
        default="edge",
        help="TTS provider to use (default: edge).",
    )
    parser.add_argument("--force", action="store_true", help="Regenerate even when SHA-256 hash matches.")
    args = parser.parse_args()
    try:
        return generate_all(args.provider, args.force)
    except ImportError as exc:
        print(f"[ERROR] Missing dependency for provider '{args.provider}': {exc}")
        return 2
    except Exception as exc:
        print(f"[ERROR] VO generation failed ({args.provider}): {exc}")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
