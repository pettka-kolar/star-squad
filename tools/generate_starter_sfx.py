#!/usr/bin/env python3
"""
Zero-dependency procedural starter audio generator for Project Star Squad.
Generates crisp, upbeat Saturday-morning retro-sci-fi 16-bit mono PCM .wav files:
  - assets/audio/sfx/   (14 UI & tactical cues)
  - assets/audio/music/ (2 seamless synth loops, ~8-10s each)

Run:
    python tools/generate_starter_sfx.py
"""
from __future__ import annotations

import math
import random
import struct
import wave
from pathlib import Path

SAMPLE_RATE = 22050
ROOT_DIR = Path(__file__).resolve().parent.parent
SFX_DIR = ROOT_DIR / "assets" / "audio" / "sfx"
MUSIC_DIR = ROOT_DIR / "assets" / "audio" / "music"


def clamp_sample(v: float) -> int:
    v = max(-0.98, min(0.98, v))
    return int(v * 32767.0)


def write_wav(path: Path, samples: list[float]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SAMPLE_RATE)
        frames = struct.pack("<" + "h" * len(samples), *(clamp_sample(s) for s in samples))
        wf.writeframes(frames)


def osc(kind: str, phase: float) -> float:
    p = phase % 1.0
    if kind == "sine":
        return math.sin(2.0 * math.pi * p)
    if kind == "square":
        return 1.0 if p < 0.5 else -1.0
    if kind == "pulse25":
        return 1.0 if p < 0.25 else -1.0
    if kind == "triangle":
        return 4.0 * p - 1.0 if p < 0.5 else 3.0 - 4.0 * p
    if kind == "saw":
        return 2.0 * p - 1.0
    return math.sin(2.0 * math.pi * p)


def env_ad(t: float, dur: float, attack: float = 0.005, power: float = 1.6) -> float:
    if t < 0.0 or t > dur:
        return 0.0
    if t < attack and attack > 0.0:
        return t / attack
    rem = max(0.0, 1.0 - (t - attack) / max(1e-5, dur - attack))
    return rem ** power


def note_freq(midi: float) -> float:
    return 440.0 * (2.0 ** ((midi - 69.0) / 12.0))


def synth_tone(
    duration: float,
    f0: float,
    f1: float | None = None,
    kind: str = "sine",
    vol: float = 0.45,
    attack: float = 0.004,
    power: float = 1.8,
) -> list[float]:
    n = int(SAMPLE_RATE * duration)
    if f1 is None:
        f1 = f0
    out: list[float] = []
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        u = i / max(1, n - 1)
        freq = f0 + (f1 - f0) * u
        phase += freq / SAMPLE_RATE
        out.append(osc(kind, phase) * env_ad(t, duration, attack, power) * vol)
    return out


def mix_at(dst: list[float], src: list[float], start_sec: float) -> None:
    start = int(start_sec * SAMPLE_RATE)
    end = start + len(src)
    if end > len(dst):
        dst.extend([0.0] * (end - len(dst)))
    for i, s in enumerate(src):
        dst[start + i] += s


def add_noise_burst(dst: list[float], start_sec: float, duration: float, vol: float, seed: int = 7) -> None:
    rng = random.Random(seed)
    n = int(SAMPLE_RATE * duration)
    start = int(start_sec * SAMPLE_RATE)
    if start + n > len(dst):
        dst.extend([0.0] * (start + n - len(dst)))
    prev = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        raw = rng.uniform(-1.0, 1.0)
        smooth = 0.65 * prev + 0.35 * raw
        prev = smooth
        dst[start + i] += smooth * env_ad(t, duration, 0.003, 2.2) * vol


