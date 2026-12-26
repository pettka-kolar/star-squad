#!/usr/bin/env python3
"""
Localization validator & static UI string linter for Project Star Squad.

Checks:
  1. Valid .po syntax & required headers (Plural-Forms: nplurals=2 for default/en, nplurals=3 for cs)
  2. Complete key coverage against localization/messages.pot:
       - default.po & en.po may omit gender:* variants if the base ungendered key exists
       - cs.po MUST contain every gender:m / gender:f / gender:n entry from messages.pot
  3. Exact named placeholder parity ({soldier}, {count}, etc.) across all translations & plural forms
  4. Zero empty translations and zero fuzzy entries under --strict
  5. Static lint on scripts/main.gd and scripts/mission/tile_button.gd for raw hardcoded UI .text assignments
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path
from typing import Any

ROOT_DIR = Path(__file__).resolve().parent.parent
LOC_DIR = ROOT_DIR / "localization"

# Reuse parser from extract_strings.py
sys.path.insert(0, str(Path(__file__).resolve().parent))
from extract_strings import PLACEHOLDER_RE, is_gender_context, parse_po_file  # noqa: E402

NPLURALS_RE = re.compile(r"nplurals\s*=\s*(\d+)")
RAW_TEXT_ASSIGN_RE = re.compile(r'\.text\s*=\s*"([^"]+)"')

EXPECTED_LOCALES: dict[str, int] = {
    "default": 2,
    "en": 2,
    "cs": 3,
}

LINT_SCRIPTS: tuple[Path, ...] = (
    ROOT_DIR / "scripts/main.gd",
    ROOT_DIR / "scripts/mission/mission_screen.gd",
    ROOT_DIR / "scripts/mission/tile_button.gd",
    ROOT_DIR / "scripts/mission/hex_tile.gd",
    ROOT_DIR / "scripts/mission/hex_board.gd",
    ROOT_DIR / "scripts/mission/post_mission_screen.gd",
    ROOT_DIR / "scripts/mission/challenge_comic_modal.gd",
    ROOT_DIR / "scripts/geoscape/geoscape_screen.gd",
    ROOT_DIR / "scripts/geoscape/interception_modal.gd",
    ROOT_DIR / "scripts/geoscape/earth_map.gd",
    ROOT_DIR / "scripts/geoscape/ufo_dispatch_modal.gd",
    ROOT_DIR / "scripts/ui/management_nav_bar.gd",
    ROOT_DIR / "scripts/ui/options_modal.gd",
    ROOT_DIR / "scripts/base/soldiers_screen.gd",
    ROOT_DIR / "scripts/base/interceptors_screen.gd",
    ROOT_DIR / "scripts/base/manufacturing_screen.gd",
    ROOT_DIR / "scripts/base/new_production_modal.gd",
    ROOT_DIR / "scripts/base/research_screen.gd",
    ROOT_DIR / "scripts/base/new_research_modal.gd",
    ROOT_DIR / "scripts/base/base_building_screen.gd",
    ROOT_DIR / "scripts/base/encyclopedia_screen.gd",
    ROOT_DIR / "scripts/ui/new_run_screen.gd",
    ROOT_DIR / "scripts/ui/finale_screen.gd",
    ROOT_DIR / "scripts/ui/audio_controls_bar.gd",
    ROOT_DIR / "scripts/ui/floating_popup_layer.gd",
    ROOT_DIR / "scripts/ui/tutorial_overlay.gd",
)


def strip_gender_context(ctx: str) -> str:
    if ctx.startswith("gender:"):
        return ""
    if "|gender:" in ctx:
        return ctx.split("|gender:", 1)[0]
    return ctx


def extract_placeholders(text: str) -> set[str]:
    return set(PLACEHOLDER_RE.findall(text))


def validate_catalog(
    locale_code: str,
    expected_nplurals: int,
    pot_entries: dict[tuple[str, str], dict[str, Any]],
    default_entries: dict[tuple[str, str], dict[str, Any]],
    errors: list[str],
    warnings: list[str],
) -> None:
    po_path = LOC_DIR / f"{locale_code}.po"
    if not po_path.exists():
        errors.append(f"[{locale_code}] Missing catalog file: {po_path}")
        return

    headers, entries = parse_po_file(po_path)
    if not headers:
        errors.append(f"[{locale_code}] Missing or invalid Gettext header block.")

    plural_header = headers.get("Plural-Forms", "")
    m_np = NPLURALS_RE.search(plural_header)
    if not m_np:
        errors.append(f"[{locale_code}] Missing Plural-Forms header.")
    else:
        actual_np = int(m_np.group(1))
        if actual_np != expected_nplurals:
            errors.append(
                f"[{locale_code}] Expected nplurals={expected_nplurals}, found nplurals={actual_np} ({plural_header})."
            )

    if locale_code == "cs" and "(n>=2 && n<=4)" not in plural_header:
        errors.append(f"[cs] Plural-Forms header must specify the 3-form Czech plural rule; got '{plural_header}'.")

    # Verify key coverage against messages.pot
    for key, pot_entry in pot_entries.items():
        ctx, msgid = key
        if key not in entries:
            if locale_code in ("default", "en") and is_gender_context(ctx):
                base_key = (strip_gender_context(ctx), msgid)
                if base_key in entries:
                    continue
            errors.append(f"[{locale_code}] Missing key msgctxt='{ctx}' msgid='{msgid}'.")
            continue

        entry = entries[key]
        if "fuzzy" in entry.get("flags", []):
            warnings.append(f"[{locale_code}] Fuzzy entry: msgctxt='{ctx}' msgid='{msgid}'.")

        # Reference placeholders from default.po (or base key in default.po)
        ref_key = key if key in default_entries else (strip_gender_context(ctx), msgid)
        ref_entry = default_entries.get(ref_key)

        is_plural = bool(pot_entry.get("msgid_plural"))
        if is_plural:
            plurals = entry.get("plurals", {})
            if len(plurals) != expected_nplurals:
                errors.append(
                    f"[{locale_code}] Plural entry '{msgid}' (ctx='{ctx}') has {len(plurals)} forms, expected {expected_nplurals}."
                )
            ref_placeholders = set()
            if ref_entry:
                ref_placeholders = extract_placeholders(str(ref_entry.get("plurals", {}).get(0, ""))) | extract_placeholders(
                    str(ref_entry.get("plurals", {}).get(1, ""))
                )
            for idx in range(expected_nplurals):
                val = str(plurals.get(idx, ""))
                if not val.strip():
                    errors.append(f"[{locale_code}] Empty plural translation msgstr[{idx}] for '{msgid}' (ctx='{ctx}').")
                elif ref_entry is not None:
                    got_ph = extract_placeholders(val)
                    if got_ph != ref_placeholders:
                        errors.append(
                            f"[{locale_code}] Placeholder mismatch in '{msgid}' msgstr[{idx}] (ctx='{ctx}'): "
                            f"expected {sorted(ref_placeholders)}, got {sorted(got_ph)}."
                        )
        else:
            val = str(entry.get("msgstr", ""))
            if not val.strip():
                errors.append(f"[{locale_code}] Empty translation for '{msgid}' (ctx='{ctx}').")
            elif ref_entry is not None:
                ref_placeholders = extract_placeholders(str(ref_entry.get("msgstr", "")))
                got_ph = extract_placeholders(val)
                if got_ph != ref_placeholders:
                    errors.append(
                        f"[{locale_code}] Placeholder mismatch in '{msgid}' (ctx='{ctx}'): "
                        f"expected {sorted(ref_placeholders)}, got {sorted(got_ph)}."
                    )


def lint_hardcoded_ui_strings(warnings: list[str]) -> None:
    for script_path in LINT_SCRIPTS:
        if not script_path.exists():
            continue
        rel = script_path.relative_to(ROOT_DIR).as_posix()
        for lineno, line in enumerate(script_path.read_text(encoding="utf-8").splitlines(), start=1):
            stripped = line.strip()
            if stripped.startswith("#"):
                continue
            match = RAW_TEXT_ASSIGN_RE.search(line)
            if match:
                lit = match.group(1)
                # Ignore pure formatting wrappers like " %s "
                if re.fullmatch(r"[\s%sd\.\-\+\|\:\/]*", lit):
                    continue
                warnings.append(f"[HardcodedUI] {rel}:{lineno} assigns raw literal to .text: \"{lit}\"")


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate Project Star Squad .pot/.po localization files.")
    parser.add_argument("--strict", action="store_true", help="Treat warnings (fuzzy/hardcoded UI) as errors.")
    args = parser.parse_args()

    errors: list[str] = []
    warnings: list[str] = []

    pot_path = LOC_DIR / "messages.pot"
    if not pot_path.exists():
        errors.append(f"Missing master template: {pot_path}")
        pot_entries: dict[tuple[str, str], dict[str, Any]] = {}
    else:
        _, pot_entries = parse_po_file(pot_path)

    _, default_entries = parse_po_file(LOC_DIR / "default.po")

    if pot_entries:
        for code, nplurals in EXPECTED_LOCALES.items():
            validate_catalog(code, nplurals, pot_entries, default_entries, errors, warnings)

    lint_hardcoded_ui_strings(warnings)

    print("=== Project Star Squad Localization Validation ===")
    print(f"Catalog dir : {LOC_DIR}")
    print(f"POT entries : {len(pot_entries)}")
    print(f"Errors      : {len(errors)}")
    print(f"Warnings    : {len(warnings)}")

    if warnings:
        print("\nWarnings:")
        for w in warnings[:25]:
            print(f"  WARN  {w}")

    if errors:
        print("\nErrors:")
        for e in errors[:40]:
            print(f"  FAIL  {e}")
        return 1

    if args.strict and warnings:
        print("\nFailed because --strict is enabled and warnings were found.")
        return 1

    print("\nPASS: All localization catalogs (default, en, cs), plurals, gender rules, and placeholders verified.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
