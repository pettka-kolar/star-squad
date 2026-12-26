# Project Star Squad Audio Assets

All starter SFX/music cues in `sfx/` and `music/` are generated deterministically by:

```bash
python tools/generate_starter_sfx.py
```

`AudioManager` (`res://scripts/autoload/audio_manager.gd`) automatically prefers a **`.ogg`** override over `.mp3` or `.wav` when multiple files exist for the same cue ID—so you can drop in custom recordings, Suno music loops, or ElevenLabs voice barks without changing a single line of GDScript.

## Audio Buses (`default_bus_layout.tres`)
- `Master`
  - `SFX` — UI and tactical sound effects
  - `Music` — looping themes (automatically ducked by `-8.0 dB` while Voice-Over plays)
  - `Voice` — localized tutorial narration (`en`, `cs`; `default` falls back to `en`)

## SFX Cue IDs (`assets/audio/sfx/<id>.ogg` or `.wav`)
| Cue ID | Trigger |
| :--- | :--- |
| `ui_click` | Standard button click, tab switch, difficulty card selection |
| `ui_confirm` | Start New Run, Continue Campaign, Launch Fighter/Transport |
| `ui_cancel` | Cancel, Retreat, Break Off, Close Modal |
| `tile_select` | Selecting a revealed tactical mission tile |
| `skill_combat` | Combat/assault/sniper skill attempt & interception laser |
| `skill_tech` | Hack/EMP/tech skill attempt |
| `skill_diplomacy` | Diplomacy/charm/parley skill attempt |
| `challenge_success` | Tile challenge cleared or interception success |
| `challenge_fail` | Tile challenge failed or interception failed |
| `soldier_ko` | Soldier knocked out for the remainder of the run |
| `loot_pickup` | Loot cache or Alien Tech recovered |
| `ufo_detected` | Unidentified UFO enters radar range |
| `research_breakthrough` | Lab completes a technology breakthrough |
| `mission_victory` | Objective tile secured on tactical mission |

## Music Track IDs (`assets/audio/music/<id>.ogg` or `.wav`)
| Track ID | Usage |
| :--- | :--- |
| `menu_theme` | Main Menu (`NewRunScreen`) & Finale Screen ambient 30s loop |
| `geoscape_theme` | Geoscape Globe & Base Manager |
| `mission_theme` | Active tactical UFO missions |

## Tutorial Voice-Over (`assets/audio/vo/<en|cs>/<step_id>.<ogg|mp3|wav>`)
Generated directly from `localization/en.po` and `localization/cs.po` (with SHA-256 hash caching in `localization/tutorial_vo_manifest.json` and readable script export in `localization/tutorial_vo_script.csv`):

```bash
# Free Microsoft Neural TTS (English & Czech, outputs .mp3)
pip install edge-tts
python tools/generate_tutorial_vo.py --provider edge

# Force rebuild all 18 clips
python tools/generate_tutorial_vo.py --provider edge --force

# Offline zero-dependency radio-comms fallback (.wav)
python tools/generate_tutorial_vo.py --provider placeholder --force

# Optional studio upgrade via ElevenLabs (requires env vars)
# ELEVENLABS_API_KEY, VO_VOICE_VEGA, VO_VOICE_NOVA, VO_VOICE_REX, VO_VOICE_PIP
python tools/generate_tutorial_vo.py --provider elevenlabs

# Validate all 48 files (18 tutorial + 30 challenge results), collisions & hashes
python tools/validate_vo.py --strict-hashes
```

## Challenge Result Comic Voice-Over (`assets/audio/vo/<en|cs>/comic_<panel_id>.<ogg|mp3|wav>`)
Short roster-agnostic radio barks for all 15 comic result archetypes (30 clips total), synced from `localization/en.po` and `localization/cs.po` with SHA-256 caching in `localization/challenge_vo_manifest.json` and readable script export in `localization/challenge_vo_script.csv`.

```bash
# Free Microsoft Neural TTS (English & Czech, outputs .mp3)
python tools/generate_challenge_vo.py --provider edge

# Force rebuild all 30 clips
python tools/generate_challenge_vo.py --provider edge --force

# Offline zero-dependency radio-comms fallback (.wav)
python tools/generate_challenge_vo.py --provider placeholder --force
```

Consistent character voice casting for future studio/ElevenLabs upgrades (`eleven_multilingual_v2`) is locked in `localization/vo_casting.json`.

Drop-in format priority in `AudioManager.resolve_voice_path()`: `.ogg` → `.mp3` → `.wav`.