def make_sfx_files() -> list[Path]:
    created: list[Path] = []

    def save(name: str, buf: list[float]) -> None:
        p = SFX_DIR / f"{name}.wav"
        write_wav(p, buf)
        created.append(p)

    # 1. ui_click — crisp tactile sci-fi blip
    buf = synth_tone(0.065, 980.0, 1360.0, "triangle", 0.42, 0.002, 2.2)
    mix_at(buf, synth_tone(0.04, 1960.0, 2400.0, "sine", 0.16, 0.002, 2.5), 0.0)
    save("ui_click", buf)

    # 2. ui_confirm — bright two-tone confirmation chime
    buf = []
    mix_at(buf, synth_tone(0.11, note_freq(72), note_freq(72), "triangle", 0.38, 0.004, 1.6), 0.0)
    mix_at(buf, synth_tone(0.18, note_freq(79), note_freq(79), "triangle", 0.42, 0.004, 1.6), 0.08)
    mix_at(buf, synth_tone(0.16, note_freq(91), note_freq(91), "sine", 0.18, 0.004, 2.0), 0.08)
    save("ui_confirm", buf)

    # 3. ui_cancel — soft downward boop
    buf = synth_tone(0.14, 420.0, 220.0, "triangle", 0.38, 0.005, 1.5)
    save("ui_cancel", buf)

    # 4. tile_select — tactical radar ping
    buf = []
    mix_at(buf, synth_tone(0.12, 1180.0, 1210.0, "sine", 0.36, 0.003, 2.2), 0.0)
    mix_at(buf, synth_tone(0.10, 1760.0, 1780.0, "sine", 0.16, 0.005, 2.8), 0.03)
    save("tile_select", buf)

    # 5. skill_combat — punchy retro plasma/laser zap
    buf = synth_tone(0.20, 1320.0, 150.0, "saw", 0.36, 0.002, 1.6)
    mix_at(buf, synth_tone(0.16, 620.0, 95.0, "square", 0.24, 0.002, 1.9), 0.0)
    add_noise_burst(buf, 0.0, 0.09, 0.20, seed=11)
    save("skill_combat", buf)

    # 6. skill_tech — bubbly electronic hack arpeggio
    buf = []
    for idx, midi in enumerate([74, 79, 83, 86, 91]):
        mix_at(buf, synth_tone(0.065, note_freq(midi), note_freq(midi + 1), "pulse25", 0.25, 0.002, 1.8), idx * 0.042)
    save("skill_tech", buf)

    # 7. skill_diplomacy — warm musical alien greeting chord
    buf = []
    for idx, midi in enumerate([64, 68, 71, 76]):
        mix_at(buf, synth_tone(0.36, note_freq(midi), note_freq(midi) * 1.005, "sine", 0.20, 0.025, 1.5), idx * 0.025)
        mix_at(buf, synth_tone(0.30, note_freq(midi + 12), note_freq(midi + 12), "triangle", 0.08, 0.03, 1.8), idx * 0.025)
    save("skill_diplomacy", buf)

    # 8. challenge_success — cheerful ascending victory triad
    buf = []
    for idx, midi in enumerate([67, 71, 74, 79]):
        dur = 0.28 if idx == 3 else 0.13
        mix_at(buf, synth_tone(dur, note_freq(midi), note_freq(midi), "triangle", 0.34, 0.004, 1.4), idx * 0.075)
        mix_at(buf, synth_tone(dur, note_freq(midi + 12), note_freq(midi + 12), "sine", 0.14, 0.004, 1.8), idx * 0.075)
    save("challenge_success", buf)

    # 9. challenge_fail — chunky cartoon buzz/impact thud
    buf = synth_tone(0.24, 190.0, 72.0, "saw", 0.40, 0.002, 1.5)
    mix_at(buf, synth_tone(0.18, 125.0, 58.0, "square", 0.24, 0.002, 1.8), 0.0)
    add_noise_burst(buf, 0.0, 0.14, 0.25, seed=23)
    save("challenge_fail", buf)

    # 10. soldier_ko — dramatic power-down sweep
    buf = synth_tone(0.55, 540.0, 75.0, "saw", 0.34, 0.004, 1.2)
    mix_at(buf, synth_tone(0.52, 270.0, 48.0, "triangle", 0.30, 0.008, 1.3), 0.02)
    add_noise_burst(buf, 0.0, 0.16, 0.18, seed=31)
    save("soldier_ko", buf)

    # 11. loot_pickup — sparkling coin/crystal chime
    buf = []
    for idx, midi in enumerate([84, 88, 91, 96]):
        mix_at(buf, synth_tone(0.22, note_freq(midi), note_freq(midi), "sine", 0.28, 0.003, 2.0), idx * 0.05)
    save("loot_pickup", buf)

    # 12. ufo_detected — classic tense radar warble alert
    buf = []
    n = int(SAMPLE_RATE * 0.48)
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        warble = math.sin(2.0 * math.pi * 11.0 * t)
        freq = 860.0 + 180.0 * warble
        phase += freq / SAMPLE_RATE
        pulse = 1.0 if (t % 0.24) < 0.18 else 0.15
        buf.append(osc("triangle", phase) * pulse * env_ad(t, 0.48, 0.008, 1.2) * 0.38)
    save("ufo_detected", buf)

    # 13. research_breakthrough — celebratory sci-fi discovery fanfare
    buf = []
    notes = [(69, 0.0, 0.13), (73, 0.08, 0.13), (76, 0.16, 0.13), (81, 0.24, 0.22), (88, 0.32, 0.42)]
    for midi, st, dur in notes:
        mix_at(buf, synth_tone(dur, note_freq(midi), note_freq(midi), "triangle", 0.30, 0.006, 1.5), st)
        mix_at(buf, synth_tone(dur, note_freq(midi + 12), note_freq(midi + 12), "sine", 0.14, 0.006, 1.9), st)
    save("research_breakthrough", buf)

    # 14. mission_victory — short triumphant 4-note hero fanfare
    buf = []
    fanfare = [(60, 0.0, 0.14), (64, 0.11, 0.14), (67, 0.22, 0.14), (72, 0.34, 0.50)]
    for midi, st, dur in fanfare:
        mix_at(buf, synth_tone(dur, note_freq(midi), note_freq(midi), "saw", 0.22, 0.008, 1.3), st)
        mix_at(buf, synth_tone(dur, note_freq(midi), note_freq(midi), "triangle", 0.26, 0.008, 1.3), st)
    mix_at(buf, synth_tone(0.50, note_freq(76), note_freq(76), "sine", 0.16, 0.015, 1.4), 0.34)
    mix_at(buf, synth_tone(0.50, note_freq(79), note_freq(79), "sine", 0.14, 0.015, 1.4), 0.34)
    save("mission_victory", buf)

    return created


