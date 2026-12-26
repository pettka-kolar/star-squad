---
name: loc-sync
description: Synchronize and validate Project Star Squad localizations (default, en, cs): extract new strings with project context, update glossary.md and .po catalogs with proper Czech plurals and grammatical gender, and verify strict localization and QA gates pass.
---

# `/loc-sync` — Project Star Squad Localization Sync Workflow

Run these 5 steps whenever UI copy, GDScript messages, or `data/*.json` text fields are added or changed.

## Step 1: Extract Strings & Refresh Template
Run:
```bash
python tools/extract_strings.py
```
This refreshes `localization/messages.pot` with rich `#.` project context comments, auto-syncs `localization/default.po` with WIP strings, and merges new keys into `localization/en.po` and `localization/cs.po` without erasing existing translations.

## Step 2: Review New & Changed Strings With Full Project Context
Read:
- `docs/GDD.md` (tone, audience, core mechanics)
- `localization/glossary.md` (locked terminology and squad character genders)
- Any newly touched `.gd` / `.tscn` / `data/*.json` files (UI length constraints, tile/skill mechanics)

Add any newly introduced game terms, roles, resources, or character genders to `localization/glossary.md`.

## Step 3: Author & Polish `default.po`, `en.po`, and `cs.po`
- Keep `default.po` synced with WIP developer strings.
- Polish `en.po` for crisp, vibrant Saturday-morning sci-fi English (omitting redundant `gender:*` keys where English falls back cleanly to base context).
- Translate `cs.po` into natural, joyful, kid-friendly Czech:
  - Fill all 3 plural forms (`msgstr[0]` for `n == 1`, `msgstr[1]` for `2 <= n <= 4`, `msgstr[2]` for `n == 0` or `n >= 5`).
  - Fill all `gender:m`, `gender:f`, and `gender:n` entries for character-referring keys.
  - Match exact `{named}` placeholders and preserve any `[color=...]` / `[b]` BBCode tags.
  - Respect `msgctxt` disambiguation (`role` vs `attribute` vs `tile_type`, `consumable_charge` vs `action_verb`).

## Step 4: Run Strict Validation & Full QA Suite
Run both:
```bash
python tools/validate_localization.py --strict
python tools/run_tests.py
```
Confirm exit code `0` across all gates (JSON schemas, strict localization validation, Godot import refresh, headless GDScript unit/integration tests including `test_localization.gd`, and `main.tscn` headless smoke test).

## Step 5: Output Concise Localization Report
Report:
- Keys added/updated across `default.po`, `en.po`, and `cs.po`
- Any updates made to `localization/glossary.md`
- Exact results of `validate_localization.py --strict` and `run_tests.py` (including `QA_SUMMARY`)
- Any short badges or multi-line labels recommended for a quick visual check in the Godot editor