def make_looping_music(name: str, bpm: float, bass_seq: list[int], arp_seq: list[int], lead_seq: list[tuple[int, int, int]]) -> Path:
    # 16 eighth-note steps -> ~8.0s loop at 120 BPM (phase wraps cleanly per note & exact bar length)
    steps = len(bass_seq)
    step_dur = 60.0 / bpm / 2.0
    total_dur = steps * step_dur
    total_samples = int(round(total_dur * SAMPLE_RATE))
    buf = [0.0] * total_samples

    def add_wrapped(start_sec: float, note_dur: float, freq: float, kind: str, vol: float, attack: float = 0.008, power: float = 1.6) -> None:
        n = int(note_dur * SAMPLE_RATE)
        s0 = int(round(start_sec * SAMPLE_RATE))
        phase = 0.0
        for i in range(n):
            t = i / SAMPLE_RATE
            phase += freq / SAMPLE_RATE
            val = osc(kind, phase) * env_ad(t, note_dur, attack, power) * vol
            buf[(s0 + i) % total_samples] += val

    # Bass pulse
    for i, midi in enumerate(bass_seq):
        if midi > 0:
            add_wrapped(i * step_dur, step_dur * 0.90, note_freq(midi), "triangle", 0.24, 0.008, 1.3)
            add_wrapped(i * step_dur, step_dur * 0.45, note_freq(midi), "square", 0.06, 0.005, 1.8)

    # Shimmering arpeggio
    for i, midi in enumerate(arp_seq):
        if midi > 0:
            add_wrapped(i * step_dur, step_dur * 0.72, note_freq(midi), "sine", 0.13, 0.006, 1.9)

    # Gentle lead phrases: (step_index, step_len, midi)
    for st, slen, midi in lead_seq:
        add_wrapped(st * step_dur, slen * step_dur * 0.92, note_freq(midi), "triangle", 0.14, 0.015, 1.35)

    # Soft normalize to comfortable background level (~0.55 peak)
    peak = max((abs(s) for s in buf), default=1.0)
    if peak > 0.01:
        scale = 0.55 / peak
        buf = [s * scale for s in buf]

    path = MUSIC_DIR / f"{name}.wav"
    write_wav(path, buf)
    return path


def make_ambient_menu_music(name: str = "menu_theme", duration_sec: float = 30.0) -> Path:
    """Lush ~30-second seamless ambient sci-fi synth pad & cosmic shimmer loop."""
    total_samples = int(round(duration_sec * SAMPLE_RATE))
    buf = [0.0] * total_samples

    def add_wrapped(start_sec: float, note_dur: float, freq: float, kind: str, vol: float, attack: float, release_pow: float = 1.4, detune: float = 0.0) -> None:
        n = int(note_dur * SAMPLE_RATE)
        s0 = int(round(start_sec * SAMPLE_RATE))
        ph_a = 0.0
        ph_b = 0.0
        f_a = freq
        f_b = freq * (1.0 + detune)
        att_s = min(attack, note_dur * 0.45)
        rel_s = max(0.05, note_dur * 0.45)
        for i in range(n):
            t = i / SAMPLE_RATE
            if t < att_s:
                env = 0.5 - 0.5 * math.cos(math.pi * (t / max(1e-5, att_s)))
            elif t > note_dur - rel_s:
                u = (note_dur - t) / max(1e-5, rel_s)
                env = max(0.0, u) ** release_pow
            else:
                env = 1.0
            ph_a += f_a / SAMPLE_RATE
            ph_b += f_b / SAMPLE_RATE
            val = osc(kind, ph_a)
            if detune > 0.0:
                val = 0.55 * val + 0.45 * osc("sine", ph_b)
            # Slow cosmic breathing LFO
            lfo = 0.88 + 0.12 * math.sin(2.0 * math.pi * (t / duration_sec) * 4.0)
            buf[(s0 + i) % total_samples] += val * env * lfo * vol

    # 6 warm drifting chord pads across 30s (5.0s each, overlapping 2.0s crossfades)
    # Progression: Cmaj9 -> Am9 -> Fmaj7#11 -> G6add9 -> Em7 -> Fmaj9 (wraps cleanly back to C)
    chords = [
        (0.0, [48, 55, 59, 62, 64]),
        (5.0, [45, 52, 55, 59, 60]),
        (10.0, [41, 48, 52, 55, 59]),
        (15.0, [43, 50, 52, 55, 57]),
        (20.0, [40, 47, 50, 55, 59]),
        (25.0, [41, 48, 52, 57, 60]),
    ]
    for st, notes in chords:
        for idx, midi in enumerate(notes):
            f = note_freq(midi)
            # Low sub-warmth on root/fifth
            if idx == 0:
                add_wrapped(st, 7.2, f, "sine", 0.18, 1.8, 1.5, 0.0025)
                add_wrapped(st, 7.2, f * 0.5, "sine", 0.08, 2.0, 1.6, 0.0)
            else:
                add_wrapped(st, 7.0, f, "triangle", 0.055, 1.6, 1.6, 0.003)
                add_wrapped(st, 7.0, f, "sine", 0.075, 1.9, 1.5, 0.0018)

    # Sparse crystalline star-bell droplets drifting overhead
    bells = [
        (1.2, 76), (3.4, 79), (6.1, 74), (8.3, 72),
        (11.4, 76), (13.6, 79), (16.2, 81), (18.5, 79),
        (21.1, 74), (23.8, 76), (26.3, 79), (28.2, 74),
    ]
    for st, midi in bells:
        f = note_freq(midi)
        add_wrapped(st, 2.6, f, "sine", 0.052, 0.06, 2.2, 0.0015)
        add_wrapped(st + 0.02, 1.8, f * 2.0, "sine", 0.020, 0.04, 2.6, 0.0)

    # Gentle normalize for serene main menu ambiance
    peak = max((abs(s) for s in buf), default=1.0)
    if peak > 0.01:
        scale = 0.48 / peak
        buf = [s * scale for s in buf]

    path = MUSIC_DIR / f"{name}.wav"
    write_wav(path, buf)
    return path


def main() -> int:
    sfx_paths = make_sfx_files()

    # Geoscape theme: moody-but-playful 90s sci-fi synth pulse (96 BPM, 32 eighth notes = 10.0s loop)
    geo_bass = [
        45, 0, 45, 0, 45, 0, 48, 43,
        41, 0, 41, 0, 41, 0, 43, 40,
        45, 0, 45, 0, 52, 0, 48, 45,
        43, 0, 43, 0, 40, 0, 43, 45,
    ]
    geo_arp = [
        57, 60, 64, 60, 57, 64, 67, 64,
        53, 57, 60, 57, 53, 60, 64, 60,
        57, 60, 64, 69, 64, 60, 57, 60,
        55, 59, 62, 59, 52, 55, 59, 62,
    ]
    geo_lead = [
        (0, 3, 69), (4, 2, 72), (8, 4, 67), (14, 2, 64),
        (16, 3, 72), (20, 2, 76), (24, 4, 71), (29, 3, 67),
    ]
    geo_path = make_looping_music("geoscape_theme", 96.0, geo_bass, geo_arp, geo_lead)

    # Mission theme: upbeat tactical bassline & arpeggio loop (118 BPM, 32 eighth notes = ~8.14s loop)
    mis_bass = [
        48, 48, 0, 48, 55, 0, 53, 52,
        45, 45, 0, 45, 52, 0, 50, 48,
        41, 41, 0, 41, 48, 0, 47, 45,
        43, 43, 0, 43, 50, 48, 47, 43,
    ]
    mis_arp = [
        60, 64, 67, 72, 67, 64, 60, 67,
        57, 60, 64, 69, 64, 60, 57, 64,
        53, 57, 60, 65, 60, 57, 53, 60,
        55, 59, 62, 67, 62, 59, 55, 59,
    ]
    mis_lead = [
        (0, 2, 72), (3, 1, 74), (4, 3, 76),
        (8, 2, 69), (11, 1, 72), (12, 3, 74),
        (16, 2, 65), (18, 2, 69), (20, 3, 72),
        (24, 2, 74), (26, 2, 71), (28, 4, 67),
    ]
    mis_path = make_looping_music("mission_theme", 118.0, mis_bass, mis_arp, mis_lead)
    menu_path = make_ambient_menu_music("menu_theme", 30.0)

    print(f"Generated {len(sfx_paths)} SFX cues in {SFX_DIR.relative_to(ROOT_DIR)}")
    print(f"Generated 3 music loops: {menu_path.name}, {geo_path.name}, {mis_path.name}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
