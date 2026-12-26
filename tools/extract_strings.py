#!/usr/bin/env python3
"""
Context-aware string extraction and .po catalog synchronization tool for Project Star Squad.

Scans:
  - data/skills.json, data/challenges.json, data/tech_tree.json
  - scripts/**/*.gd for Loc.* calls and UI string keys

Outputs / updates:
  - localization/messages.pot   (master template with rich #. translator context comments)
  - localization/default.po     (auto-synced WIP source strings)
  - localization/en.po          (merges new keys without overwriting existing translations)
  - localization/cs.po          (merges new keys including gender:* variants without overwriting)
"""

from __future__ import annotations

import json
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

ROOT_DIR = Path(__file__).resolve().parent.parent
DATA_DIR = ROOT_DIR / "data"
SCRIPTS_DIR = ROOT_DIR / "scripts"
LOC_DIR = ROOT_DIR / "localization"

PLACEHOLDER_RE = re.compile(r"\{([a-zA-Z0-9_]+)\}")

# Rich translator metadata & WIP default text for every UI / gameplay string key.
# Tuple fields: (msgctxt, msgid, msgid_plural, default_singular, default_plural, translator_comments, gendered)
UI_CATALOG_SPEC: list[dict[str, Any]] = [
    # --- Disambiguated core glossary terms ---
    {
        "ctx": "role", "id": "term.tech", "default": "Tech",
        "notes": ["UI Role badge & glossary term. Disambiguated from attribute 'Tech' and tile 'Alien Tech'. Max ~14 chars."],
    },
    {
        "ctx": "attribute", "id": "term.tech", "default": "Tech",
        "notes": ["Soldier mental attribute name (hacking/EMP). Disambiguated from role 'Tech' and tile 'Alien Tech'."],
    },
    {
        "ctx": "tile_type", "id": "term.tech", "default": "Alien Tech",
        "notes": ["Mission tile type name for Alien Tech sectors. Disambiguated from role and attribute 'Tech'."],
    },
    {
        "ctx": "consumable_charge", "id": "term.charge", "default": "Charge",
        "notes": ["Consumable skill ammo charge noun (max 3 per mission). Disambiguated from action verb 'Charge!'."],
    },
    {
        "ctx": "action_verb", "id": "term.charge", "default": "Charge!",
        "notes": ["Action exclamation verb (rushing forward). Disambiguated from consumable 'Charge'."],
    },
    {
        "ctx": "role", "id": "term.role.tech_envoy", "default": "Tech / Envoy",
        "notes": ["Combined starter squad role subtitle for Pip on squad card. Max ~18 chars."],
    },
    {
        "ctx": "attribute", "id": "term.attr.brawn", "default": "Brawn",
        "notes": ["Soldier physical attribute: heavy weapons, breaching, max HP."],
    },
    {
        "ctx": "attribute", "id": "term.attr.aim", "default": "Aim",
        "notes": ["Soldier physical attribute: precision strikes, turret weak points."],
    },
    {
        "ctx": "attribute", "id": "term.attr.reflex", "default": "Reflex",
        "notes": ["Soldier physical attribute: blitzes, vaults, trap evasion."],
    },
    {
        "ctx": "attribute", "id": "term.attr.tactics", "default": "Tactics",
        "notes": ["Soldier mental attribute: ambush counters, recon scans, flanking."],
    },
    {
        "ctx": "attribute", "id": "term.attr.charm", "default": "Charm",
        "notes": ["Soldier mental attribute: alien parley, bluffing, diplomacy."],
    },
    {
        "ctx": "attribute_abbr", "id": "term.attr_abbr.brawn", "default": "BRW",
        "notes": ["Compact 3-letter abbreviation for Brawn on squad card stat line."],
    },
    {
        "ctx": "attribute_abbr", "id": "term.attr_abbr.aim", "default": "AIM",
        "notes": ["Compact 3-letter abbreviation for Aim on squad card stat line."],
    },
    {
        "ctx": "attribute_abbr", "id": "term.attr_abbr.reflex", "default": "RFL",
        "notes": ["Compact 3-letter abbreviation for Reflex on squad card stat line."],
    },
    {
        "ctx": "attribute_abbr", "id": "term.attr_abbr.tech", "default": "TCH",
        "notes": ["Compact 3-letter abbreviation for Tech attribute on squad card stat line."],
    },
    {
        "ctx": "attribute_abbr", "id": "term.attr_abbr.tactics", "default": "TAC",
        "notes": ["Compact 3-letter abbreviation for Tactics on squad card stat line."],
    },
    {
        "ctx": "attribute_abbr", "id": "term.attr_abbr.charm", "default": "CHM",
        "notes": ["Compact 3-letter abbreviation for Charm on squad card stat line."],
    },
    {
        "ctx": "attribute_abbr", "id": "term.attr_abbr.gunnery", "default": "GUN",
        "notes": ["Compact 3-letter abbreviation for Pilot Gunnery attribute."],
    },
    {
        "ctx": "attribute_abbr", "id": "term.attr_abbr.evasion", "default": "EVA",
        "notes": ["Compact 3-letter abbreviation for Pilot Evasion attribute."],
    },
    {
        "ctx": "attribute_abbr", "id": "term.attr_abbr.systems", "default": "SYS",
        "notes": ["Compact 3-letter abbreviation for Pilot Systems attribute."],
    },
    {
        "ctx": "mechanic", "id": "term.mechanic.alien_control", "default": "Alien Control",
        "notes": ["Global defeat meter (0-100). Reaches 100 = defeat."],
    },
    {
        "ctx": "mechanic", "id": "term.mechanic.war_exhaustion", "default": "Alien War Exhaustion",
        "notes": ["Hidden deterrence victory meter (0-100). Reaching 100 forces alien retreat."],
    },
    {
        "ctx": "mechanic", "id": "term.mechanic.diplomatic_trust", "default": "Diplomatic Trust",
        "notes": ["Hidden diplomatic victory meter (0-100). Unlocks Peace Summit."],
    },
    {
        "ctx": "resource", "id": "term.resource.credits", "default": "Credits",
        "notes": ["Global currency (gold sci-fi star coin)."],
    },
    {
        "ctx": "resource", "id": "term.resource.steelite", "default": "Steelite",
        "notes": ["Terran Structural T1 crafting resource (gray I-beam girder)."],
    },
    {
        "ctx": "resource", "id": "term.resource.titan_alloy", "default": "Titan-Alloy",
        "notes": ["Terran Structural T2 crafting resource (cobalt bolted armor plate)."],
    },
    {
        "ctx": "resource", "id": "term.resource.volt_cells", "default": "Volt-Cells",
        "notes": ["Terran Energy crafting resource (bright yellow battery cell)."],
    },
    {
        "ctx": "resource", "id": "term.resource.xeno_shell", "default": "Xeno-Shell",
        "notes": ["Alien Structural T1 crafting resource (emerald carapace plate)."],
    },
    {
        "ctx": "resource", "id": "term.resource.star_crystal", "default": "Star-Crystal",
        "notes": ["Alien Structural T2 crafting resource (magenta crystal cluster)."],
    },
    {
        "ctx": "resource", "id": "term.resource.plasma_core", "default": "Plasma-Core",
        "notes": ["Alien Energy crafting resource (glowing cyan energy orb)."],
    },
    # --- Top HUD & Panel Headers ---
    {
        "ctx": "", "id": "hud.mission_title", "default": "STAR SQUAD — LANDED UFO",
        "notes": ["Top-left HUD title bar banner. Keep concise (~28 chars max)."],
    },
    {
        "ctx": "", "id": "hud.radar.bearing", "default": "Objective: {direction}",
        "notes": ["Top HUD directional radar compass hint pointing to Objective tile. Placeholder {direction}: compass string."],
    },
    {
        "ctx": "", "id": "hud.radar.secured", "default": "Objective: Secured!",
        "notes": ["Top HUD radar label shown once the Objective tile is cleared."],
    },
    {"ctx": "", "id": "hud.compass.north", "default": "North", "notes": ["Compass bearing used inside hud.radar.bearing."]},
    {"ctx": "", "id": "hud.compass.south", "default": "South", "notes": ["Compass bearing used inside hud.radar.bearing."]},
    {"ctx": "", "id": "hud.compass.east", "default": "East", "notes": ["Compass bearing used inside hud.radar.bearing."]},
    {"ctx": "", "id": "hud.compass.west", "default": "West", "notes": ["Compass bearing used inside hud.radar.bearing."]},
    {"ctx": "", "id": "hud.compass.northeast", "default": "Northeast", "notes": ["Compass bearing used inside hud.radar.bearing."]},
    {"ctx": "", "id": "hud.compass.northwest", "default": "Northwest", "notes": ["Compass bearing used inside hud.radar.bearing."]},
    {"ctx": "", "id": "hud.compass.southeast", "default": "Southeast", "notes": ["Compass bearing used inside hud.radar.bearing."]},
    {"ctx": "", "id": "hud.compass.southwest", "default": "Southwest", "notes": ["Compass bearing used inside hud.radar.bearing."]},
    {"ctx": "", "id": "hud.compass.here", "default": "Here!", "notes": ["Compass bearing when selected tile is the Objective itself."]},
    {
        "ctx": "", "id": "hud.tally.xp", "default": "XP: {xp}",
        "notes": ["Top HUD XP counter. Placeholder {xp}: integer XP earned from cleared tiles."],
    },
    {
        "ctx": "", "id": "hud.tally.credits", "default": "Credits: {credits}",
        "notes": ["Top HUD Credits counter shown beside credits.png coin icon. Placeholder {credits}: integer."],
    },
    {
        "ctx": "", "id": "hud.tally.progress", "default": "Cleared: {cleared}  |  Alien Tech: {tech}",
        "notes": ["Top HUD progress summary. Placeholders {cleared}: int tiles cleared, {tech}: int Alien Tech unlocked."],
    },
    {"ctx": "", "id": "hud.button.retreat", "default": "Retreat", "notes": ["Top HUD button allowing Anytime Retreat. Max ~14 chars."]},
    {"ctx": "", "id": "hud.button.new_mission", "default": "New Test Mission", "notes": ["Top HUD button to generate a fresh mission. Max ~20 chars."]},
    {"ctx": "", "id": "hud.button.launch_new", "default": "Launch New Mission", "notes": ["Summary banner CTA button. Max ~22 chars."]},
    {"ctx": "", "id": "hud.header.squad", "default": "ACTIVE SQUAD (SELECT HERO)", "notes": ["Left panel header above soldier cards."]},
    {"ctx": "", "id": "hud.header.grid", "default": "TACTICAL SECTOR GRID (5x5)", "notes": ["Center panel header above 5x5 tile grid."]},
    {"ctx": "", "id": "hud.header.legend", "default": "Fog: ?  |  Revealed: TERRAIN / GUARD / TECH / CONTACT / LOOT / OBJ  |  Cleared: OK", "notes": ["Compact legend strip below 5x5 grid."]},
    {"ctx": "", "id": "hud.header.skills_default", "default": "SOLDIER SKILLS", "notes": ["Right panel header when no tile is selected."]},
    {
        "ctx": "", "id": "hud.header.skills_for", "default": "{soldier}'S SKILLS (SELECT TO RESOLVE)",
        "notes": ["Right panel skills header for active hero. Placeholder {soldier}: uppercase hero name."],
    },
    {"ctx": "", "id": "hud.header.log", "default": "MISSION ACTION LOG", "notes": ["Bottom action log panel header."]},
    # --- Squad Card ---
    {"ctx": "", "id": "squad.status.ko", "default": "KO!", "notes": ["Short red badge on squad card when soldier HP reaches 0."]},
    {"ctx": "", "id": "squad.hp.active", "default": "{hp}/{max_hp}", "notes": ["Squad card HP fraction. Placeholders {hp}, {max_hp}: integers."]},
    {"ctx": "", "id": "squad.hp.ko", "default": "KO (0/{max_hp})", "notes": ["Squad card HP label when soldier is knocked out. Placeholder {max_hp}: integer."]},
    {"ctx": "", "id": "squad.stats.pair", "default": "{a1} {v1} · {a2} {v2}", "notes": ["Compact 2-attribute summary on squad card."]},
    {"ctx": "", "id": "squad.stats.triple", "default": "{a1} {v1} · {a2} {v2} · {a3} {v3}", "notes": ["Compact 3-attribute summary on squad card."]},
    # --- Tile Badges, Titles & Tooltips ---
    {"ctx": "tile_badge", "id": "tile.badge.start", "default": "START", "notes": ["Short pill badge on Start tile (max 8 chars)."]},
    {"ctx": "tile_badge", "id": "tile.badge.open_terrain", "default": "TERRAIN", "notes": ["Short pill badge on Open Terrain tile (max 8 chars)."]},
    {"ctx": "tile_badge", "id": "tile.badge.alien_guard", "default": "GUARD", "notes": ["Short pill badge on Alien Guard tile (max 8 chars)."]},
    {"ctx": "tile_badge", "id": "tile.badge.alien_tech", "default": "TECH", "notes": ["Short pill badge on Alien Tech tile (max 8 chars)."]},
    {"ctx": "tile_badge", "id": "tile.badge.contact_zone", "default": "CONTACT", "notes": ["Short pill badge on Contact Zone tile (max 8 chars)."]},
    {"ctx": "tile_badge", "id": "tile.badge.loot_cache", "default": "LOOT", "notes": ["Short pill badge on Loot Cache tile (max 8 chars)."]},
    {"ctx": "tile_badge", "id": "tile.badge.objective", "default": "OBJ", "notes": ["Short pill badge on Objective tile (max 6 chars)."]},
    {"ctx": "tile_badge", "id": "tile.badge.ok", "default": "OK", "notes": ["Short pill badge on cleared tile (max 6 chars)."]},
    {"ctx": "tile_badge", "id": "tile.badge.obj_ok", "default": "OBJ OK", "notes": ["Short pill badge on cleared Objective tile (max 8 chars)."]},
    {"ctx": "tile_badge", "id": "tile.badge.fog", "default": "?", "notes": ["Fallback glyph on fogged tile when texture is absent."]},
    {"ctx": "tile_type", "id": "tile.title.start", "default": "Drop Zone", "notes": ["Readable display name for Start tile."]},
    {"ctx": "tile_type", "id": "tile.title.open_terrain", "default": "Open Terrain", "notes": ["Readable display name for Open Terrain tile."]},
    {"ctx": "tile_type", "id": "tile.title.alien_guard", "default": "Alien Guard", "notes": ["Readable display name for Alien Guard tile."]},
    {"ctx": "tile_type", "id": "tile.title.alien_tech", "default": "Alien Tech", "notes": ["Readable display name for Alien Tech tile."]},
    {"ctx": "tile_type", "id": "tile.title.contact_zone", "default": "Contact Zone", "notes": ["Readable display name for Contact Zone tile."]},
    {"ctx": "tile_type", "id": "tile.title.loot_cache", "default": "Loot Cache", "notes": ["Readable display name for Loot Cache tile."]},
    {"ctx": "tile_type", "id": "tile.title.objective", "default": "Objective", "notes": ["Readable display name for Objective tile."]},
    {
        "ctx": "badge", "id": "tile.badge.analyzed", "default": "Analyzed +{bonus}%",
        "notes": ["Badge shown on failed tiles & challenge card granting +10% retry bonus. Placeholder {bonus}: integer."],
    },
    {"ctx": "", "id": "tile.tooltip.hidden", "default": "Fogged Sector ({x}, {y}) — Clear an adjacent tile to reveal.", "notes": ["Hover tooltip on fogged tile. Placeholders {x}, {y}: grid coordinates."]},
    {"ctx": "", "id": "tile.tooltip.revealed", "default": "{name} ({x}, {y}) — Click to inspect challenge", "notes": ["Hover tooltip on revealed tile. Placeholders {name}: challenge title, {x}, {y}: coords."]},
    {"ctx": "", "id": "tile.tooltip.cleared", "default": "Cleared Sector ({x}, {y})", "notes": ["Hover tooltip on cleared tile. Placeholders {x}, {y}: coords."]},
    # --- Challenge Card & Skills ---
    {"ctx": "", "id": "challenge.empty.title", "default": "Select a Revealed Tile", "notes": ["Challenge card title when no tile is selected."]},
    {"ctx": "", "id": "challenge.empty.badge", "default": "NO TARGET", "notes": ["Challenge card badge when no tile is selected."]},
    {"ctx": "", "id": "challenge.empty.desc", "default": "Click any bright revealed tile adjacent to a cleared sector to inspect its challenge and see exact skill odds.", "notes": ["Challenge card onboarding text when no tile is selected."]},
    {"ctx": "", "id": "challenge.empty.hint", "default": "Pure player-paced tactics: pick the best hero and skill for each tile!", "notes": ["Challenge card hint reminding player of pure player-paced rules."]},
    {
        "ctx": "", "id": "challenge.penalty.base", "default": "Fail Penalty: -{damage} HP (tile stays static + grants +{bonus}% Analyzed)",
        "notes": ["Challenge fail HP loss line (no armor). Placeholders {damage}: int HP loss, {bonus}: int retry bonus."],
    },
    {
        "ctx": "", "id": "challenge.penalty.armored", "default": "Fail Penalty: -{base_damage} HP (reduced to -{mitigated_damage} HP by {soldier}'s Armor)",
        "notes": ["Challenge fail HP loss line when soldier wears armor. Placeholders {base_damage}, {mitigated_damage}: ints, {soldier}: hero name."],
    },
    {"ctx": "", "id": "challenge.approach_improvise", "default": "Improvise", "notes": ["Fallback approach label if a challenge has no approach list."]},
    {"ctx": "badge", "id": "challenge.poor_match_approach", "default": "Poor Match (Off-Approach)", "notes": ["Approach label on skill button when skill does not match any challenge approach (-20% penalty)."]},
    {"ctx": "badge", "id": "skill.badge.great_match", "default": "[Great Match!]", "notes": ["Green badge on skill button for optimal counter tags."]},
    {"ctx": "badge", "id": "skill.badge.poor_match", "default": "[Poor Match]", "notes": ["Coral badge on skill button for off-approach mismatch."]},
    {"ctx": "", "id": "skill.chance_pct", "default": "{chance}%", "notes": ["Exact success percentage on skill button. Placeholder {chance}: integer 10..98."]},
    {
        "ctx": "consumable_charge", "id": "skill.charge_count_one", "plural_id": "skill.charge_count_many",
        "default": "{count} charge", "default_plural": "{count} charges",
        "notes": ["Counted consumable charges remaining (0..3). Czech requires 3 plural forms: 1 náboj / 2-4 náboje / 0,5+ nábojů. Placeholder {count}: integer."],
    },
    {
        "ctx": "consumable_charge", "id": "skill.charges_ratio", "default": "{charges_text} / {max_charges}",
        "notes": ["Compact charge display on skill button combining pluralized {charges_text} and {max_charges} (usually 3)."],
    },
    {"ctx": "", "id": "skill.unavailable_default", "default": "Skill unavailable", "notes": ["Generic fallback reason when a skill cannot be used."]},
    {
        "ctx": "consumable_charge", "id": "skill.unavailable_no_charges", "default": "Requires {item} (0 charges left)",
        "notes": ["Disabled skill tooltip when consumable charges hit 0. Placeholder {item}: localized consumable name."],
    },
    {
        "ctx": "", "id": "skill.tooltip.breakdown",
        "default": "Base {base} + Attr +{attr} + Skill +{skill} + Gear +{gear} + Match +{match} + Analyzed +{analyzed} - Diff {diff} = {chance}%",
        "notes": ["Transparent probability breakdown tooltip on skill button. All placeholders are integers."],
    },
    # --- Action Log & Mission Summary Banners ---
    {
        "ctx": "", "id": "log.mission_deployed",
        "default": "[color=#00d4ff]Mission Deployed:[/color] Landed UFO (5x5). Select a revealed tile adjacent to Start to begin!",
        "notes": ["Initial BBCode action log line at mission start. Preserve [color=...] BBCode tags."],
    },
    {
        "ctx": "", "id": "log.tech_bank_one", "plural_id": "log.tech_bank_many",
        "default": "[color=#ffd166]Active Run Tech Bank:[/color] {count} Alien Tech unlocked (duplicates auto-convert to Credits).",
        "default_plural": "[color=#ffd166]Active Run Tech Bank:[/color] {count} Alien Tech items unlocked (duplicates auto-convert to Credits).",
        "notes": ["BBCode log line showing persistent run Alien Tech bank count. Placeholder {count}: integer."],
    },
    {
        "ctx": "", "id": "log.tile_scouted", "default": "[color=#7de2ff]Scouted ({x}, {y}):[/color] {challenge}",
        "notes": ["BBCode log line when player selects a revealed tile. Placeholders {x}, {y}: ints, {challenge}: localized challenge title."],
    },
    {
        "ctx": "", "id": "log.skill_blocked", "default": "[color=#ff9e64]Blocked:[/color] {reason}",
        "notes": ["BBCode log line when a skill attempt is rejected. Placeholder {reason}: localized reason."],
    },
    {
        "ctx": "", "id": "log.tile_success", "gendered": True,
        "default": "[color=#7ae582]SUCCESS![/color] {soldier} used [b]{skill}[/b] on {challenge} (Rolled {roll} <= {chance}%) -> +{xp} XP, +{credits} Credits.",
        "notes": [
            "BBCode log line when a soldier clears a tile challenge. Gender-sensitive in Czech (Rex: m, Nova: f, Pip: m).",
            "Placeholders: {soldier} (name), {skill} (localized skill), {challenge} (localized challenge), {roll}, {chance}, {xp}, {credits} (ints).",
        ],
    },
    {
        "ctx": "", "id": "log.alien_tech_new", "default": "[color=#e040fb]NEW Alien Tech Unlocked: {item}![/color]",
        "notes": ["BBCode suffix appended on first-time binary Alien Tech unlock. Placeholder {item}: localized Alien Tech name."],
    },
    {
        "ctx": "", "id": "log.alien_tech_duplicate", "default": "[color=#ffd166]Duplicate Alien Tech ({item}) auto-sold for +{credits} Credits![/color]",
        "notes": ["BBCode suffix appended when duplicate Alien Tech auto-liquidates into Credits. Placeholders {item}, {credits}."],
    },
    {
        "ctx": "", "id": "log.radar_reveal_one", "plural_id": "log.radar_reveal_many",
        "default": "[color=#00d4ff]Radar Sweep:[/color] Revealed {count} adjacent sector.",
        "default_plural": "[color=#00d4ff]Radar Sweep:[/color] Revealed {count} adjacent sectors.",
        "notes": ["BBCode log line after clearing a tile and revealing orthogonal neighbors. Placeholder {count}: integer."],
    },
    {
        "ctx": "", "id": "log.tile_failed", "gendered": True,
        "default": "[color=#e63946]FAILED![/color] {soldier} tried [b]{skill}[/b] on {challenge} (Rolled {roll} > {chance}%) -> -{damage} HP ({hp} HP left). Tile is now [color=#ffd166]Analyzed (+{bonus}%)[/color].",
        "notes": [
            "BBCode log line when a soldier fails a tile challenge. Gender-sensitive in Czech (Rex: m, Nova: f, Pip: m).",
            "Placeholders: {soldier}, {skill}, {challenge}, {roll}, {chance}, {damage}, {hp}, {bonus}.",
        ],
    },
    {
        "ctx": "", "id": "log.soldier_ko", "gendered": True,
        "default": "[color=#ff4d6d][b]{soldier} is KNOCKED OUT for this run![/b][/color]",
        "notes": ["BBCode alert when a soldier drops to 0 HP (KO for run, no permadeath). Gender-sensitive in Czech. Placeholder {soldier}."],
    },
    {
        "ctx": "", "id": "log.victory_one", "plural_id": "log.victory_many",
        "default": "[color=#7ae582][b]MISSION VICTORY![/b][/color] Total: {xp} XP, {credits} Credits across {count} cleared tile.",
        "default_plural": "[color=#7ae582][b]MISSION VICTORY![/b][/color] Total: {xp} XP, {credits} Credits across {count} cleared tiles.",
        "notes": ["BBCode victory summary line in action log. Placeholders {xp}, {credits}, {count}."],
    },
    {
        "ctx": "", "id": "log.retreat_one", "plural_id": "log.retreat_many",
        "default": "[color=#ffd166][b]RETREAT:[/b][/color] Squad extracted safely, keeping {xp} XP from {count} cleared tile.",
        "default_plural": "[color=#ffd166][b]RETREAT:[/b][/color] Squad extracted safely, keeping {xp} XP from {count} cleared tiles.",
        "notes": ["BBCode retreat summary line in action log. Placeholders {xp}, {count}."],
    },
    {
        "ctx": "", "id": "log.squad_ko",
        "default": "[color=#e63946][b]SQUAD WIPE:[/b][/color] All deployed soldiers reached 0 HP. No permanent death—they return healthy in future runs!",
        "notes": ["BBCode squad wipe line reinforcing GDD no-permanent-death rule."],
    },
    {"ctx": "", "id": "summary.victory.title", "default": "MISSION VICTORY! UFO COMMAND BRIDGE SECURED!", "notes": ["Green summary banner title on winning mission."]},
    {
        "ctx": "", "id": "summary.victory.body_one", "plural_id": "summary.victory.body_many",
        "default": "Cleared {count} tile | Earned {xp} XP & {credits} Credits",
        "default_plural": "Cleared {count} tiles | Earned {xp} XP & {credits} Credits",
        "notes": ["Victory banner body line. Placeholders {count}, {xp}, {credits}."],
    },
    {"ctx": "", "id": "summary.victory.tech_new", "default": "New Alien Tech: {items}", "notes": ["Victory banner suffix listing newly unlocked Alien Tech. Placeholder {items}."]},
    {"ctx": "", "id": "summary.victory.tech_dup", "default": "Liquidated Duplicates: {items}", "notes": ["Victory banner suffix listing auto-sold duplicate Alien Tech. Placeholder {items}."]},
    {"ctx": "", "id": "summary.victory.tech_dup_item", "default": "{item} (+{credits} Cr)", "notes": ["Item chip inside summary.victory.tech_dup. Placeholders {item}, {credits}."]},
    {"ctx": "", "id": "summary.retreat.title", "default": "TACTICAL RETREAT — SQUAD EXTRACTED SAFELY", "notes": ["Amber summary banner title on retreat."]},
    {
        "ctx": "", "id": "summary.retreat.body_one", "plural_id": "summary.retreat.body_many",
        "default": "Kept {xp} XP strictly from {count} already-cleared tile. Mission removed from globe.",
        "default_plural": "Kept {xp} XP strictly from {count} already-cleared tiles. Mission removed from globe.",
        "notes": ["Retreat banner body confirming partial XP retention from cleared tiles only. Placeholders {xp}, {count}."],
    },
    {"ctx": "", "id": "summary.squad_ko.title", "default": "SQUAD KNOCKED OUT — MISSION FAILED", "notes": ["Red summary banner title on squad wipe."]},
    {"ctx": "", "id": "summary.squad_ko.body", "default": "All deployed soldiers reached 0 HP (out for current run — no permanent death). Launch a new test mission to retry!", "notes": ["Squad wipe banner body reassuring kids there is no permanent character death."]},
    # --- Post-Mission Debrief & Stats Screen ---
    {"ctx": "", "id": "debrief.section.squad", "default": "SQUAD DEBRIEF", "notes": ["Post-mission debrief section header above the 3 soldier cards."]},
    {"ctx": "", "id": "debrief.section.loot", "default": "REWARDS & SALVAGE", "notes": ["Post-mission debrief card header for XP, Credits, and Resources."]},
    {"ctx": "", "id": "debrief.section.tech_impact", "default": "ALIEN TECH & GEOSCAPE IMPACT", "notes": ["Post-mission debrief card header for Alien Tech unlocks/duplicates and Geoscape meters."]},
    {"ctx": "", "id": "debrief.button.continue", "default": "Continue to Base", "notes": ["Post-mission debrief footer button returning to Base/Geoscape."]},
    {"ctx": "", "id": "debrief.button.new_mission", "default": "New Mission", "notes": ["Post-mission debrief footer CTA launching a new mission."]},
    {"ctx": "", "id": "debrief.header.victory.title", "default": "MISSION VICTORY! UFO SECURED!", "notes": ["Debrief header banner title on Outcome.VICTORY."]},
    {
        "ctx": "", "id": "debrief.header.victory.subtitle_one", "plural_id": "debrief.header.victory.subtitle_many",
        "default": "Cleared {count} sector and earned {xp} XP for Star Squad!",
        "default_plural": "Cleared {count} sectors and earned {xp} XP for Star Squad!",
        "notes": ["Debrief header subtitle on Outcome.VICTORY. Placeholders {count} (int sectors), {xp} (int XP)."],
    },
    {"ctx": "", "id": "debrief.header.retreat.title", "default": "TACTICAL RETREAT — SQUAD EXTRACTED", "notes": ["Debrief header banner title on Outcome.RETREAT."]},
    {
        "ctx": "", "id": "debrief.header.retreat.subtitle_one", "plural_id": "debrief.header.retreat.subtitle_many",
        "default": "Extracted safely with {xp} XP from {count} cleared sector.",
        "default_plural": "Extracted safely with {xp} XP from {count} cleared sectors.",
        "notes": ["Debrief header subtitle on Outcome.RETREAT emphasizing XP kept strictly from cleared tiles. Placeholders {xp}, {count}."],
    },
    {"ctx": "", "id": "debrief.header.squad_ko.title", "default": "SQUAD KNOCKED OUT — MISSION FAILED", "notes": ["Debrief header banner title on Outcome.SQUAD_KO."]},
    {
        "ctx": "", "id": "debrief.header.squad_ko.subtitle",
        "default": "Your heroes hit 0 HP for this run, but there is no permanent loss — everyone returns healthy in the next run!",
        "notes": ["Debrief header subtitle on Outcome.SQUAD_KO reassuring kids there is no permanent death."],
    },
    {"ctx": "", "id": "debrief.telemetry.sectors_label", "default": "SECTORS CLEARED", "notes": ["Debrief telemetry bar caption for cleared sectors."]},
    {
        "ctx": "", "id": "debrief.telemetry.sectors_val_one", "plural_id": "debrief.telemetry.sectors_val_many",
        "default": "{count} / {total} sector",
        "default_plural": "{count} / {total} sectors",
        "notes": ["Debrief telemetry value for cleared sectors out of total non-start tiles. Placeholders {count}, {total}."],
    },
    {"ctx": "", "id": "debrief.telemetry.accuracy_label", "default": "ACCURACY & ATTEMPTS", "notes": ["Debrief telemetry bar caption for mission accuracy and total attempts."]},
    {
        "ctx": "", "id": "debrief.telemetry.accuracy_val_one", "plural_id": "debrief.telemetry.accuracy_val_many",
        "default": "{pct}% ({count} attempt)",
        "default_plural": "{pct}% ({count} attempts)",
        "notes": ["Debrief telemetry value for accuracy percentage and attempt count. Placeholders {pct}, {count}."],
    },
    {"ctx": "", "id": "debrief.telemetry.loot_label", "default": "LOOT CACHES", "notes": ["Debrief telemetry bar caption for optional loot caches opened."]},
    {
        "ctx": "", "id": "debrief.telemetry.loot_val_one", "plural_id": "debrief.telemetry.loot_val_many",
        "default": "{count} cache",
        "default_plural": "{count} caches",
        "notes": ["Debrief telemetry value for loot caches opened. Placeholder {count}."],
    },
    {"ctx": "", "id": "debrief.telemetry.charges_label", "default": "CHARGES SPENT", "notes": ["Debrief telemetry bar caption for consumable charges spent."]},
    {
        "ctx": "badge", "id": "debrief.badge.mvp", "gendered": True,
        "default": "★ MISSION MVP",
        "notes": ["Gold badge on top-performing soldier card in debrief. Gendered in Czech (Hrdina mise vs Hrdinka mise)."],
    },
    {
        "ctx": "soldier_status", "id": "debrief.status.ready", "gendered": True,
        "default": "Ready for Action",
        "notes": ["Post-mission soldier status when hp == max_hp. Gendered in Czech (Připraven vs Připravena)."],
    },
    {
        "ctx": "soldier_status", "id": "debrief.status.wounded", "gendered": True,
        "default": "Wounded — Needs Medbay",
        "notes": ["Post-mission soldier status when 0 < hp < max_hp. Gendered in Czech (Zraněný vs Zraněná)."],
    },
    {
        "ctx": "soldier_status", "id": "debrief.status.knocked_out", "gendered": True,
        "default": "Knocked Out — Returns Healthy Next Run",
        "notes": ["Post-mission soldier status when hp <= 0 (out for current run, returns healthy next run). Gendered in Czech."],
    },
    {
        "ctx": "", "id": "debrief.soldier.clears_one", "plural_id": "debrief.soldier.clears_many",
        "default": "{count} clear",
        "default_plural": "{count} clears",
        "notes": ["Per-soldier tile clears count embedded in debrief.soldier.stats_line. Placeholder {count}."],
    },
    {
        "ctx": "", "id": "debrief.soldier.stats_line",
        "default": "{clears_text}  ·  {pct}%  ·  +{xp} XP  ·  -{damage} HP",
        "notes": ["Compact per-soldier debrief stats line. Placeholders: {clears_text}, {pct}, {xp}, {damage}."],
    },
    {
        "ctx": "", "id": "debrief.loot.xp_earned",
        "default": "+{xp} Squad XP Earned (from cleared tiles)",
        "notes": ["Debrief XP summary line. Placeholder {xp}: integer XP earned."],
    },
    {
        "ctx": "", "id": "debrief.loot.credits_total_one", "plural_id": "debrief.loot.credits_total_many",
        "default": "{count} Credit",
        "default_plural": "{count} Credits",
        "notes": ["Debrief Credits total when no duplicate Alien Tech salvage occurred. Placeholder {count}."],
    },
    {
        "ctx": "", "id": "debrief.loot.credits_split_one", "plural_id": "debrief.loot.credits_split_many",
        "default": "{total} Credit ({base} base + {dup} duplicate tech salvage)",
        "default_plural": "{total} Credits ({base} base + {dup} duplicate tech salvage)",
        "notes": ["Debrief Credits breakdown separating base mission credits from duplicate Alien Tech liquidation. Placeholders {total}, {base}, {dup}."],
    },
    {"ctx": "", "id": "debrief.loot.no_resources", "default": "No crafting resources salvaged this mission.", "notes": ["Placeholder text when resources_earned is empty."]},
    {"ctx": "", "id": "debrief.loot.resource_chip", "default": "{name} ×{count}", "notes": ["Compact resource chip text beside icon. Placeholders {name}, {count}."]},
    {"ctx": "", "id": "debrief.tech.none", "default": "No Alien Tech recovered on this mission.", "notes": ["Placeholder text when alien_tech_discoveries is empty."]},
    {"ctx": "", "id": "debrief.tech.new_unlock", "default": "✓ NEW TECH UNLOCKED: {item}", "notes": ["Debrief line for first-time binary Alien Tech unlock. Placeholder {item}."]},
    {
        "ctx": "", "id": "debrief.tech.duplicate_sold_one", "plural_id": "debrief.tech.duplicate_sold_many",
        "default": "⇄ DUPLICATE SOLD: {item} (+{count} Credit)",
        "default_plural": "⇄ DUPLICATE SOLD: {item} (+{count} Credits)",
        "notes": ["Debrief line for auto-liquidated duplicate Alien Tech. Placeholders {item}, {count} (credits)."],
    },
    {"ctx": "", "id": "debrief.impact.meter_line", "default": "{meter}: {delta}", "notes": ["Geoscape meter delta row. Placeholders {meter} (localized meter name), {delta} (signed int)."]},
    {"ctx": "", "id": "debrief.impact.et_completed_goal", "default": "⚠ Extraterrestrials completed their Geoscape objective unopposed.", "notes": ["Warning line shown on Retreat or Squad KO explaining the ET completed its globe goal."]},
    # --- Dynamic Mission Title ---
    {"ctx": "", "id": "hud.mission_title_dynamic", "default": "STAR SQUAD — {mission_type}", "notes": ["Top-left HUD banner for tactical missions launched from Geoscape. Placeholder {mission_type}: localized site title uppercase."]},
    # --- Geoscape Globe, Bases, UFOs, Crisis Forecast ---
    {"ctx": "", "id": "geoscape.title", "default": "STAR SQUAD — GEOSCAPE", "notes": ["Top-left Geoscape globe title."]},
    {"ctx": "", "id": "geoscape.clock", "default": "Day {day} · {hour}:00", "notes": ["Top HUD Geoscape game clock. Placeholders {day}: int, {hour}: zero-padded 00..23."]},
    {"ctx": "", "id": "geoscape.speed.pause", "default": "||", "notes": ["Pause speed button glyph."]},
    {"ctx": "", "id": "geoscape.speed.1x", "default": "1x", "notes": ["Normal speed button label."]},
    {"ctx": "", "id": "geoscape.speed.2x", "default": "2x", "notes": ["Fast speed button label."]},
    {"ctx": "", "id": "geoscape.speed.4x", "default": "4x", "notes": ["Ultra speed button label."]},
    {"ctx": "", "id": "geoscape.hud.alien_control", "default": "Alien Control: {pct}%", "notes": ["Top HUD Alien Control meter label. Placeholder {pct}: 0..100."]},
    {"ctx": "", "id": "geoscape.hud.exhaustion", "default": "Exhaustion: {pct}%", "notes": ["Top HUD Alien War Exhaustion badge (shown only once revealed)."]},
    {"ctx": "", "id": "geoscape.hud.trust", "default": "Trust: {pct}%", "notes": ["Top HUD Diplomatic Trust badge (shown only once revealed)."]},
    {
        "ctx": "", "id": "geoscape.hud.funding_one", "plural_id": "geoscape.hud.funding_many",
        "default": "Next Funding: {net} Cr ({count} hr)",
        "default_plural": "Next Funding: {net} Cr ({count} hrs)",
        "notes": ["Top HUD continental funding projection. Placeholders {net} (signed int), {count} (hours remaining)."],
    },
    {"ctx": "", "id": "geoscape.header.log", "default": "GEOSCAPE EVENT LOG", "notes": ["Header above Geoscape event log."]},
    {"ctx": "", "id": "geoscape.header.facilities", "default": "BASE FACILITIES", "notes": ["Right inspector section header for base facilities."]},
    {"ctx": "", "id": "geoscape.header.soldiers", "default": "STATIONED SOLDIERS", "notes": ["Right inspector section header for stationed soldiers."]},
    {"ctx": "", "id": "geoscape.header.pilots_craft", "default": "PILOTS & CRAFT", "notes": ["Right inspector section header for pilots and fighters."]},
    {"ctx": "", "id": "geoscape.header.pick_squad", "default": "SELECT SQUAD (1–3 HEROES)", "notes": ["Mission site inspector squad picker header."]},
    {"ctx": "", "id": "geoscape.base.hq_name", "default": "Star HQ", "notes": ["Default starting HQ base name in Europe."]},
    {"ctx": "", "id": "geoscape.base.outpost_name", "default": "Outpost {num}", "notes": ["Default name for newly built regional base. Placeholder {num}."]},
    {"ctx": "", "id": "geoscape.craft.fighter_default", "default": "Star Dart 1", "notes": ["Starter interceptor fighter name."]},
    {"ctx": "", "id": "geoscape.craft.transport_default", "default": "Comet Shuttle 1", "notes": ["Starter squad transport shuttle name."]},
    {"ctx": "", "id": "geoscape.craft_status.ready", "default": "Ready", "notes": ["Craft status at base."]},
    {"ctx": "", "id": "geoscape.craft_status.intercepting", "default": "Intercepting", "notes": ["Fighter flying toward UFO."]},
    {"ctx": "", "id": "geoscape.craft_status.engaged", "default": "Engaged", "notes": ["Fighter in contact with UFO."]},
    {"ctx": "", "id": "geoscape.craft_status.returning", "default": "Returning", "notes": ["Craft flying back to home base."]},
    {"ctx": "", "id": "geoscape.craft_status.destroyed", "default": "Destroyed", "notes": ["Fighter lost at 0 HP."]},
    # Continents
    {"ctx": "continent", "id": "geoscape.continent.north_america", "default": "North America", "notes": ["Globe continent name."]},
    {"ctx": "continent", "id": "geoscape.continent.south_america", "default": "South America", "notes": ["Globe continent name."]},
    {"ctx": "continent", "id": "geoscape.continent.europe", "default": "Europe", "notes": ["Globe continent name."]},
    {"ctx": "continent", "id": "geoscape.continent.africa", "default": "Africa", "notes": ["Globe continent name."]},
    {"ctx": "continent", "id": "geoscape.continent.asia", "default": "Asia", "notes": ["Globe continent name."]},
    {"ctx": "continent", "id": "geoscape.continent.australia", "default": "Australia", "notes": ["Globe continent name."]},
    # Facilities
    {"ctx": "facility", "id": "geoscape.facility.soldier_quarters", "default": "Soldier Quarters", "notes": ["Base facility name."]},
    {"ctx": "facility", "id": "geoscape.facility.pilot_hangar", "default": "Pilot Hangar", "notes": ["Base facility name."]},
    {"ctx": "facility", "id": "geoscape.facility.research_lab", "default": "Research Lab", "notes": ["Base facility name."]},
    {"ctx": "facility", "id": "geoscape.facility.workshop", "default": "Workshop", "notes": ["Base facility name."]},
    {"ctx": "facility", "id": "geoscape.facility.storage", "default": "Storage", "notes": ["Base facility name."]},
    {"ctx": "facility", "id": "geoscape.facility.radar_array", "default": "Radar Array", "notes": ["Base facility name (enables UFO detection ring)."]},
    {"ctx": "facility", "id": "geoscape.facility.medbay", "default": "Medbay", "notes": ["Base facility name (speeds soldier HP recovery)."]},
    {
        "ctx": "", "id": "geoscape.facility.building_one", "plural_id": "geoscape.facility.building_many",
        "default": "Building {name} ({count} hr left)",
        "default_plural": "Building {name} ({count} hrs left)",
        "notes": ["Facility construction queue progress line."],
    },
    # UFO Goals & Mission Sites
    {"ctx": "ufo_goal", "id": "geoscape.goal.scout", "default": "Scout", "notes": ["ET goal: scout (+3 Alien Control if ignored)."]},
    {"ctx": "ufo_goal", "id": "geoscape.goal.harvest", "default": "Harvest", "notes": ["ET goal: harvest (spawns landed_ufo)."]},
    {"ctx": "ufo_goal", "id": "geoscape.goal.propaganda", "default": "Propaganda", "notes": ["ET goal: propaganda (+6 Alien Control if ignored)."]},
    {"ctx": "ufo_goal", "id": "geoscape.goal.construct_outpost", "default": "Build Outpost", "notes": ["ET goal: construct_outpost (spawns alien_outpost)."]},
    {"ctx": "ufo_goal", "id": "geoscape.goal.raid", "default": "City Raid", "notes": ["ET goal: raid (spawns city_crisis)."]},
    {"ctx": "map_tag", "id": "geoscape.site_tag.crashed_ufo", "default": "CRASH", "notes": ["Compact map pin label for crashed_ufo."]},
    {"ctx": "map_tag", "id": "geoscape.site_tag.landed_ufo", "default": "UFO", "notes": ["Compact map pin label for landed_ufo."]},
    {"ctx": "map_tag", "id": "geoscape.site_tag.city_crisis", "default": "RAID!", "notes": ["Compact map pin label for city_crisis."]},
    {"ctx": "map_tag", "id": "geoscape.site_tag.alien_outpost", "default": "OUTPOST", "notes": ["Compact map pin label for alien_outpost."]},
    {"ctx": "", "id": "geoscape.site_title.crashed_ufo", "default": "Crashed UFO", "notes": ["Mission site title."]},
    {"ctx": "", "id": "geoscape.site_title.landed_ufo", "default": "Landed UFO", "notes": ["Mission site title."]},
    {"ctx": "", "id": "geoscape.site_title.city_crisis", "default": "City Crisis", "notes": ["Mission site title."]},
    {"ctx": "", "id": "geoscape.site_title.alien_outpost", "default": "Alien Outpost", "notes": ["Mission site title."]},
    {
        "ctx": "", "id": "geoscape.site.expires_one", "plural_id": "geoscape.site.expires_many",
        "default": "Expires in {count} hr (+{penalty}% Alien Control if ignored)",
        "default_plural": "Expires in {count} hrs (+{penalty}% Alien Control if ignored)",
        "notes": ["Mission site urgency timer line."],
    },
    {"ctx": "", "id": "geoscape.ufo.title", "default": "UFO — {goal}", "notes": ["UFO inspector header. Placeholder {goal}."]},
    {"ctx": "", "id": "geoscape.ufo.details", "default": "Threat Tier {tier}  ·  Heading to {continent}", "notes": ["UFO inspector details."]},
    # Roster lines (including gendered pilot status)
    {"ctx": "", "id": "geoscape.roster.unit_line", "default": "{name} ({hp}/{max_hp} HP) — {status}", "notes": ["Soldier row in Base inspector."]},
    {"ctx": "", "id": "geoscape.roster.pilot_line", "default": "{name} — {status} ({xp} XP)", "notes": ["Pilot row in Base inspector."]},
    {"ctx": "", "id": "geoscape.roster.fighter_line", "default": "{name} ({hp}/{max_hp} HP) · {status}", "notes": ["Fighter row in Base inspector."]},
    {"ctx": "", "id": "geoscape.roster.squad_pick", "default": "{name} ({hp}/{max_hp} HP)", "notes": ["Squad selection checkbox label."]},
    {"ctx": "pilot_status", "id": "geoscape.pilot.ready", "gendered": True, "default": "Ready to Fly", "notes": ["Pilot active status in Base inspector. Gendered in Czech."]},
    {"ctx": "pilot_status", "id": "geoscape.pilot.ko", "gendered": True, "default": "Knocked Out (Next Run)", "notes": ["Pilot KO status in Base inspector. Gendered in Czech."]},
    # Buttons & Banners
    {"ctx": "", "id": "geoscape.button.veteran_restart", "default": "Start New Run with Veterans", "notes": ["CTA button on Red Emergency / Run End."]},
    {"ctx": "", "id": "geoscape.button.cancel", "default": "Cancel", "notes": ["Cancel base placement button."]},
    {"ctx": "", "id": "geoscape.button.build_new_base", "default": "Build New Base ({credits} Cr, {steelite} Steelite)", "notes": ["Base inspector button entering placement mode."]},
    {"ctx": "", "id": "geoscape.button.spawn_test_ufo", "default": "Spawn Test UFO", "notes": ["Debug convenience button spawning UFO inside radar."]},
    {"ctx": "", "id": "geoscape.button.build_facility", "default": "Build {name} ({credits} Cr)", "notes": ["Quick build facility button."]},
    {"ctx": "", "id": "geoscape.button.launch_fighter", "default": "Launch Fighter ({pilot})", "notes": ["UFO inspector button dispatching fighter + pilot."]},
    {"ctx": "", "id": "geoscape.button.no_fighter_ready", "default": "No Ready Fighter / Pilot", "notes": ["Disabled UFO launch button."]},
    {"ctx": "", "id": "geoscape.button.transport_busy", "default": "Transport In Flight", "notes": ["Disabled site deploy button."]},
    {
        "ctx": "", "id": "geoscape.button.launch_transport_one", "plural_id": "geoscape.button.launch_transport_many",
        "default": "Launch Transport ({count} Hero)",
        "default_plural": "Launch Transport ({count} Heroes)",
        "notes": ["Mission site deploy button with selected squad count."],
    },
    {"ctx": "", "id": "geoscape.banner.place_base", "default": "Click any continent on the map to build a new base ({credits} Cr, {steelite} Steelite).", "notes": ["Top banner when in base placement mode."]},
    # Crisis Forecast & Endings
    {"ctx": "", "id": "geoscape.crisis.badge_yellow", "default": "⚠ YELLOW ALERT", "notes": ["Top HUD Crisis Forecast yellow pill."]},
    {"ctx": "", "id": "geoscape.crisis.badge_red", "default": "🚨 RED EMERGENCY", "notes": ["Top HUD Crisis Forecast red pill."]},
    {"ctx": "", "id": "geoscape.crisis.yellow_control", "default": "⚠ Crisis Forecast: Alien Control is dangerously high (70%+). Intercept UFOs and clear sites!", "notes": ["Yellow alert banner."]},
    {"ctx": "", "id": "geoscape.crisis.yellow_negative_income", "default": "⚠ Crisis Forecast: Next funding cycle is projected to lose Credits.", "notes": ["Yellow alert banner."]},
    {"ctx": "", "id": "geoscape.crisis.yellow_low_squad", "default": "⚠ Crisis Forecast: Only 2 or fewer active soldiers remain in your roster.", "notes": ["Yellow alert banner."]},
    {"ctx": "", "id": "geoscape.crisis.red_control_no_fighters", "default": "🚨 Critical Point: Alien Control is above 85% with no operational Fighters. You can restart with your Veterans anytime!", "notes": ["Red emergency banner."]},
    {"ctx": "", "id": "geoscape.crisis.red_bankruptcy", "default": "🚨 Critical Point: Bankruptcy is imminent next funding cycle. Start a fresh run with your Veterans!", "notes": ["Red emergency banner."]},
    {"ctx": "", "id": "geoscape.crisis.red_no_soldiers", "default": "🚨 Critical Point: Zero active soldiers remain and funding is too low to recruit. Start a fresh run with your Veterans!", "notes": ["Red emergency banner."]},
    {"ctx": "", "id": "geoscape.run_end.victory_exhaustion", "default": "★ VICTORY! The invaders are exhausted and retreating from Earth! Start a new run with your Veterans!", "notes": ["Harassment/Deterrence Victory banner."]},
    {"ctx": "", "id": "geoscape.run_end.defeat_control", "default": "Run Ended: Alien Control reached 100%. Your Veterans are ready for a fresh campaign!", "notes": ["Defeat banner (control)."]},
    {"ctx": "", "id": "geoscape.run_end.defeat_bankrupt", "default": "Run Ended: Funding collapsed. Your Veterans are ready for a fresh campaign!", "notes": ["Defeat banner (bankrupt)."]},
    {"ctx": "", "id": "geoscape.run_end.defeat_squad", "default": "Run Ended: All soldiers are knocked out for this run. They return healthy in a new run!", "notes": ["Defeat banner (squad)."]},
    # Geoscape Logs & Errors
    {"ctx": "", "id": "geoscape.log.ufo_detected", "default": "[color=#ffd166]RADAR CONTACT:[/color] {goal} UFO detected heading for {continent}!", "notes": ["Geoscape BBCode log."]},
    {"ctx": "", "id": "geoscape.log.ufo_goal_hit", "default": "[color=#e63946]ET Activity:[/color] Unstopped UFO over {continent} raised Alien Control by +{delta}%.", "notes": ["Geoscape BBCode log."]},
    {"ctx": "", "id": "geoscape.log.site_spawned", "default": "[color=#00d4ff]NEW SITE:[/color] {site} is ready for squad deployment.", "notes": ["Geoscape BBCode log."]},
    {"ctx": "", "id": "geoscape.log.site_expired", "default": "[color=#e63946]SITE LOST:[/color] {site} expired (+{delta}% Alien Control).", "notes": ["Geoscape BBCode log."]},
    {"ctx": "", "id": "geoscape.log.fighter_launched", "gendered": True, "default": "[color=#7ae582]INTERCEPT:[/color] {pilot} scrambled to intercept the UFO!", "notes": ["Geoscape BBCode log when launching a fighter. Gendered in Czech (Vega vyrazila / Buzz vyrazil)."]},
    {"ctx": "", "id": "geoscape.log.interception_ready", "default": "[color=#ffd166]CONTACT:[/color] Fighter locked onto target!", "notes": ["Geoscape BBCode log."]},
    {"ctx": "", "id": "geoscape.log.transport_launched", "default": "[color=#3a86ff]DEPLOYING:[/color] Squad transport en route to mission site.", "notes": ["Geoscape BBCode log."]},
    {"ctx": "", "id": "geoscape.log.mission_ready", "default": "[color=#00d4ff]ARRIVAL:[/color] Transport reached the mission site!", "notes": ["Geoscape BBCode log."]},
    {"ctx": "", "id": "geoscape.log.debrief_applied", "default": "[color=#7ae582]DEBRIEF FILED:[/color] +{credits} Credits, Alien Control delta {delta}%.", "notes": ["Geoscape BBCode log."]},
    {
        "ctx": "", "id": "geoscape.log.funding_one", "plural_id": "geoscape.log.funding_many",
        "default": "[color=#ffd166]FUNDING CYCLE:[/color] Net {count} Credit transferred.",
        "default_plural": "[color=#ffd166]FUNDING CYCLE:[/color] Net {count} Credits transferred.",
        "notes": ["Geoscape BBCode log on 72h funding payout."],
    },
    {"ctx": "", "id": "geoscape.log.facility_started", "default": "[color=#00d4ff]CONSTRUCTION:[/color] Started building {name}.", "notes": ["Geoscape BBCode log."]},
    {"ctx": "", "id": "geoscape.log.facility_completed", "default": "[color=#7ae582]COMPLETE:[/color] {name} is now online!", "notes": ["Geoscape BBCode log."]},
    {"ctx": "", "id": "geoscape.log.base_built", "default": "[color=#7ae582]NEW BASE:[/color] Regional outpost founded in {continent} (Quarters + Storage).", "notes": ["Geoscape BBCode log."]},
    {"ctx": "", "id": "geoscape.log.exhaustion_revealed", "default": "[color=#e040fb]INTERCEPTED CHATTER:[/color] Alien War Exhaustion meter revealed! Keep wearing them down!", "notes": ["Geoscape BBCode log when hidden meter reaches 30%."]},
    {"ctx": "", "id": "geoscape.error.invalid_continent", "default": "Click directly on a continent to place a base.", "notes": ["Error message."]},
    {"ctx": "", "id": "geoscape.error.not_enough_credits", "default": "Not enough Credits.", "notes": ["Error message."]},
    {"ctx": "", "id": "geoscape.error.not_enough_steelite", "default": "Not enough Steelite.", "notes": ["Error message."]},
    {"ctx": "", "id": "geoscape.error.not_enough_volt_cells", "default": "Not enough Volt-Cells.", "notes": ["Error message."]},
    {"ctx": "", "id": "geoscape.error.base_not_found", "default": "Base not found.", "notes": ["Error message."]},
    {"ctx": "", "id": "geoscape.error.invalid_facility", "default": "Invalid facility.", "notes": ["Error message."]},
    {"ctx": "", "id": "geoscape.error.facility_exists", "default": "Facility is already built.", "notes": ["Error message."]},
    {"ctx": "", "id": "geoscape.error.facility_queued", "default": "Facility is already under construction.", "notes": ["Error message."]},
    {"ctx": "", "id": "geoscape.error.invalid_dispatch", "default": "Cannot dispatch: invalid target or craft.", "notes": ["Error message."]},
    {"ctx": "", "id": "geoscape.error.fighter_busy", "default": "Fighter is unavailable.", "notes": ["Error message."]},
    {"ctx": "", "id": "geoscape.error.pilot_ko", "default": "Pilot is knocked out for this run.", "notes": ["Error message."]},
    {"ctx": "", "id": "geoscape.error.ufo_undetected", "default": "UFO is outside radar range.", "notes": ["Error message."]},
    {"ctx": "", "id": "geoscape.error.transport_busy", "default": "Transport is already in flight.", "notes": ["Error message."]},
    {"ctx": "", "id": "geoscape.error.invalid_squad_size", "default": "Select 1 to 3 active soldiers.", "notes": ["Error message."]},
    {"ctx": "", "id": "geoscape.error.soldier_ko", "default": "One or more selected soldiers are knocked out.", "notes": ["Error message."]},
    # --- Interception Modal & Pilot Skills (Gendered Outcomes) ---
    {"ctx": "", "id": "intercept.title", "default": "AIR INTERCEPTION", "notes": ["Interception modal title."]},
    {"ctx": "", "id": "intercept.ufo_badge", "default": "Tier {tier} · {goal}", "notes": ["UFO badge inside interception modal."]},
    {"ctx": "", "id": "intercept.pilot_header", "default": "Pilot {pilot} — {fighter}", "notes": ["Pilot card header."]},
    {"ctx": "", "id": "intercept.pilot_attrs", "default": "Gunnery: {gunnery}  ·  Evasion: {evasion}  ·  Systems: {systems}", "notes": ["Pilot attribute summary."]},
    {"ctx": "", "id": "intercept.fighter_hp", "default": "Hull: {hp}/{max_hp} HP", "notes": ["Fighter HP bar readout."]},
    {"ctx": "", "id": "intercept.button.break_off", "default": "Break Off", "notes": ["Cancel interception button."]},
    {"ctx": "", "id": "intercept.button.close", "default": "Return to Globe", "notes": ["Close interception result button."]},
    {"ctx": "", "id": "intercept.error.unavailable", "default": "Pilot or Fighter unavailable.", "notes": ["Error message when pilot is KO or fighter destroyed."]},
    {"ctx": "", "id": "intercept.skill.overcharge_laser.name", "default": "Overcharge Laser", "notes": ["Pilot skill name (gunnery)."]},
    {"ctx": "", "id": "intercept.skill.overcharge_laser.desc", "default": "Heavy burst targeting engines for a higher crash-land chance.", "notes": ["Pilot skill description."]},
    {"ctx": "", "id": "intercept.skill.barrel_roll_strike.name", "default": "Barrel Roll Strike", "notes": ["Pilot skill name (evasion)."]},
    {"ctx": "", "id": "intercept.skill.barrel_roll_strike.desc", "default": "Evasive pass that reduces fighter damage on failure by 1.", "notes": ["Pilot skill description."]},
    {"ctx": "", "id": "intercept.skill.emp_lock.name", "default": "EMP Lock", "notes": ["Pilot skill name (systems)."]},
    {"ctx": "", "id": "intercept.skill.emp_lock.desc", "default": "Scrambles alien electronics for heavy Alien War Exhaustion on success.", "notes": ["Pilot skill description."]},
    {"ctx": "", "id": "intercept.skill.odds_line", "default": "Success: {success}%  ·  Crash-Land: {crash}%", "notes": ["Interception skill button odds line."]},
    {"ctx": "", "id": "intercept.skill.subline", "default": "{desc} (Fail: -{dmg} HP)", "notes": ["Interception skill button description and fail HP damage."]},
    {"ctx": "", "id": "intercept.result.crash_landed", "gendered": True, "default": "CRITICAL HIT! {pilot} crash-landed the UFO! New Crashed UFO mission spawned (+{xp} Pilot XP).", "notes": ["Gendered pilot interception outcome (Vega sestřelila / Buzz sestřelil)."]},
    {"ctx": "", "id": "intercept.result.destroyed", "gendered": True, "default": "DIRECT HIT! {pilot} destroyed the UFO (+{credits} Cr, +{exhaustion} Exhaustion, +{xp} Pilot XP).", "notes": ["Gendered pilot interception outcome."]},
    {"ctx": "", "id": "intercept.result.failed", "gendered": True, "default": "GLANCING PASS! {pilot}'s fighter took -{dmg} HP ({hp} HP left).", "notes": ["Gendered pilot interception failure outcome."]},
    {"ctx": "", "id": "intercept.result.pilot_ko", "gendered": True, "default": "CRAFT LOST! Fighter took -{dmg} HP and {pilot} was knocked out for the rest of this run (returns healthy next run!).", "notes": ["Gendered pilot KO outcome (Vega byla vyřazena / Buzz byl vyřazen)."]},
    # --- Additional Geoscape hooks for Base Manager ---
    {"ctx": "", "id": "geoscape.button.open_base_manager", "default": "Base Manager", "notes": ["Top HUD button opening Base Manager screen."]},
    {"ctx": "", "id": "geoscape.hud.ops_status", "default": "Lab: {lab} | Workshop: {workshop}", "notes": ["Top HUD compact active research and workshop counter."]},
    {"ctx": "facility", "id": "geoscape.facility.training_gym", "default": "Training Gym", "notes": ["Tech-gated facility granting passive XP."]},
    {"ctx": "facility", "id": "geoscape.facility.advanced_medbay", "default": "Advanced Medbay", "notes": ["Tech-gated upgraded Medbay."]},
    {"ctx": "facility", "id": "geoscape.facility.hyper_radar", "default": "Hyper Radar", "notes": ["Tech-gated extended radar array."]},
    {"ctx": "pilot_attr", "id": "geoscape.pilot_attr.gunnery", "default": "Gunnery", "notes": ["Pilot attribute label."]},
    {"ctx": "pilot_attr", "id": "geoscape.pilot_attr.evasion", "default": "Evasion", "notes": ["Pilot attribute label."]},
    {"ctx": "pilot_attr", "id": "geoscape.pilot_attr.systems", "default": "Systems", "notes": ["Pilot attribute label."]},
    {"ctx": "", "id": "geoscape.site_title.mothership_finale", "default": "Mothership Finale", "notes": ["Special endgame mission site title."]},
    {"ctx": "", "id": "geoscape.site_title.peace_summit", "default": "Peace Summit", "notes": ["Special diplomatic mission site title."]},
    {"ctx": "", "id": "geoscape.log.research_completed", "default": "[color=#00d4ff]BREAKTHROUGH:[/color] Research finished: {tech}!", "notes": ["Geoscape BBCode log."]},
    {"ctx": "", "id": "geoscape.log.manufacturing_completed", "default": "[color=#7ae582]WORKSHOP:[/color] Produced {count}× {item} into global Storage.", "notes": ["Geoscape BBCode log."]},
    {"ctx": "", "id": "geoscape.log.consumable_low_stock", "default": "[color=#ffd166]LOW STOCK:[/color] {soldier}'s {skill} refilled to {charges}/{max} charges.", "notes": ["Geoscape BBCode log warning."]},
    {"ctx": "", "id": "geoscape.log.special_mission_unlocked", "default": "[color=#e040fb]SPECIAL MISSION:[/color] {mission} is now available on the globe!", "notes": ["Geoscape BBCode log."]},
    # --- Base Manager Screen ---
    {"ctx": "", "id": "base.title", "default": "STAR SQUAD — BASE MANAGER", "notes": ["Base Manager header title."]},
    {"ctx": "", "id": "base.button.return", "default": "Return to Geoscape", "notes": ["Header button returning to globe."]},
    {"ctx": "", "id": "base.header.staff", "default": "Scientists: {sci_idle}/{sci_total} idle  ·  Technicians: {tech_idle}/{tech_total} idle", "notes": ["Base Manager top bar staff readout."]},
    {"ctx": "", "id": "base.tab.facilities", "default": "Facilities & Staff", "notes": ["Tab 1 title."]},
    {"ctx": "", "id": "base.tab.research", "default": "Research Lab", "notes": ["Tab 2 title."]},
    {"ctx": "", "id": "base.tab.workshop", "default": "Workshop & Storage", "notes": ["Tab 3 title."]},
    {"ctx": "", "id": "base.tab.roster", "default": "Roster & Hangar", "notes": ["Tab 4 title."]},
    {
        "ctx": "", "id": "base.staff.scientists_one", "plural_id": "base.staff.scientists_many",
        "default": "Global Scientists: {count} scientist / {cap}",
        "default_plural": "Global Scientists: {count} scientists / {cap}",
        "notes": ["Global scientists pool readout with capacity."],
    },
    {
        "ctx": "", "id": "base.staff.technicians_one", "plural_id": "base.staff.technicians_many",
        "default": "Global Technicians: {count} technician / {cap}",
        "default_plural": "Global Technicians: {count} technicians / {cap}",
        "notes": ["Global technicians pool readout with capacity."],
    },
    {"ctx": "", "id": "base.button.hire_scientist", "default": "Hire Scientist ({credits} Cr)", "notes": ["Hire scientist button."]},
    {"ctx": "", "id": "base.button.hire_technician", "default": "Hire Technician ({credits} Cr)", "notes": ["Hire technician button."]},
    {"ctx": "", "id": "base.header.base_facilities", "default": "BASE FACILITIES", "notes": ["Facilities section header."]},
    {"ctx": "", "id": "base.facility.status_built", "default": "✓ Online", "notes": ["Built facility status."]},
    {"ctx": "", "id": "base.facility.cost_line", "default": "Cost: {credits} Cr  ·  Build Time: {hours} hrs", "notes": ["Facility cost and build time."]},
    {"ctx": "", "id": "base.facility.locked_tech", "default": "Requires: {tech}", "notes": ["Locked facility button label."]},
    {"ctx": "", "id": "base.button.build", "default": "Build Facility", "notes": ["Build facility button."]},
    {"ctx": "", "id": "base.header.research_projects", "default": "SHARED RESEARCH PROJECTS", "notes": ["Research tab left header."]},
    {"ctx": "", "id": "base.research.empty", "default": "No new research projects available yet. Recover Alien Tech from missions!", "notes": ["Empty research state."]},
    {"ctx": "", "id": "base.research.breakthrough_badge", "default": "Breakthrough: {label}", "notes": ["Friendly qualitative breakthrough indicator."]},
    {"ctx": "", "id": "base.breakthrough.low", "default": "Low", "notes": ["Breakthrough tier."]},
    {"ctx": "", "id": "base.breakthrough.good", "default": "Good", "notes": ["Breakthrough tier."]},
    {"ctx": "", "id": "base.breakthrough.high", "default": "High", "notes": ["Breakthrough tier."]},
    {"ctx": "", "id": "base.breakthrough.imminent", "default": "Imminent!", "notes": ["Breakthrough tier."]},
    {
        "ctx": "", "id": "base.research.progress_one", "plural_id": "base.research.progress_many",
        "default": "{count} scientist assigned  ·  {hours} hrs spent",
        "default_plural": "{count} scientists assigned  ·  {hours} hrs spent",
        "notes": ["Active research allocation and hours spent."],
    },
    {"ctx": "", "id": "base.header.alien_tech_bank", "default": "ALIEN TECH COLLECTION", "notes": ["Binary alien tech list header."]},
    {"ctx": "", "id": "base.alien_tech.owned", "default": "✓ {item}", "notes": ["Collected binary Alien Tech item."]},
    {"ctx": "", "id": "base.alien_tech.missing", "default": "? {item}", "notes": ["Undiscovered binary Alien Tech item."]},
    {"ctx": "", "id": "base.header.completed_research", "default": "COMPLETED RESEARCH", "notes": ["Completed research header."]},
    {"ctx": "", "id": "base.header.blueprints", "default": "UNLOCKED BLUEPRINTS", "notes": ["Workshop left header."]},
    {"ctx": "", "id": "base.workshop.no_blueprints", "default": "Research technologies in the Lab to unlock crafting blueprints.", "notes": ["Empty workshop state."]},
    {
        "ctx": "", "id": "base.workshop.blueprint_meta_one", "plural_id": "base.workshop.blueprint_meta_many",
        "default": "Yields {count} item  ·  {credits} Cr  ·  {hours} work hrs",
        "default_plural": "Yields {count} items  ·  {credits} Cr  ·  {hours} work hrs",
        "notes": ["Blueprint yield, credit cost, and work hours."],
    },
    {"ctx": "", "id": "base.button.start_production", "default": "Start Production", "notes": ["Start workshop order button."]},
    {"ctx": "", "id": "base.header.mfg_queue", "default": "ACTIVE MANUFACTURING QUEUE", "notes": ["Workshop queue header."]},
    {"ctx": "", "id": "base.workshop.queue_empty", "default": "Workshop queue is idle.", "notes": ["Empty queue text."]},
    {
        "ctx": "", "id": "base.workshop.order_techs_one", "plural_id": "base.workshop.order_techs_many",
        "default": "{count} technician assigned",
        "default_plural": "{count} technicians assigned",
        "notes": ["Active workshop order technician count."],
    },
    {"ctx": "", "id": "base.button.cancel_order", "default": "Cancel (Refund)", "notes": ["Cancel manufacturing order button."]},
    {"ctx": "", "id": "base.header.global_storage", "default": "GLOBAL STORAGE", "notes": ["Global storage inventory header."]},
    {"ctx": "", "id": "base.header.soldiers", "default": "STATIONED SOLDIERS", "notes": ["Roster tab soldiers header."]},
    {"ctx": "", "id": "base.header.pilots_hangar", "default": "PILOTS & FIGHTER HANGAR", "notes": ["Roster tab pilots & hangar header."]},
    {"ctx": "", "id": "base.button.recruit_soldier", "default": "Recruit {role} ({credits} Cr)", "notes": ["Recruit soldier button."]},
    {"ctx": "", "id": "base.button.recruit_pilot", "default": "Recruit Pilot ({credits} Cr)", "notes": ["Recruit pilot button."]},
    {"ctx": "", "id": "base.roster.soldier_header", "default": "{name}  ·  {hp}/{max_hp} HP  ·  {xp} XP  ·  {status}", "notes": ["Soldier card header."]},
    {"ctx": "", "id": "base.roster.pilot_header", "default": "{name}  ·  {xp} XP  ·  {status}", "notes": ["Pilot card header."]},
    {"ctx": "unit_assignment", "id": "base.assignment.duty", "gendered": True, "default": "On Duty", "notes": ["Unit assignment status. Gendered in Czech."]},
    {"ctx": "unit_assignment", "id": "base.assignment.medbay", "gendered": True, "default": "In Medbay", "notes": ["Unit assignment status. Gendered in Czech."]},
    {"ctx": "unit_assignment", "id": "base.assignment.training_gym", "gendered": True, "default": "In Training", "notes": ["Unit assignment status. Gendered in Czech."]},
    {"ctx": "", "id": "base.assign_btn.duty", "default": "Duty", "notes": ["Assignment toggle button."]},
    {"ctx": "", "id": "base.assign_btn.medbay", "default": "Medbay", "notes": ["Assignment toggle button."]},
    {"ctx": "", "id": "base.assign_btn.training_gym", "default": "Gym", "notes": ["Assignment toggle button."]},
    {"ctx": "", "id": "base.button.upgrade_attr", "default": "+1 {abbr} ({val}) [{cost} XP]", "notes": ["Attribute upgrade button with XP cost."]},
    {"ctx": "", "id": "base.skill_status.ready", "default": "✓ {skill}", "notes": ["Ready skill badge."]},
    {"ctx": "", "id": "base.skill_status.locked_needs_research", "default": "🔒 {skill} (Needs Research)", "notes": ["Veteran carried-over skill locked until re-researched."]},
    {"ctx": "", "id": "base.skill_status.out_of_stock", "default": "⚠ {skill} (Out of Stock)", "notes": ["Researched consumable skill with 0 stock."]},
    {"ctx": "", "id": "base.gear.weapon", "default": "Weapon:", "notes": ["Weapon dropdown label."]},
    {"ctx": "", "id": "base.gear.armor", "default": "Armor:", "notes": ["Armor dropdown label."]},
    {"ctx": "", "id": "base.gear.none", "default": "(None)", "notes": ["Empty equipment slot."]},
    {"ctx": "", "id": "base.button.install_upgrade", "default": "Install {item}", "notes": ["Install fighter upgrade button."]},
    {"ctx": "", "id": "base.button.remove_upgrade", "default": "Remove {item}", "notes": ["Remove fighter upgrade button."]},
    # Base Manager error keys
    {"ctx": "", "id": "base.error.scientist_cap", "default": "Build another Research Lab to hire more Scientists.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.technician_cap", "default": "Build another Workshop to hire more Technicians.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.tech_already_done", "default": "Technology already researched.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.tech_locked", "default": "Technology prerequisites not met.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.not_enough_scientists", "default": "Not enough idle Scientists.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.not_enough_technicians", "default": "Not enough idle Technicians.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.blueprint_locked", "default": "Blueprint not researched yet.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.invalid_quantity", "default": "Invalid quantity.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.not_enough_resources", "default": "Not enough crafting resources.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.order_not_found", "default": "Manufacturing order not found.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.facility_needs_tech", "default": "Requires research before building.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.invalid_attribute", "default": "Invalid attribute.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.attr_maxed", "default": "Attribute is already at maximum (24).", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.not_enough_xp", "default": "Not enough XP.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.skill_not_found", "default": "Skill not found.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.skill_already_learned", "default": "Skill already learned.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.attr_req_unmet", "default": "Attribute requirement not met.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.skill_not_learned", "default": "Skill not learned yet.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.loadout_full", "default": "Loadout full (max 4 equipped skills).", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.item_not_in_storage", "default": "Item not available in global Storage.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.upgrade_already_installed", "default": "Upgrade already installed on this fighter.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.invalid_assignment", "default": "Invalid assignment.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.facility_required", "default": "Required facility is not built at this base.", "notes": ["Error message."]},
    {"ctx": "", "id": "base.error.pilot_cap", "default": "Build another Pilot Hangar to hire more Pilots.", "notes": ["Error message."]},
    # --- Persistent Save/Load, New Run Menu, Difficulty Tiers & Finale Screen ---
    {"ctx": "", "id": "geoscape.button.save_menu", "default": "Save & Menu", "notes": ["Geoscape top bar button that saves active run and returns to main menu."]},
    {"ctx": "", "id": "menu.title", "default": "PROJECT STAR SQUAD", "notes": ["Main menu / New Run screen hero banner title."]},
    {"ctx": "", "id": "menu.subtitle", "default": "Defend Earth, outsmart quirky invaders, and grow your squad across every campaign!", "notes": ["Main menu encouraging kid-friendly sci-fi tagline."]},
    {
        "ctx": "", "id": "menu.trophy.runs_won_one", "plural_id": "menu.trophy.runs_won_many",
        "default": "Campaigns Won: {count}", "default_plural": "Campaigns Won: {count}",
        "notes": ["Career trophy counter on main menu. Czech uses 3 plural forms if needed."],
    },
    {"ctx": "", "id": "menu.ending.hidden", "default": "??? Secret Ending", "notes": ["Masked badge for undiscovered hidden victory paths (harassment/diplomacy). Must contain '???'."]},
    {"ctx": "", "id": "menu.ending.military", "default": "Military Victory", "notes": ["Ending discovery badge for clearing Mothership Finale."]},
    {"ctx": "", "id": "menu.ending.harassment", "default": "Invaders Driven Off", "notes": ["Ending discovery badge for reaching 100 Alien War Exhaustion."]},
    {"ctx": "", "id": "menu.ending.diplomacy", "default": "Galactic Peace", "notes": ["Ending discovery badge for clearing Peace Summit."]},
    {"ctx": "", "id": "menu.continue.title", "default": "ACTIVE CAMPAIGN READY", "notes": ["Header on Continue Campaign card when active_run.json exists."]},
    {"ctx": "", "id": "menu.continue.summary", "default": "{difficulty}  ·  Day {day}  ·  Alien Control {control}%  ·  {credits} Cr  ·  {missions} Wins", "notes": ["Compact active campaign preview line."]},
    {"ctx": "", "id": "menu.button.continue", "default": "Continue Campaign", "notes": ["Primary button to resume active_run.json."]},
    {"ctx": "", "id": "menu.header.difficulty", "default": "CHOOSE DIFFICULTY", "notes": ["Section header above the 4 difficulty cards."]},
    {"ctx": "difficulty", "id": "menu.difficulty.cadet.name", "default": "Cadet", "notes": ["Difficulty tier 1 (+0%)."]},
    {"ctx": "", "id": "menu.difficulty.cadet.desc", "default": "+0% Challenge · Great for new commanders", "notes": ["Difficulty tier 1 description."]},
    {"ctx": "difficulty", "id": "menu.difficulty.commander.name", "default": "Commander", "notes": ["Difficulty tier 2 (+10%)."]},
    {"ctx": "", "id": "menu.difficulty.commander.desc", "default": "+10% Challenge · Balanced sci-fi tactics", "notes": ["Difficulty tier 2 description."]},
    {"ctx": "difficulty", "id": "menu.difficulty.hero.name", "default": "Hero", "notes": ["Difficulty tier 3 (+20%)."]},
    {"ctx": "", "id": "menu.difficulty.hero.desc", "default": "+20% Challenge · For seasoned squads", "notes": ["Difficulty tier 3 description."]},
    {"ctx": "difficulty", "id": "menu.difficulty.legend.name", "default": "Legend", "notes": ["Difficulty tier 4 (+30%)."]},
    {"ctx": "", "id": "menu.difficulty.legend.desc", "default": "+30% Challenge · Ultimate star-squad test", "notes": ["Difficulty tier 4 description."]},
    {"ctx": "", "id": "menu.difficulty.completed_star", "default": "★ {name}", "notes": ["Difficulty button title when player has won this tier."]},
    {"ctx": "", "id": "menu.header.veterans", "default": "YOUR PERSISTENT VETERAN ROSTER", "notes": ["Section header above horizontal hero preview strip."]},
    {"ctx": "role", "id": "menu.veteran.pilot_role", "default": "Pilot", "notes": ["Role label on veteran card for persistent pilots."]},
    {"ctx": "", "id": "menu.veteran.stats", "default": "Best: {top}  ·  XP {xp}", "notes": ["Compact veteran stat summary."]},
    {
        "ctx": "", "id": "menu.veteran.skills_one", "plural_id": "menu.veteran.skills_many",
        "default": "{count} skill", "default_plural": "{count} skills",
        "notes": ["Counted unlocked skills on veteran card. Czech 3 plural forms: 1 dovednost / 2-4 dovednosti / 0,5+ dovedností."],
    },
    {"ctx": "", "id": "menu.confirm.overwrite_run", "default": "Starting a new campaign replaces your active save. All veteran XP, attributes, and unlocked skills are kept!", "notes": ["Inline warning when active_run.json exists."]},
    {"ctx": "", "id": "menu.confirm.overwrite_yes", "default": "Replace & Start", "notes": ["Confirm button to overwrite active run."]},
    {"ctx": "", "id": "menu.confirm.reset_profile", "default": "Erase your entire profile, trophies, veteran roster, and active save? This cannot be undone.", "notes": ["Inline warning before deleting profile.json."]},
    {"ctx": "", "id": "menu.confirm.reset_yes", "default": "Erase Everything", "notes": ["Confirm button to reset profile."]},
    {"ctx": "", "id": "menu.confirm.cancel", "default": "Cancel", "notes": ["Cancel button for inline confirmation."]},
    {"ctx": "", "id": "menu.button.start_new_run", "default": "Start New Run", "notes": ["Primary button to launch a fresh campaign."]},
    {"ctx": "", "id": "menu.button.reset_profile", "default": "Reset Profile", "notes": ["Subtle secondary button to clear career profile."]},
    {"ctx": "", "id": "finale.military.title", "default": "MOTHERSHIP SHATTERED! EARTH SAVED!", "notes": ["Military victory finale banner title."]},
    {"ctx": "", "id": "finale.military.blurb", "default": "Your brave squad breached the Mothership core and shut down the invasion fleet for good!", "notes": ["Military victory narrative blurb."]},
    {"ctx": "", "id": "finale.harassment.title", "default": "INVADERS DRIVEN OFF! FLEET RETREATS!", "notes": ["Harassment victory finale banner title."]},
    {"ctx": "", "id": "finale.harassment.blurb", "default": "After so many daring raids and interceptions, the aliens decided Earth is way too tough to conquer!", "notes": ["Harassment victory narrative blurb."]},
    {"ctx": "", "id": "finale.diplomacy.title", "default": "GALACTIC PEACE FORGED! NEW ALLIES!", "notes": ["Diplomatic victory finale banner title."]},
    {"ctx": "", "id": "finale.diplomacy.blurb", "default": "Kindness, clever words, and steady trust turned yesterday's rivals into brand-new cosmic friends!", "notes": ["Diplomatic victory narrative blurb."]},
    {"ctx": "", "id": "finale.alien_control.title", "default": "ALIEN CONTROL HIT 100% — TIME TO REGROUP!", "notes": ["Defeat banner title when Alien Control reaches 100%."]},
    {"ctx": "", "id": "finale.alien_control.blurb", "default": "The invaders took over this timeline, but every hero's XP, attributes, and skills are saved for your next run!", "notes": ["Encouraging defeat blurb."]},
    {"ctx": "", "id": "finale.bankruptcy.title", "default": "FUNDS EXHAUSTED — CAMPAIGN HALTED", "notes": ["Defeat banner title for bankruptcy."]},
    {"ctx": "", "id": "finale.bankruptcy.blurb", "default": "HQ ran out of Credits this time, but your veteran squad is safe and ready to bounce back stronger!", "notes": ["Encouraging bankruptcy blurb."]},
    {"ctx": "", "id": "finale.zero_soldiers.title", "default": "SQUAD RESTING — NO ACTIVE HEROES LEFT", "notes": ["Defeat banner title when 0 active soldiers remain."]},
    {"ctx": "", "id": "finale.zero_soldiers.blurb", "default": "Don't worry — nobody is lost forever! All knocked-out heroes return healthy in your very next campaign!", "notes": ["Encouraging zero-soldiers blurb."]},
    {"ctx": "", "id": "finale.trophy.new_ending", "default": "NEW ENDING DISCOVERED: {ending}!", "notes": ["Gold banner line when unlocking a new ending trophy."]},
    {"ctx": "", "id": "finale.trophy.new_difficulty", "default": "NEW STAR EARNED: {difficulty}!", "notes": ["Gold banner line when winning a new difficulty tier."]},
    {"ctx": "", "id": "finale.header.stats", "default": "CAMPAIGN SUMMARY", "notes": ["Section header above campaign stats grid."]},
    {"ctx": "", "id": "finale.stat.difficulty", "default": "DIFFICULTY", "notes": ["Stat card label."]},
    {"ctx": "", "id": "finale.stat.days", "default": "DAYS SURVIVED", "notes": ["Stat card label."]},
    {"ctx": "", "id": "finale.stat.missions", "default": "MISSIONS (WON / RETREATED)", "notes": ["Stat card label."]},
    {"ctx": "", "id": "finale.stat.ufos", "default": "UFOS (CRASHED / DESTROYED)", "notes": ["Stat card label."]},
    {"ctx": "", "id": "finale.stat.techs", "default": "TECHNOLOGIES RESEARCHED", "notes": ["Stat card label."]},
    {"ctx": "", "id": "finale.stat.alien_control", "default": "FINAL ALIEN CONTROL", "notes": ["Stat card label."]},
    {
        "ctx": "", "id": "finale.val.days_one", "plural_id": "finale.val.days_many",
        "default": "{count} day", "default_plural": "{count} days",
        "notes": ["Counted days survived. Czech 3 plural forms: 1 den / 2-4 dny / 0,5+ dní."],
    },
    {"ctx": "", "id": "finale.val.missions_split", "default": "{won} / {retreated}", "notes": ["Compact won/retreated mission count."]},
    {"ctx": "", "id": "finale.val.ufos_split", "default": "{crashed} / {destroyed}", "notes": ["Compact crashed/destroyed UFO count."]},
    {
        "ctx": "", "id": "finale.val.techs_one", "plural_id": "finale.val.techs_many",
        "default": "{count} tech", "default_plural": "{count} techs",
        "notes": ["Counted researched technologies. Czech 3 plural forms: 1 technologie / 2-4 technologie / 0,5+ technologií."],
    },
    {"ctx": "", "id": "finale.header.veterans", "default": "VETERAN HEROES SAVED FOR NEXT RUN", "notes": ["Section header above veteran carry-over showcase."]},
    {
        "ctx": "", "id": "finale.veteran.saved", "gendered": True,
        "default": "{name}'s XP & skills are saved for your next run!",
        "notes": ["Carry-over line on FinaleScreen. Gender-sensitive in Czech."],
    },
    {
        "ctx": "", "id": "finale.veteran.ko_heals", "gendered": True,
        "default": "{name} is resting & returns healthy next run!",
        "notes": ["Reassuring carry-over line for heroes KO'd during this run. Gender-sensitive in Czech."],
    },
    {"ctx": "", "id": "finale.button.new_run_veterans", "default": "Start New Run with Veterans", "notes": ["Primary finale action button."]},
    {"ctx": "", "id": "finale.button.main_menu", "default": "Main Menu", "notes": ["Secondary finale action button."]},
    # --- Audio Controls & Floating Combat Popups ---
    {"ctx": "", "id": "audio.toggle_button", "default": "Audio", "notes": ["Compact Geoscape top-bar button toggling AudioControlsBar panel."]},
    {"ctx": "", "id": "audio.sound_on", "default": "Sound On", "notes": ["Mute button label when audio is active."]},
    {"ctx": "", "id": "audio.muted", "default": "Muted", "notes": ["Mute button label when audio is muted."]},
    {"ctx": "", "id": "audio.sfx", "default": "SFX", "notes": ["Short label next to SFX volume slider."]},
    {"ctx": "", "id": "audio.music", "default": "Music", "notes": ["Short label next to Music volume slider."]},
    {"ctx": "", "id": "audio.screen_shake", "default": "Screen Shake", "notes": ["Toggle label for tactical camera shake juice."]},
    {"ctx": "", "id": "popup.cleared", "default": "CLEARED!", "notes": ["Short floating popup when clearing a mission tile."]},
    {"ctx": "", "id": "popup.xp", "default": "+{xp} XP", "notes": ["Short floating XP popup on cleared tile."]},
    {"ctx": "", "id": "popup.credits", "default": "+{credits} CR", "notes": ["Short floating Credits popup on cleared tile."]},
    {"ctx": "", "id": "popup.new_tech", "default": "NEW TECH!", "notes": ["Short floating popup on first-time Alien Tech unlock."]},
    {"ctx": "", "id": "popup.damage", "default": "-{damage} HP", "notes": ["Short floating HP damage popup on failed tile."]},
    {"ctx": "", "id": "popup.analyzed", "default": "ANALYZED +{bonus}%", "notes": ["Short floating popup on first fail granting retry bonus."]},
    {"ctx": "", "id": "popup.ko", "default": "KO!", "notes": ["Short floating KO popup when soldier hits 0 HP."]},
    # --- Kid-Friendly Contextual Tutorial Overlay ---
    {"ctx": "", "id": "tutorial.speaker.vega", "default": "Pilot Vega", "notes": ["Tutorial narrator tag (feminine)."]},
    {"ctx": "", "id": "tutorial.speaker.rex", "default": "Assault Rex", "notes": ["Tutorial narrator tag (masculine)."]},
    {"ctx": "", "id": "tutorial.speaker.nova", "default": "Sniper Nova", "notes": ["Tutorial narrator tag (feminine)."]},
    {"ctx": "", "id": "tutorial.speaker.pip", "default": "Tech Pip", "notes": ["Tutorial narrator tag (masculine)."]},
    {"ctx": "", "id": "tutorial.step_counter", "default": "Step {current} / {total}", "notes": ["Tutorial step indicator."]},
    {"ctx": "", "id": "tutorial.button.skip_all", "default": "Skip All Tips", "notes": ["Disables auto-tips and closes overlay."]},
    {"ctx": "", "id": "tutorial.button.back", "default": "Back", "notes": ["Previous tutorial tip."]},
    {"ctx": "", "id": "tutorial.button.next", "default": "Next", "notes": ["Next tutorial tip."]},
    {"ctx": "", "id": "tutorial.button.got_it", "default": "Got It!", "notes": ["Final tutorial step button."]},
    {"ctx": "", "id": "tutorial.button.help_tooltip", "default": "Replay tips for this screen", "notes": ["Tooltip on compact '?' Help buttons."]},
    {"ctx": "", "id": "tutorial.toggle.label", "default": "Tutorial Tips", "notes": ["Main menu CheckButton toggling automatic first-run tips."]},
    {"ctx": "", "id": "tutorial.button.reset", "default": "Reset Tutorial", "notes": ["Main menu button resetting all seen tutorial tips."]},
    {"ctx": "", "id": "tutorial.geo_radar_clock.title", "default": "Welcome to Star Squad HQ!", "notes": ["Geoscape tip 1 title (Pilot Vega, feminine)."]},
    {"ctx": "", "id": "tutorial.geo_radar_clock.body", "default": "Your cyan Radar Ring spots incoming UFOs — use Pause, 1x, 2x, or 4x (Space) and keep Alien Control below 100%. Jump to management screens from the Command Dock, and hold Shift while hovering for exact math!", "notes": ["Geoscape tip 1 body (Pilot Vega, feminine)."]},
    {"ctx": "", "id": "tutorial.geo_interception.title", "default": "UFO Spotted! Scramble Interceptors!", "notes": ["Geoscape tip 2 title (Pilot Vega, feminine)."]},
    {"ctx": "", "id": "tutorial.geo_interception.body", "default": "Click a UFO to open Dispatch and scramble one or more Interceptors together. In dogfights, look for golden COUNTER! skills, watch Advanced cooldowns, fire zero-cooldown Consumable ordnance, and Press Another Pass or Disengage if hurt!", "notes": ["Geoscape tip 2 body (Pilot Vega, feminine)."]},
    {"ctx": "", "id": "tutorial.geo_deploy_squad.title", "default": "Time to Deploy Your Squad!", "notes": ["Geoscape tip 3 title (Pilot Vega, feminine)."]},
    {"ctx": "", "id": "tutorial.geo_deploy_squad.body", "default": "Click a glowing Mission Pin, pick up to 3 Soldiers, and launch your Transport. Open Options (Esc) anytime for language, sound, voice-over, tutorial tips, or Skip Comics (Fast Mode)!", "notes": ["Geoscape tip 3 body (Pilot Vega, feminine)."]},
    {"ctx": "", "id": "tutorial.mission_hex_explore.title", "default": "Explore the Hex Map!", "notes": ["Mission tip 1 title (Sniper Nova, feminine)."]},
    {"ctx": "", "id": "tutorial.mission_hex_explore.body", "default": "Click any revealed adjacent hex on the left map to inspect its challenge details at the top-right. Follow the Objective Radar straight toward the glowing Objective hex!", "notes": ["Mission tip 1 body (Sniper Nova, feminine)."]},
    {"ctx": "", "id": "tutorial.mission_skills_odds.title", "default": "Click Skills Right Next to Your Heroes!", "notes": ["Mission tip 2 title (Assault Rex, masculine)."]},
    {"ctx": "", "id": "tutorial.mission_skills_odds.body", "default": "All 3 soldiers show their skills and color-coded % right beside them — click any skill to act! Watch for golden COUNTER! bonuses, 3-charge Consumables (no cooldown), Advanced cooldown skills, Passive Auras, and hold Shift for exact math!", "notes": ["Mission tip 2 body (Assault Rex, masculine)."]},
    {"ctx": "", "id": "tutorial.mission_retry_retreat.title", "default": "Tough Hex? Try Again!", "notes": ["Mission tip 3 title (Sniper Nova, feminine)."]},
    {"ctx": "", "id": "tutorial.mission_retry_retreat.body", "default": "Failing deals HP damage and leaves the hex uncleared, but grants +10% Analyzed (boosted further by Sniper passives!) on retries. There is no field healing — rest wounded heroes in Medbay or Retreat anytime to keep cleared XP!", "notes": ["Mission tip 3 body (Sniper Nova, feminine)."]},
    {"ctx": "", "id": "tutorial.base_research_lab.title", "default": "Science Unlocks Cool Gear!", "notes": ["Research screen tip title (Tech Pip, masculine)."]},
    {"ctx": "", "id": "tutorial.base_research_lab.body", "default": "Click + New Research and assign Scientists to run multiple projects at once for hourly breakthroughs — hold Shift over the gauge for exact odds! Your first Alien Tech unlocks research, and extra duplicates sell automatically for Credits.", "notes": ["Research screen tip body (Tech Pip, masculine)."]},
    {"ctx": "", "id": "tutorial.base_workshop_storage.title", "default": "Craft Gear and Earth Materials!", "notes": ["Manufacturing screen tip title (Tech Pip, masculine)."]},
    {"ctx": "", "id": "tutorial.base_workshop_storage.body", "default": "Click + New Production and assign Technicians to build weapons, armor, Interceptors, and consumables (auto-refilled up to 3 charges from Storage). Need Steelite, Volt-Cells, or Titan-Alloy? Synthesize Earth Materials for Credits right here!", "notes": ["Manufacturing screen tip body (Tech Pip, masculine)."]},
    {"ctx": "", "id": "tutorial.base_roster_medbay.title", "default": "Gear Up and Grow Your Heroes!", "notes": ["Soldiers screen tip title (Assault Rex, masculine)."]},
    {"ctx": "", "id": "tutorial.base_roster_medbay.body", "default": "Drag and drop (or double-click) Weapons and Armor from the bottom tray onto your soldier! Spend XP on attributes and class-colored skills (4 Active + 2 Passive slots), and rest wounded heroes in Medbay — all XP and skills persist forever!", "notes": ["Soldiers screen tip body (Assault Rex, masculine)."]},
    {"ctx": "", "id": "tutorial.interceptors_hangar.title", "default": "Fit Out Your Interceptor Wing!", "notes": ["Interceptors screen tip title (Pilot Vega, feminine)."]},
    {"ctx": "", "id": "tutorial.interceptors_hangar.body", "default": "Drag and drop Pilots and Upgrade Pods from the bottom tray onto your Interceptors! Unlock faster or heavier hulls (up to 3 pod slots), upgrade Pilot Active and Passive skills with XP, and craft Pilot Ordnance in Manufacturing.", "notes": ["Interceptors screen tip body (Pilot Vega, feminine)."]},
    {"ctx": "", "id": "tutorial.base_buildings_opedia.title", "default": "Expand Bases & Check the Encyclopedia!", "notes": ["Base Building screen tip title (Tech Pip, masculine)."]},
    {"ctx": "", "id": "tutorial.base_buildings_opedia.body", "default": "Review completed facilities on the left and build Medbays, Training Gyms, Radars, or labs on the right — or found a new base on the Globe. Open Encyclopedia anytime for zero-spoiler stats on gear, techs, buildings, interceptors, and UFOs!", "notes": ["Base Building screen tip body (Tech Pip, masculine)."]},

    # --- Polishing Round (v1.2): Menu expand, UFO types, multi-interceptors, Base Manager costs/batch, consumable stock ---
    {"ctx": "", "id": "menu.button.expand_roster", "default": "Show All Veterans", "notes": ["Main menu button expanding the persistent veteran roster beyond top 5 soldiers / 3 pilots."]},
    {"ctx": "", "id": "menu.button.collapse_roster", "default": "Show Top Veterans", "notes": ["Main menu button collapsing the persistent veteran roster back to top 5 soldiers / 3 pilots."]},

    {"ctx": "ufo_type", "id": "geoscape.ufo_type.scout_saucer", "default": "Scout Saucer", "notes": ["Fast light alien scout UFO class."]},
    {"ctx": "ufo_type", "id": "geoscape.ufo_type.harvester_barge", "default": "Harvester Barge", "notes": ["Sturdy resource-gathering alien UFO class."]},
    {"ctx": "ufo_type", "id": "geoscape.ufo_type.comms_cruiser", "default": "Comms Cruiser", "notes": ["Signal-broadcasting alien propaganda UFO class."]},
    {"ctx": "ufo_type", "id": "geoscape.ufo_type.raider_corvette", "default": "Raider Corvette", "notes": ["Aggressive city-raid alien UFO class."]},
    {"ctx": "ufo_type", "id": "geoscape.ufo_type.dreadnought_carrier", "default": "Dreadnought Carrier", "notes": ["Heavy capital alien UFO class for outposts and major raids."]},
    {"ctx": "", "id": "geoscape.ufo.details_typed", "default": "{type} · Tier {tier} · Heading for {continent}", "notes": ["UFO inspector summary showing UFO type, tier, and target continent."]},
    {"ctx": "", "id": "geoscape.ufo.assigned_fighter", "default": "{fighter} — {status}", "notes": ["UFO inspector row listing an assigned interceptor and its status."]},
    {"ctx": "", "id": "geoscape.button.launch_another_fighter", "default": "Launch Backup ({pilot})", "notes": ["UFO inspector button dispatching an additional interceptor to join an active intercept."]},
    {"ctx": "", "id": "geoscape.log.soldier_healed", "default": "{soldier} finished healing in Medbay and returned to {assignment}.", "gendered": True, "notes": ["Geoscape event log line when a healed soldier automatically leaves Medbay for duty or training."]},

    {"ctx": "", "id": "intercept.ufo_badge_typed", "default": "{type} ({goal}) · Tier {tier}", "notes": ["Interception modal badge showing UFO class, goal, and tier."]},
    {"ctx": "", "id": "intercept.fighter_chip", "default": "{fighter} ({pilot}) {hp} HP", "notes": ["Compact selector button for an engaged fighter in multi-interceptor dogfights."]},
    {"ctx": "", "id": "intercept.button.return_one", "default": "Return", "notes": ["Compact button returning a single engaged fighter back to base."]},

    {"ctx": "", "id": "base.cost.credits_part", "default": "{amount} CR", "notes": ["Credits chunk inside a facility or manufacturing cost line."]},
    {"ctx": "", "id": "base.cost.resource_part", "default": "{name}: {amount}", "notes": ["Resource chunk inside a facility or manufacturing cost line."]},
    {"ctx": "", "id": "base.cost.hours_part", "default": "{hours}h", "notes": ["Build/work duration chunk inside a facility or manufacturing cost line."]},
    {"ctx": "", "id": "base.workshop.yield_one", "plural_id": "base.workshop.yield_many", "default": "Produces {count} unit", "default_plural": "Produces {count} units", "notes": ["Workshop blueprint card output count (quantity * batch_quantity)."]},
    {"ctx": "", "id": "base.workshop.qty_badge", "default": "x{qty}", "notes": ["Workshop batch quantity indicator between - and + buttons."]},
    {"ctx": "", "id": "base.workshop.order_title", "default": "{item} (x{count})", "notes": ["Queued workshop order title with remaining quantity."]},
    {"ctx": "", "id": "base.skill_status.with_stock", "default": "{label} · Loaded {loaded} · Base {stock}", "notes": ["Base Manager roster badge appending loaded mission charges and global storage stock to a consumable skill."]},
    {"ctx": "consumable_charge", "id": "skill.charges_with_stock", "default": "{charges} · Base {stock}", "notes": ["Mission skill button label appending base storage stock next to remaining mission charges."]},

    # --- Comic-Book Result Panels & Fast Skip Controls (v1.2) ---
    {"ctx": "", "id": "audio.show_comics", "default": "Show Challenge Comics", "notes": ["Settings bar toggle controlling comic-book result panels after mission challenges."]},
    {"ctx": "", "id": "hud.toggle.skip_comics", "default": "Skip Comics", "notes": ["Compact MissionScreen top-bar toggle for fast playtesting."]},
    {"ctx": "", "id": "comic.soldier_badge", "default": "{soldier} · {role}", "notes": ["Comic panel top-left badge naming the acting soldier and role."]},
    {"ctx": "", "id": "comic.button.continue", "default": "Continue", "notes": ["Comic panel dismiss button (Space / Enter / Click)."]},
    {"ctx": "", "id": "comic.checkbox.skip_future", "default": "Skip future comics (Fast Mode)", "notes": ["Comic panel footer checkbox disabling future popups."]},
    {"ctx": "", "id": "comic.pill.roll", "default": "Roll {roll} vs {chance}%", "notes": ["Compact roll pill on comic panel caption bar."]},
    {"ctx": "", "id": "comic.pill.dup_tech", "default": "DUPLICATE SOLD +{credits} CR", "notes": ["Compact pill when Alien Tech duplicate converts to Credits."]},

    {"ctx": "comic_burst", "id": "comic.burst.combat_success", "default": "KABOOM!", "notes": ["Comic SFX burst sticker for combat success."]},
    {"ctx": "comic_burst", "id": "comic.burst.combat_fail", "default": "CLANG!", "notes": ["Comic SFX burst sticker for combat fail."]},
    {"ctx": "comic_burst", "id": "comic.burst.sniper_success", "default": "ZAP!", "notes": ["Comic SFX burst sticker for sniper success."]},
    {"ctx": "comic_burst", "id": "comic.burst.sniper_fail", "default": "PING!", "notes": ["Comic SFX burst sticker for sniper fail."]},
    {"ctx": "comic_burst", "id": "comic.burst.agile_success", "default": "WHOOSH!", "notes": ["Comic SFX burst sticker for agile success."]},
    {"ctx": "comic_burst", "id": "comic.burst.agile_fail", "default": "SPLAT!", "notes": ["Comic SFX burst sticker for agile fail."]},
    {"ctx": "comic_burst", "id": "comic.burst.tech_success", "default": "HACKED!", "notes": ["Comic SFX burst sticker for tech success."]},
    {"ctx": "comic_burst", "id": "comic.burst.tech_fail", "default": "BZZT!", "notes": ["Comic SFX burst sticker for tech fail."]},
    {"ctx": "comic_burst", "id": "comic.burst.diplomacy_success", "default": "PEACE!", "notes": ["Comic SFX burst sticker for diplomacy success."]},
    {"ctx": "comic_burst", "id": "comic.burst.diplomacy_fail", "default": "BLUNDER!", "notes": ["Comic SFX burst sticker for diplomacy fail."]},
    {"ctx": "comic_burst", "id": "comic.burst.loot_success", "default": "JACKPOT!", "notes": ["Comic SFX burst sticker for loot cache success."]},
    {"ctx": "comic_burst", "id": "comic.burst.loot_fail", "default": "ZAP!", "notes": ["Comic SFX burst sticker for loot cache fail."]},
    {"ctx": "comic_burst", "id": "comic.burst.objective_success", "default": "VICTORY!", "notes": ["Comic SFX burst sticker for objective cleared."]},
    {"ctx": "comic_burst", "id": "comic.burst.objective_fail", "default": "WHOA!", "notes": ["Comic SFX burst sticker for objective fail."]},
    {"ctx": "comic_burst", "id": "comic.burst.ko", "default": "BEAM OUT!", "notes": ["Comic SFX burst sticker for upbeat soldier KO emergency teleport."]},
    {"ctx": "comic_burst", "id": "comic.burst.intercept_engage", "default": "SCRAMBLE!", "notes": ["Comic SFX burst sticker when launching/engaging a UFO interception."]},
    {"ctx": "comic_burst", "id": "comic.burst.intercept_crash", "default": "SPLASH DOWN!", "notes": ["Comic SFX burst sticker when a UFO is crash-landed for a ground mission."]},
    {"ctx": "comic_burst", "id": "comic.burst.intercept_destroy", "default": "VAPORIZED!", "notes": ["Comic SFX burst sticker when a UFO is destroyed mid-air."]},
    {"ctx": "comic_burst", "id": "comic.burst.intercept_fail", "default": "EVADED!", "notes": ["Comic SFX burst sticker when a UFO dodges an interception pass."]},
    {"ctx": "comic_burst", "id": "comic.burst.intercept_ko", "default": "EJECT!", "notes": ["Comic SFX burst sticker when a fighter is downed and pilot ejects safely."]},

    {"ctx": "", "id": "comic.result_context", "default": "{challenge} · {skill}", "notes": ["Compact subtitle below comic caption naming the exact challenge and skill used."]},
    {"ctx": "", "id": "comic.skill_style.combat", "default": "Combat", "notes": ["Fallback skill style label for comic captions."]},
    {"ctx": "", "id": "comic.skill_style.sniper", "default": "Sniper", "notes": ["Fallback skill style label for comic captions."]},
    {"ctx": "", "id": "comic.skill_style.agile", "default": "Agile", "notes": ["Fallback skill style label for comic captions."]},
    {"ctx": "", "id": "comic.skill_style.tech", "default": "Tech", "notes": ["Fallback skill style label for comic captions."]},
    {"ctx": "", "id": "comic.skill_style.diplomacy", "default": "Diplomacy", "notes": ["Fallback skill style label for comic captions."]},
    {"ctx": "", "id": "comic.skill_style.gunnery", "default": "Gunnery", "notes": ["Fallback pilot skill style label for interception comic captions."]},
    {"ctx": "", "id": "comic.skill_style.evasion", "default": "Evasion", "notes": ["Fallback pilot skill style label for interception comic captions."]},
    {"ctx": "", "id": "comic.skill_style.systems", "default": "Systems", "notes": ["Fallback pilot skill style label for interception comic captions."]},
    {"ctx": "", "id": "comic.pilot_badge", "default": "{pilot} · {fighter}", "notes": ["Interception comic modal top-left badge naming pilot and fighter."]},
    {"ctx": "", "id": "comic.pill.crash_site", "default": "Crash Site Spawned!", "notes": ["Result pill on interception comic when a UFO is crash-landed."]},
    {"ctx": "", "id": "comic.situation.caption.interception", "default": "Hostile UFO spotted in Earth airspace! Pick a maneuver to crash-land or destroy it.", "notes": ["Situation comic caption for UFO interception briefings."]},
    {"ctx": "", "id": "comic.caption.intercept_crash", "default": "{pilot} forced {ufo} to crash-land using {skill}! Crash site ready!", "gendered": True, "notes": ["Interception comic caption when UFO crash-lands."]},
    {"ctx": "", "id": "comic.caption.intercept_destroy", "default": "{pilot} shot down {ufo} with {skill} (+{credits} Credits)!", "gendered": True, "notes": ["Interception comic caption when UFO is destroyed."]},
    {"ctx": "", "id": "comic.caption.intercept_fail", "default": "{pilot} took fire from {ufo} during {skill} (-{damage} HP)!", "gendered": True, "notes": ["Interception comic caption when interception pass fails."]},
    {"ctx": "", "id": "comic.caption.intercept_ko", "default": "{pilot} ejected safely after {ufo} struck during {skill} (-{damage} HP)!", "gendered": True, "notes": ["Interception comic caption when fighter is destroyed and pilot is KO'd."]},
    {"ctx": "", "id": "comic.caption.combat_success", "default": "{soldier} blasted straight through {challenge} with {skill}!", "gendered": True, "notes": ["Comic caption for combat success referencing challenge and skill."]},
    {"ctx": "", "id": "comic.caption.combat_fail", "default": "{soldier} bounced back from {challenge} using {skill} (-{damage} HP) — Analyzed +{bonus}%!", "gendered": True, "notes": ["Comic caption for combat fail referencing challenge and skill."]},
    {"ctx": "", "id": "comic.caption.sniper_success", "default": "{soldier} nailed {challenge} dead-center with {skill}!", "gendered": True, "notes": ["Comic caption for sniper success referencing challenge and skill."]},
    {"ctx": "", "id": "comic.caption.sniper_fail", "default": "{soldier}'s {skill} shot ricocheted off {challenge} (-{damage} HP) — Analyzed +{bonus}%!", "gendered": True, "notes": ["Comic caption for sniper fail referencing challenge and skill."]},
    {"ctx": "", "id": "comic.caption.agile_success", "default": "{soldier} vaulted right past {challenge} with {skill}!", "gendered": True, "notes": ["Comic caption for agile success referencing challenge and skill."]},
    {"ctx": "", "id": "comic.caption.agile_fail", "default": "{soldier} stumbled against {challenge} using {skill} (-{damage} HP) — Analyzed +{bonus}%!", "gendered": True, "notes": ["Comic caption for agile fail referencing challenge and skill."]},
    {"ctx": "", "id": "comic.caption.tech_success", "default": "{soldier} outsmarted {challenge} with {skill}!", "gendered": True, "notes": ["Comic caption for tech success referencing challenge and skill."]},
    {"ctx": "", "id": "comic.caption.tech_fail", "default": "{soldier} hit a glitch on {challenge} using {skill} (-{damage} HP) — Analyzed +{bonus}%!", "gendered": True, "notes": ["Comic caption for tech fail referencing challenge and skill."]},
    {"ctx": "", "id": "comic.caption.diplomacy_success", "default": "{soldier} won over {challenge} with {skill}!", "gendered": True, "notes": ["Comic caption for diplomacy success referencing challenge and skill."]},
    {"ctx": "", "id": "comic.caption.diplomacy_fail", "default": "{soldier}'s {skill} scrambled a greeting on {challenge} (-{damage} HP) — Analyzed +{bonus}%!", "gendered": True, "notes": ["Comic caption for diplomacy fail referencing challenge and skill."]},
    {"ctx": "", "id": "comic.caption.loot_success", "default": "{soldier} cracked open {challenge} with {skill}!", "gendered": True, "notes": ["Comic caption for loot cache success referencing challenge and skill."]},
    {"ctx": "", "id": "comic.caption.loot_fail", "default": "{soldier} got zapped by {challenge} using {skill} (-{damage} HP) — Analyzed +{bonus}%!", "gendered": True, "notes": ["Comic caption for loot cache fail referencing challenge and skill."]},
    {"ctx": "", "id": "comic.caption.objective_success", "default": "{soldier} cleared {challenge} with {skill}! Mission victory!", "gendered": True, "notes": ["Comic caption for objective success referencing challenge and skill."]},
    {"ctx": "", "id": "comic.caption.objective_fail", "default": "{soldier} braced against {challenge} using {skill} (-{damage} HP) — Analyzed +{bonus}%!", "gendered": True, "notes": ["Comic caption for objective fail referencing challenge and skill."]},
    {"ctx": "", "id": "comic.caption.soldier_ko", "default": "{soldier} beamed safely back from {challenge} ({skill}) to Medbay — ready next run!", "gendered": True, "notes": ["Upbeat cartoon comic caption when a soldier hits 0 HP."]},

    # --- Tutorial Voice-Over Controls (v1.2) ---
    {"ctx": "", "id": "audio.voice", "default": "Voice", "notes": ["Compact Voice-Over volume slider label in AudioControlsBar."]},
    {"ctx": "", "id": "audio.voice_toggle", "default": "Voice-Over", "notes": ["Toggle enabling/disabling spoken tutorial narration."]},
    {"ctx": "", "id": "tutorial.button.replay_voice", "default": "Replay Voice", "notes": ["TutorialOverlay button replaying the current step's spoken voice-over."]},
    {"ctx": "", "id": "tutorial.badge.speaking", "default": "Speaking...", "notes": ["Subtle TutorialOverlay indicator shown while narrator voice-over is active."]},

    # --- Challenge Result Comic Voice-Over (v1.2, Priority 2) ---
    {"ctx": "", "id": "comic.button.replay_voice", "default": "Replay Voice", "notes": ["ChallengeComicModal footer button replaying the challenge result radio bark."]},
    {"ctx": "", "id": "comic.vo.combat_success", "default": "Boom! Alien barricade smashed — path is clear!", "notes": ["Short radio bark spoken by Assault Rex (m) on combat success."]},
    {"ctx": "", "id": "comic.vo.combat_fail", "default": "Whoa, tough shield! Now we know their weak spot!", "notes": ["Short radio bark spoken by Assault Rex (m) on combat fail."]},
    {"ctx": "", "id": "comic.vo.sniper_success", "default": "Bullseye! Clean shot, target knocked right out!", "notes": ["Short radio bark spoken by Sniper Nova (f) on sniper success."]},
    {"ctx": "", "id": "comic.vo.sniper_fail", "default": "Ricochet! Adjusting sights — next shot lands for sure!", "notes": ["Short radio bark spoken by Sniper Nova (f) on sniper fail."]},
    {"ctx": "", "id": "comic.vo.agile_success", "default": "Whoosh! Smooth jump — not even a scratch!", "notes": ["Short radio bark spoken by Sniper Nova (f) on agile success."]},
    {"ctx": "", "id": "comic.vo.agile_fail", "default": "Whoa, slippery alien goo! We'll dodge it next time!", "notes": ["Short radio bark spoken by Sniper Nova (f) on agile fail."]},
    {"ctx": "", "id": "comic.vo.tech_success", "default": "Ha! Console hacked — their systems are ours!", "notes": ["Short radio bark spoken by Tech Pip (m) on tech success."]},
    {"ctx": "", "id": "comic.vo.tech_fail", "default": "Bzzt! Spicy sparks — I've got the bypass figured out now!", "notes": ["Short radio bark spoken by Tech Pip (m) on tech fail."]},
    {"ctx": "", "id": "comic.vo.diplomacy_success", "default": "Awesome! They liked our signal — trust is growing!", "notes": ["Short radio bark spoken by Pilot Vega (f) on diplomacy success."]},
    {"ctx": "", "id": "comic.vo.diplomacy_fail", "default": "Oops, scrambled translation! Let's tune the signal and retry!", "notes": ["Short radio bark spoken by Pilot Vega (f) on diplomacy fail."]},
    {"ctx": "", "id": "comic.vo.loot_success", "default": "Jackpot! Supply pod popped open — shiny alien loot!", "notes": ["Short radio bark spoken by Tech Pip (m) on loot cache success."]},
    {"ctx": "", "id": "comic.vo.loot_fail", "default": "Zap! Tricky cargo latch — next crack opens it wide!", "notes": ["Short radio bark spoken by Tech Pip (m) on loot cache fail."]},
    {"ctx": "", "id": "comic.vo.objective_success", "default": "Hyper-Core offline! Outstanding work, Star Squad — mission complete!", "notes": ["Short radio bark spoken by Pilot Vega (f) on objective victory."]},
    {"ctx": "", "id": "comic.vo.objective_fail", "default": "Hold steady! Core pulse absorbed — push in and finish it!", "notes": ["Short radio bark spoken by Pilot Vega (f) on objective fail."]},
    {"ctx": "", "id": "comic.vo.soldier_ko", "default": "Emergency beam-out! Safe at base — ready for the next run!", "notes": ["Upbeat radio bark spoken by Pilot Vega (f) on soldier KO emergency beam-out."]},
    # --- 4-Panel Situation Comic Briefing & Expandable Mission Card ---
    {"ctx": "", "id": "comic.situation.header", "default": "SITUATION BRIEFING", "notes": ["Small uppercase kicker above challenge name in Situation Comic modal."]},
    {"ctx": "", "id": "comic.situation.back_button", "default": "Back to Mission (Esc)", "notes": ["Primary close button on Situation Comic modal."]},
    {"ctx": "", "id": "comic.situation.pill.tier", "default": "Tier {tier}", "notes": ["Challenge threat tier pill in Situation Comic modal."]},
    {"ctx": "", "id": "comic.situation.pill.fail_damage", "default": "Fail: -{damage} HP", "notes": ["HP damage warning pill in Situation Comic modal."]},
    {"ctx": "", "id": "comic.situation.pill.counters", "default": "Counters: {tags}", "notes": ["Golden prominent weak-point tags pill in Situation Comic modal."]},
    {"ctx": "", "id": "mission.situation.expand_badge", "default": "⤢ Comic", "notes": ["Tiny corner badge on clickable challenge portrait card in MissionScreen."]},
    {"ctx": "", "id": "mission.situation.tooltip_summary", "default": "Click to inspect 4-panel Situation Comic", "notes": ["Hover tooltip summary for clickable challenge portrait on MissionScreen."]},
    {"ctx": "", "id": "mission.situation.tooltip_details", "default": "Tier {tier} | Fail Damage: -{damage} HP\nWeak Points: {tags}\nApproaches: {approaches}", "notes": ["Shift-expanded tooltip details for clickable challenge portrait on MissionScreen."]},
    {"ctx": "comic_burst", "id": "comic.situation.burst.open_terrain", "default": "HAZARD!", "notes": ["Short comic burst sticker for Open Terrain situation comic."]},
    {"ctx": "comic_burst", "id": "comic.situation.burst.alien_guard", "default": "ALERT!", "notes": ["Short comic burst sticker for Alien Guard situation comic."]},
    {"ctx": "comic_burst", "id": "comic.situation.burst.alien_tech", "default": "LOCKED!", "notes": ["Short comic burst sticker for Alien Tech situation comic."]},
    {"ctx": "comic_burst", "id": "comic.situation.burst.contact_zone", "default": "CONTACT!", "notes": ["Short comic burst sticker for Contact Zone situation comic."]},
    {"ctx": "comic_burst", "id": "comic.situation.burst.loot_cache", "default": "LOOT!", "notes": ["Short comic burst sticker for Loot Cache situation comic."]},
    {"ctx": "comic_burst", "id": "comic.situation.burst.objective", "default": "TARGET!", "notes": ["Short comic burst sticker for Objective situation comic."]},
    {"ctx": "", "id": "comic.situation.caption.open_terrain", "default": "Watch your step! Spot the safe route before committing your squad.", "notes": ["Kid-friendly tactical briefing caption for Open Terrain situation comic."]},
    {"ctx": "", "id": "comic.situation.caption.alien_guard", "default": "Alien defenders ahead! Pick a counter skill to crack their weak spot.", "notes": ["Kid-friendly tactical briefing caption for Alien Guard situation comic."]},
    {"ctx": "", "id": "comic.situation.caption.alien_tech", "default": "Glowing alien machinery blocks the way — hack, jam, or breach it!", "notes": ["Kid-friendly tactical briefing caption for Alien Tech situation comic."]},
    {"ctx": "", "id": "comic.situation.caption.contact_zone", "default": "Incoming alien signal! A friendly parley could earn Diplomatic Trust.", "notes": ["Kid-friendly tactical briefing caption for Contact Zone situation comic."]},
    {"ctx": "", "id": "comic.situation.caption.loot_cache", "default": "Shiny alien supplies detected — disarm the trap to claim the prize!", "notes": ["Kid-friendly tactical briefing caption for Loot Cache situation comic."]},
    {"ctx": "", "id": "comic.situation.caption.objective", "default": "Mission objective sighted! Clear this hex to win the operation!", "notes": ["Kid-friendly tactical briefing caption for Objective situation comic."]},

    # --- Tech Tree, Arsenal & Earth-Material Manufacturing Expansion (v1.2) ---
    {"ctx": "", "id": "geoscape.log.material_synthesized", "default": "[color=#7ae582]REFINERY:[/color] Refined +{count} {resource} into global Resources.", "notes": ["Geoscape BBCode log when an Earth material synthesis batch finishes."]},
    {"ctx": "research_branch", "id": "base.research.filter.all", "default": "All", "notes": ["Research Lab branch filter chip showing all available techs."]},
    {"ctx": "research_branch", "id": "base.research.filter.core", "default": "Core", "notes": ["Research Lab branch filter chip."]},
    {"ctx": "research_branch", "id": "base.research.filter.military", "default": "Military", "notes": ["Research Lab branch filter chip."]},
    {"ctx": "research_branch", "id": "base.research.filter.engineering", "default": "Engineering", "notes": ["Research Lab branch filter chip."]},
    {"ctx": "research_branch", "id": "base.research.filter.harassment", "default": "Harassment", "notes": ["Research Lab branch filter chip."]},
    {"ctx": "research_branch", "id": "base.research.filter.diplomacy", "default": "Diplomacy", "notes": ["Research Lab branch filter chip."]},

    {"ctx": "", "id": "base.global_effect.base_build_cost_minus_10_pct", "default": "★ -10% Base Build Cost", "notes": ["Tech card global effect pill."]},
    {"ctx": "", "id": "base.global_effect.transport_speed_plus_35_pct", "default": "★ +35% Transport Speed", "notes": ["Tech card global effect pill."]},
    {"ctx": "", "id": "base.global_effect.radar_range_plus_25_pct", "default": "★ +25% Radar Range", "notes": ["Tech card global effect pill."]},
    {"ctx": "", "id": "base.global_effect.exhaustion_gains_plus_25_pct", "default": "★ +25% Exhaustion Gains", "notes": ["Tech card global effect pill."]},
    {"ctx": "", "id": "base.global_effect.diplomatic_trust_gains_plus_25_pct", "default": "★ +25% Trust Gains", "notes": ["Tech card global effect pill."]},
    {"ctx": "", "id": "base.global_effect.reveal_exhaustion_meter", "default": "★ Reveals Exhaustion Meter", "notes": ["Tech card global effect pill."]},
    {"ctx": "", "id": "base.global_effect.reveal_diplomatic_trust_meter", "default": "★ Reveals Diplomatic Trust", "notes": ["Tech card global effect pill."]},
    {"ctx": "", "id": "base.global_effect.unlock_military_finale", "default": "★ Unlocks Mothership Finale", "notes": ["Tech card global effect pill."]},
    {"ctx": "", "id": "base.global_effect.unlock_peace_summit_when_trust_80", "default": "★ Unlocks Peace Summit (80+ Trust)", "notes": ["Tech card global effect pill."]},
    {"ctx": "", "id": "base.global_effect.workshop_speed_plus_15_pct", "default": "★ +15% Workshop Speed", "notes": ["Tech card global effect pill."]},
    {"ctx": "", "id": "base.global_effect.interception_evasion_plus_10_pct", "default": "★ +10% Interception Odds", "notes": ["Tech card global effect pill."]},
    {"ctx": "", "id": "base.global_effect.medbay_heal_rate_plus_25_pct", "default": "★ +25% Medbay Recovery", "notes": ["Tech card global effect pill."]},
    {"ctx": "", "id": "base.global_effect.fighter_repair_rate_plus_30_pct", "default": "★ +30% Fighter Repair", "notes": ["Tech card global effect pill."]},

    {"ctx": "workshop_category", "id": "base.workshop.filter.all", "default": "All", "notes": ["Workshop category filter chip."]},
    {"ctx": "workshop_category", "id": "base.workshop.filter.material", "default": "Earth Materials", "notes": ["Workshop category filter chip for Terran material synthesis."]},
    {"ctx": "workshop_category", "id": "base.workshop.filter.weapon", "default": "Weapons", "notes": ["Workshop category filter chip."]},
    {"ctx": "workshop_category", "id": "base.workshop.filter.armor", "default": "Armor", "notes": ["Workshop category filter chip."]},
    {"ctx": "workshop_category", "id": "base.workshop.filter.consumable", "default": "Consumables", "notes": ["Workshop category filter chip."]},
    {"ctx": "workshop_category", "id": "base.workshop.filter.craft", "default": "Craft & Upgrades", "notes": ["Workshop category filter chip."]},

    {"ctx": "", "id": "base.workshop.section.material", "default": "EARTH MATERIALS (CREDITS → RESOURCES)", "notes": ["Workshop section header displayed first for Terran material synthesis."]},
    {"ctx": "", "id": "base.workshop.section.weapon", "default": "WEAPONS", "notes": ["Workshop section header."]},
    {"ctx": "", "id": "base.workshop.section.armor", "default": "ARMOR", "notes": ["Workshop section header."]},
    {"ctx": "", "id": "base.workshop.section.consumable", "default": "CONSUMABLE GADGETS", "notes": ["Workshop section header."]},
    {"ctx": "", "id": "base.workshop.section.craft", "default": "FIGHTER UPGRADES & CRAFT", "notes": ["Workshop section header."]},
    {"ctx": "", "id": "base.workshop.delivers_to_resources", "default": "→ Delivers to Resources", "notes": ["Badge showing Earth material synthesis fills the global Resources bar."]},
    {
        "ctx": "", "id": "base.workshop.material_yield_one", "plural_id": "base.workshop.material_yield_many",
        "default": "Refines +{count} {resource} unit",
        "default_plural": "Refines +{count} {resource} units",
        "notes": ["Earth material synthesis output line."],
    },

    {"ctx": "", "id": "base.gear_stat.bonus_tags", "default": "+{bonus}% {tags}", "notes": ["Concise gear stat pill for tag bonuses."]},
    {"ctx": "", "id": "base.gear_stat.max_hp", "default": "+{val} Max HP", "notes": ["Concise armor stat pill."]},
    {"ctx": "", "id": "base.gear_stat.fail_dr", "default": "-{val} Fail Dmg", "notes": ["Concise armor fail damage reduction pill."]},
    {"ctx": "", "id": "base.gear_stat.gunnery", "default": "+{val}% Gunnery", "notes": ["Fighter upgrade stat pill."]},
    {"ctx": "", "id": "base.gear_stat.systems", "default": "+{val}% Systems/Eva", "notes": ["Fighter upgrade stat pill."]},
    {"ctx": "", "id": "base.gear_stat.crash", "default": "+{val}% Crash-Land", "notes": ["Fighter upgrade stat pill."]},
    {"ctx": "", "id": "base.gear_stat.exhaustion", "default": "+{val} Exhaustion", "notes": ["Fighter upgrade stat pill."]},
    {"ctx": "", "id": "base.gear.option_with_stats", "default": "{name} ({stats})", "notes": ["Roster weapon/armor dropdown item showing concise stats."]},

    {"ctx": "action_tag", "id": "term.tag.agile", "default": "Agile", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.blitz", "default": "Blitz", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.breach", "default": "Breach", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.bypass", "default": "Bypass", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.combat", "default": "Combat", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.cryo", "default": "Cryo", "notes": ["Short skill action/counter tag for cryo skills and challenges."]},
    {"ctx": "action_tag", "id": "term.tag.decode", "default": "Decode", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.diplomacy", "default": "Diplomacy", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.disrupt", "default": "Disrupt", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.emp", "default": "EMP", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.explosive", "default": "Explosive", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.hack", "default": "Hack", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.heavy", "default": "Heavy", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.non_lethal", "default": "Non-Lethal", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.parley", "default": "Parley", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.precision", "default": "Precision", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.recon", "default": "Recon", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.sabotage", "default": "Sabotage", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.snipe", "default": "Snipe", "notes": ["Short skill action tag for gear pills."]},
    {"ctx": "action_tag", "id": "term.tag.tactical", "default": "Tactical", "notes": ["Short skill action tag for gear pills."]},
    # --- Pilot Interception Counter Tags (msgctxt "pilot_tag") ---
    {"ctx": "pilot_tag", "id": "term.pilot_tag.rapid_fire", "default": "Rapid Fire", "notes": ["UFO weak-point / pilot counter tag."]},
    {"ctx": "pilot_tag", "id": "term.pilot_tag.evasive_lock", "default": "Evasive Lock", "notes": ["UFO weak-point / pilot counter tag."]},
    {"ctx": "pilot_tag", "id": "term.pilot_tag.precision_strike", "default": "Precision Strike", "notes": ["UFO weak-point / pilot counter tag."]},
    {"ctx": "pilot_tag", "id": "term.pilot_tag.heavy_burst", "default": "Heavy Burst", "notes": ["UFO weak-point / pilot counter tag."]},
    {"ctx": "pilot_tag", "id": "term.pilot_tag.counter_jam", "default": "Counter-Jam", "notes": ["UFO weak-point / pilot counter tag."]},
    {"ctx": "pilot_tag", "id": "term.pilot_tag.emp_disable", "default": "EMP Disable", "notes": ["UFO weak-point / pilot counter tag."]},
    # --- Skill Scaling Mode Labels ---
    {"ctx": "", "id": "skill.scaling.primary_only", "default": "Primary Attribute", "notes": ["Skill scaling mode label in skill tooltips."]},
    {"ctx": "", "id": "skill.scaling.average_pair", "default": "Average of Pair", "notes": ["Skill scaling mode label in skill tooltips."]},
    {"ctx": "", "id": "skill.scaling.highest_of_pair", "default": "Highest of Pair", "notes": ["Skill scaling mode label in skill tooltips."]},

    # --- UX Overhaul Phase 1: Tooltips, Options Modal, Dispatch Modal & Redesigned Mission Screen ---
    {"ctx": "", "id": "hud.button.options", "default": "Options", "notes": ["Compact header button opening the dedicated Options modal."]},
    {"ctx": "", "id": "hud.header.squad_actions", "default": "SQUAD ACTIONS (CLICK ANY SKILL)", "notes": ["Right-panel header above all 3 soldiers' inline skill buttons."]},
    {"ctx": "", "id": "audio.sound_short", "default": "SFX", "notes": ["Compact mute button label when sound is ON."]},
    {"ctx": "", "id": "audio.muted_short", "default": "MUTE", "notes": ["Compact mute button label when sound is muted."]},
    {"ctx": "", "id": "skill.chance_placeholder", "default": "--", "notes": ["Displayed under inline skill icon before a revealed hex is selected."]},
    {"ctx": "badge", "id": "skill.icon.great_match", "default": "★", "notes": ["Compact corner symbol on inline skill button indicating Great Match."]},
    {"ctx": "badge", "id": "skill.icon.poor_match", "default": "!", "notes": ["Compact corner symbol on inline skill button indicating Poor Match."]},
    {
        "ctx": "",
        "id": "skill.tooltip.breakdown_expanded",
        "default": "{soldier} Odds Formula:\nBase {base}% + Attr +{attr}% + Skill +{skill}%\nConsumable +{consumable}% + Gear +{gear}% + Match +{match}%\nAnalyzed +{analyzed}% - Diff {diff}%\nFinal (Clamped 10-98%): {chance}%",
        "notes": ["Shift-expanded detailed probability breakdown for Mission inline skill buttons."],
    },
    {"ctx": "", "id": "tooltip.hint.expand", "default": "Hold [Shift] for detailed math", "notes": ["Footer hint on Shift-expandable tooltip when collapsed."]},
    {"ctx": "", "id": "tooltip.hint.collapse", "default": "Release [Shift] to hide details", "notes": ["Footer hint on Shift-expandable tooltip when expanded."]},
    {
        "ctx": "",
        "id": "tooltip.alien_control.summary",
        "default": "Alien Control: {pct}% (Funding penalty: -{penalty}%)",
        "notes": ["Compact tooltip summary for Geoscape Alien Control meter."],
    },
    {
        "ctx": "",
        "id": "tooltip.alien_control.details",
        "default": "Formula: Factor = 1 - {pct}/120 (min 0.10, max 1.00) = {factor}\nProjected Gross Income: {gross} Cr\nProjected Upkeep: -{upkeep} Cr\nNet Funding Cycle: {net} Cr",
        "notes": ["Shift-expanded funding formula for Alien Control meter."],
    },
    {
        "ctx": "",
        "id": "tooltip.resource.summary",
        "default": "Global Stock: {amount}",
        "notes": ["Compact tooltip summary for Geoscape resource chips."],
    },
    {"ctx": "", "id": "tooltip.resource.details.credits", "default": "Global Currency\nUsed to build bases, facilities, hire staff, craft gear, and synthesize Earth materials.", "notes": ["Shift-expanded info for Credits."]},
    {"ctx": "", "id": "tooltip.resource.details.steelite", "default": "Terran Structural Material (Tier 1)\nUsed for new bases, Radar Arrays, Labs, Workshops, and starter gear. Synthesizable from Credits.", "notes": ["Shift-expanded info for Steelite."]},
    {"ctx": "", "id": "tooltip.resource.details.volt_cells", "default": "Terran Energy Material (Tier 1)\nUsed for Radar Arrays, gadgets, weapons, and EMP modules. Synthesizable from Credits.", "notes": ["Shift-expanded info for Volt-Cells."]},
    {"ctx": "", "id": "tooltip.resource.details.titan_alloy", "default": "Terran Structural Material (Tier 2)\nUsed for Advanced Medbay, Hyper Radar, and heavy armor/weapons. Synthesizable after metallurgy tech.", "notes": ["Shift-expanded info for Titan-Alloy."]},
    {"ctx": "", "id": "tooltip.resource.details.xeno_shell", "default": "Alien Structural Material (Tier 1)\nSalvaged from UFOs and missions. Used for Xeno-Armor and Tier 2 gear.", "notes": ["Shift-expanded info for Xeno-Shell."]},
    {"ctx": "", "id": "tooltip.resource.details.plasma_core", "default": "Alien Energy Material (Tier 2)\nSalvaged from alien tech & raids. Used for plasma weapons, pods, and consumables.", "notes": ["Shift-expanded info for Plasma-Core."]},
    {"ctx": "", "id": "tooltip.resource.details.star_crystal", "default": "Alien Crystal Material (Tier 2)\nRare salvage for top-tier weapons, Envoy gear, and the Star-Breacher Shuttle.", "notes": ["Shift-expanded info for Star-Crystal."]},
    {"ctx": "", "id": "tooltip.hex.fog_title", "default": "Unexplored Hex", "notes": ["Tooltip title for fogged hex tile."]},
    {"ctx": "", "id": "tooltip.hex.fog_summary", "default": "Clear an adjacent hex to reveal this sector.", "notes": ["Tooltip summary for fogged hex tile."]},
    {"ctx": "", "id": "tooltip.hex.fog_details", "default": "Hex coordinates: ({x}, {y})", "notes": ["Shift-expanded coordinates for hex tile."]},
    {"ctx": "", "id": "tooltip.hex.cleared_title", "default": "Cleared Hex", "notes": ["Tooltip title for cleared hex tile."]},
    {"ctx": "", "id": "tooltip.hex.cleared_summary", "default": "Sector secured! Neighboring hexes are revealed.", "notes": ["Tooltip summary for cleared hex tile."]},
    {"ctx": "", "id": "tooltip.hex.revealed_summary", "default": "{type} — Click to inspect challenge", "notes": ["Tooltip summary for revealed uncleared hex tile."]},
    {
        "ctx": "",
        "id": "tooltip.hex.revealed_details",
        "default": "Hex: ({x}, {y}) | Challenge Tier: {tier}\nBase Fail Damage: {damage} HP\nFailed Attempts: {fails} | Analyzed Bonus: +{bonus}%",
        "notes": ["Shift-expanded details for revealed hex tile."],
    },
    {"ctx": "", "id": "tooltip.radar.title", "default": "Objective Radar", "notes": ["Tooltip title for Mission Objective radar pill."]},
    {
        "ctx": "",
        "id": "tooltip.radar.details",
        "default": "From Hex: ({fx}, {fy}) -> Objective: ({ox}, {oy})\nOffset Vector: ({dx}, {dy}) | Hex Distance: {dist}",
        "notes": ["Shift-expanded radar vector details."],
    },
    {"ctx": "", "id": "tooltip.skill.no_hex_selected", "default": "Select a revealed hex on the board to preview odds.", "notes": ["Skill tooltip summary when no hex is selected."]},
    {"ctx": "", "id": "tooltip.skill.approach_line", "default": "{approach} — {chance}% success", "notes": ["Skill tooltip summary line showing best approach and success %."]},
    {"ctx": "", "id": "options.title", "default": "OPTIONS", "notes": ["Options modal header title."]},
    {"ctx": "", "id": "options.section.audio", "default": "Audio", "notes": ["Options modal audio section heading."]},
    {"ctx": "", "id": "options.audio.mute_all", "default": "Mute All Audio", "notes": ["Options modal master mute toggle."]},
    {"ctx": "", "id": "options.audio.sfx_volume", "default": "SFX Volume", "notes": ["Options modal SFX slider label."]},
    {"ctx": "", "id": "options.audio.music_volume", "default": "Music Volume", "notes": ["Options modal music slider label."]},
    {"ctx": "", "id": "options.audio.voice_enabled", "default": "Voice-Over Enabled", "notes": ["Options modal voice-over toggle."]},
    {"ctx": "", "id": "options.audio.voice_volume", "default": "Voice Volume", "notes": ["Options modal voice volume slider label."]},
    {"ctx": "", "id": "options.section.gameplay", "default": "Gameplay & Display", "notes": ["Options modal gameplay section heading."]},
    {"ctx": "", "id": "options.gameplay.language", "default": "Language", "notes": ["Options modal language selector label."]},
    {"ctx": "", "id": "options.gameplay.screen_shake", "default": "Screen Shake", "notes": ["Options modal screen shake toggle."]},
    {"ctx": "", "id": "options.gameplay.show_comics", "default": "Show Challenge Comics", "notes": ["Options modal toggle for comic result panels (uncheck for Fast Mode)."]},
    {"ctx": "", "id": "options.gameplay.tutorials", "default": "Tutorial Tips", "notes": ["Options modal toggle for contextual tutorial tips."]},
    {"ctx": "", "id": "options.gameplay.reset_tutorials", "default": "Reset Tutorials", "notes": ["Options modal button resetting all seen tutorial tips."]},
    {"ctx": "", "id": "options.gameplay.tutorials_reset_done", "default": "Tutorials reset!", "notes": ["Inline confirmation message after resetting tutorials."]},
    {"ctx": "", "id": "options.button.save_and_title", "default": "Save & Return to Title", "notes": ["Contextual Options modal footer button shown during active Geoscape run."]},
    {"ctx": "", "id": "options.button.resume", "default": "Resume", "notes": ["Options modal close/resume button."]},
    {"ctx": "", "id": "options.button.quit_game", "default": "Quit Game", "notes": ["Desktop-only button exiting the game cleanly (hidden on Web builds)."]},
    {"ctx": "", "id": "options.gameplay.fullscreen", "default": "Fullscreen", "notes": ["Options modal display toggle switching between windowed and fullscreen mode."]},
    {"ctx": "", "id": "options.save.header", "default": "Export / Import Save", "notes": ["Collapsible Options modal header for cross-platform JSON save transfer."]},
    {"ctx": "", "id": "options.save.export_button", "default": "Export Save", "notes": ["Button exporting persistent profile and active run as JSON."]},
    {"ctx": "", "id": "options.save.import_button", "default": "Import Save", "notes": ["Button validating and importing a pasted JSON save bundle."]},
    {"ctx": "", "id": "options.save.placeholder", "default": "Paste a Project Star Squad JSON save bundle here...", "notes": ["Placeholder text inside the Options modal save transfer TextEdit."]},
    {"ctx": "", "id": "options.save.error_no_manager", "default": "Save manager is unavailable.", "notes": ["Error shown if export/import is triggered without a SaveManager."]},
    {"ctx": "", "id": "options.save.exported_web", "default": "Save copied to clipboard and downloaded as JSON!", "notes": ["Success status after exporting save in a Web browser."]},
    {"ctx": "", "id": "options.save.exported_clipboard", "default": "Save copied to clipboard!", "notes": ["Success status after exporting save when backup file could not be written."]},
    {"ctx": "", "id": "options.save.exported_desktop", "default": "Save copied to clipboard and backed up to: {path}", "notes": ["Success status after exporting save on Desktop. {path} is the backup file path."]},
    {"ctx": "", "id": "options.save.import_error", "default": "Could not import save ({reason}). Existing saves were kept safe.", "notes": ["Error status when pasted save JSON fails validation. {reason} is a short error code."]},
    {"ctx": "", "id": "options.save.import_success", "default": "Save imported! Returning to title screen.", "notes": ["Success status after validating and importing a save bundle."]},
    {"ctx": "", "id": "geoscape.button.intercept_ufo", "default": "Intercept UFO", "notes": ["Primary UFO inspector button opening the UFO Dispatch Modal."]},
    {"ctx": "", "id": "dispatch.title", "default": "INTERCEPT: {type}", "notes": ["UFO Dispatch Modal title."]},
    {"ctx": "", "id": "dispatch.ufo_meta", "default": "Goal: {goal} (Tier {tier}) | {continent} ({x}, {y}) | Speed: {speed}", "notes": ["UFO Dispatch Modal metadata subtitle."]},
    {"ctx": "", "id": "dispatch.header.interceptors", "default": "SELECT INTERCEPTORS (FASTEST ETA FIRST)", "notes": ["UFO Dispatch Modal list section heading."]},
    {"ctx": "", "id": "dispatch.button.cancel", "default": "Cancel", "notes": ["UFO Dispatch Modal cancel button."]},
    {"ctx": "", "id": "dispatch.button.launch", "default": "Launch Interceptors", "notes": ["UFO Dispatch Modal primary launch button."]},
    {"ctx": "", "id": "dispatch.fighter_header", "default": "{fighter} — {base}", "notes": ["Interceptor card header in Dispatch Modal."]},
    {"ctx": "", "id": "dispatch.pilot_line", "default": "Pilot: {pilot}", "notes": ["Pilot name label on interceptor card."]},
    {"ctx": "", "id": "dispatch.no_pilot_short", "default": "Unassigned", "notes": ["Fallback label when no pilot is paired."]},
    {"ctx": "", "id": "dispatch.eta_hours", "default": "ETA {hours}h", "notes": ["Compact ETA readout on interceptor card."]},
    {"ctx": "", "id": "dispatch.status.ready", "default": "READY", "notes": ["Interceptor ready badge."]},
    {"ctx": "", "id": "dispatch.status.in_flight", "default": "In Flight", "notes": ["Interceptor busy/in-flight badge."]},
    {"ctx": "", "id": "dispatch.status.repairing", "default": "Repairing", "notes": ["Interceptor repairing/damaged badge."]},
    {"ctx": "", "id": "dispatch.status.no_pilot", "default": "No Pilot", "notes": ["Interceptor has no unassigned pilot badge."]},
    {"ctx": "pilot_status", "id": "dispatch.status.pilot_ko", "default": "Pilot KO", "gendered": True, "notes": ["Gendered status badge when pilot is knocked out."]},
    {"ctx": "", "id": "dispatch.tooltip.no_upgrades", "default": "None", "notes": ["Tooltip placeholder when fighter has no upgrades installed."]},
    {"ctx": "", "id": "dispatch.tooltip.summary", "default": "Status: {status} | ETA: {eta}h", "notes": ["Compact tooltip summary for interceptor dispatch card."]},
    {
        "ctx": "",
        "id": "dispatch.tooltip.details",
        "default": "Pilot: {pilot} (GUN {gunnery} / EVA {evasion} / SYS {systems})\nInstalled Pods: {upgrades}\nDistance: {dist} / Speed: {speed} = ETA {eta}h",
        "notes": ["Shift-expanded tooltip details for interceptor dispatch card."],
    },
    {
        "ctx": "",
        "id": "dispatch.selected_one",
        "plural_id": "dispatch.selected_many",
        "default": "{count} Interceptor Selected",
        "default_plural": "{count} Interceptors Selected",
        "notes": ["Selected interceptor count readout in UFO Dispatch Modal footer."],
    },

    # --- UX Overhaul Phase 2: Management Nav Bar, Drag-and-Drop, Soldiers & Interceptors Screens ---
    {"ctx": "", "id": "geoscape.button.soldiers", "default": "Soldiers", "notes": ["Direct Geoscape top-bar shortcut button opening SoldiersScreen."]},
    {"ctx": "", "id": "geoscape.button.interceptors", "default": "Interceptors", "notes": ["Direct Geoscape top-bar shortcut button opening InterceptorsScreen."]},
    {"ctx": "", "id": "base.error.fighter_in_flight", "default": "Cannot reassign while fighter is in flight.", "notes": ["Validation error when editing pilot of an airborne or destroyed fighter."]},
    {"ctx": "", "id": "base.error.pilot_in_flight", "default": "Pilot is currently flying another interceptor.", "notes": ["Validation error when pulling a pilot off an airborne fighter."]},
    {"ctx": "", "id": "nav.button.globe", "default": "← Globe (Esc)", "notes": ["Left-side back button on shared ManagementNavBar."]},
    {"ctx": "", "id": "nav.tab.soldiers", "default": "Soldiers", "notes": ["ManagementNavBar screen button: Soldiers."]},
    {"ctx": "", "id": "nav.tab.interceptors", "default": "Interceptors", "notes": ["ManagementNavBar screen button: Interceptors."]},
    {"ctx": "", "id": "nav.tab.manufacturing", "default": "Manufacturing", "notes": ["ManagementNavBar screen button: Manufacturing."]},
    {"ctx": "", "id": "nav.tab.research", "default": "Research", "notes": ["ManagementNavBar screen button: Research."]},
    {"ctx": "", "id": "nav.tab.buildings", "default": "Base Building", "notes": ["ManagementNavBar screen button: Base Building."]},
    {"ctx": "", "id": "nav.tab.encyclopedia", "default": "Encyclopedia", "notes": ["ManagementNavBar screen button: Encyclopedia (Phase 3)."]},
    {"ctx": "", "id": "nav.tooltip.encyclopedia_soon", "default": "Open Star-Pedia Encyclopedia", "notes": ["Tooltip on Encyclopedia nav button."]},
    {"ctx": "", "id": "drag.unequip_x", "default": "×", "notes": ["Compact quick-unequip button label on filled EquipmentDropSlot."]},
    {"ctx": "", "id": "drag.qty_badge", "default": "×{count}", "notes": ["Quantity badge on InventoryItemTile card."]},
    {"ctx": "", "id": "drag.tray_hint", "default": "Drag to equip · Double-click for quick equip · Drag equipped item here to unequip", "notes": ["Compact hint on right side of bottom inventory tray header."]},
    {"ctx": "", "id": "drag.drop_weapon", "default": "Drop Weapon Here", "notes": ["Empty Weapon EquipmentDropSlot placeholder."]},
    {"ctx": "", "id": "drag.drop_armor", "default": "Drop Armor Here", "notes": ["Empty Armor EquipmentDropSlot placeholder."]},
    {"ctx": "", "id": "drag.drop_pilot", "default": "Drop Pilot Here", "notes": ["Empty Pilot EquipmentDropSlot placeholder."]},
    {"ctx": "", "id": "drag.drop_pod", "default": "Drop Upgrade Pod", "notes": ["Empty Fighter Pod EquipmentDropSlot placeholder."]},
    {"ctx": "", "id": "drag.hint_weapon", "default": "Drag a weapon from Shared Storage below to equip.", "notes": ["Tooltip on empty weapon drop slot."]},
    {"ctx": "", "id": "drag.hint_armor", "default": "Drag armor from Shared Storage below to equip.", "notes": ["Tooltip on empty armor drop slot."]},
    {"ctx": "", "id": "drag.hint_pilot", "default": "Drag an active pilot from the Available Pilots tab below.", "notes": ["Tooltip on empty pilot drop slot."]},
    {"ctx": "", "id": "drag.hint_pod", "default": "Drag a fighter pod module from Hangar Storage below.", "notes": ["Tooltip on empty fighter pod drop slot."]},
    {"ctx": "", "id": "drag.stat.bonus", "default": "+{val}% gear", "notes": ["Compact gear bonus pill on InventoryItemTile."]},
    {"ctx": "", "id": "drag.tooltip.compare", "default": "Currently equipped: {item} ({stats})", "notes": ["Shift-tooltip comparison line against currently equipped weapon/armor."]},
    {"ctx": "", "id": "soldiers.header.roster", "default": "SOLDIERS ({count}/{cap})", "notes": ["Right-panel roster header on SoldiersScreen."]},
    {"ctx": "", "id": "soldiers.header.attributes", "default": "ATTRIBUTES (1–24)", "notes": ["Attributes section header on SoldiersScreen."]},
    {"ctx": "", "id": "soldiers.header.equipment", "default": "EQUIPMENT SLOTS (DRAG & DROP)", "notes": ["Equipment slots section header on SoldiersScreen."]},
    {"ctx": "", "id": "soldiers.header.consumables", "default": "SKILL CONSUMABLES AUTO-REFILL", "notes": ["Consumable auto-refill status strip header on SoldiersScreen."]},
    {"ctx": "", "id": "soldiers.header.equipped_skills", "default": "EQUIPPED SKILLS ({count}/{max})", "notes": ["Equipped skills panel header on SoldiersScreen."]},
    {"ctx": "", "id": "soldiers.header.skill_library", "default": "LEARNABLE SKILL LIBRARY", "notes": ["Skill library panel header on SoldiersScreen."]},
    {"ctx": "", "id": "soldiers.header.storage", "default": "SHARED STORAGE", "notes": ["Bottom inventory tray header on SoldiersScreen."]},
    {"ctx": "", "id": "soldiers.badge.xp_ready", "default": "★ XP", "notes": ["Badge on soldier roster card when enough XP to upgrade an attribute."]},
    {"ctx": "", "id": "soldiers.xp_badge", "default": "XP: {xp}", "notes": ["Available XP pill in soldier/pilot dossier header."]},
    {"ctx": "", "id": "soldiers.roster_line", "default": "{role} · {hp}/{max_hp} HP · {status}", "notes": ["Compact second line on soldier roster card."]},
    {"ctx": "", "id": "soldiers.button.recruit", "default": "Recruit Soldier ({cost} Cr · {count}/{cap})", "notes": ["Recruit soldier button showing cost and quarters capacity."]},
    {"ctx": "", "id": "soldiers.button.unequip", "default": "Unequip", "notes": ["Unequip skill button on SoldiersScreen."]},
    {"ctx": "", "id": "soldiers.button.equip", "default": "Equip", "notes": ["Equip learned skill button on SoldiersScreen."]},
    {"ctx": "", "id": "soldiers.button.learn", "default": "Learn ({cost} XP)", "notes": ["Learn new skill button showing XP cost."]},
    {"ctx": "", "id": "soldiers.consumable_status", "default": "{skill}: {charges}/{max} (Stock {stock})", "notes": ["Compact status pill for consumable skill charges & storage stock."]},
    {"ctx": "", "id": "soldiers.consumables_none", "default": "No consumable skills equipped.", "notes": ["Shown when soldier has zero consumable skills equipped."]},
    {"ctx": "", "id": "soldiers.filter.all", "default": "All", "notes": ["Inventory filter tab: All."]},
    {"ctx": "", "id": "soldiers.filter.weapon", "default": "Weapons", "notes": ["Inventory filter tab: Weapons."]},
    {"ctx": "", "id": "soldiers.filter.armor", "default": "Armor", "notes": ["Inventory filter tab: Armor."]},
    {"ctx": "", "id": "soldiers.filter.consumable", "default": "Consumables", "notes": ["Inventory filter tab: Consumables."]},
    {"ctx": "", "id": "soldiers.storage_empty", "default": "No matching items in Global Storage.", "notes": ["Shown in empty bottom tray."]},
    {"ctx": "", "id": "soldiers.tooltip.assignment_locked", "default": "Requires matching base facility.", "notes": ["Tooltip when Medbay or Training Gym is not built."]},
    {"ctx": "", "id": "soldiers.tooltip.assignment.duty", "default": "Ready for missions at this base.", "notes": ["Tooltip for Duty assignment."]},
    {"ctx": "", "id": "soldiers.tooltip.assignment.medbay", "default": "Recovers HP rapidly while stationed at base.", "notes": ["Tooltip for Medbay assignment."]},
    {"ctx": "", "id": "soldiers.tooltip.assignment.training_gym", "default": "Earns passive XP every in-game hour.", "notes": ["Tooltip for Training Gym assignment."]},
    {"ctx": "", "id": "soldiers.tooltip.assignment_details.duty", "default": "Passive recovery: 0.2 HP/hr (standard rest).", "notes": ["Shift-tooltip rate for Duty."]},
    {"ctx": "", "id": "soldiers.tooltip.assignment_details.medbay", "default": "Medbay: 1.0 HP/hr | Advanced Medbay: 2.0 HP/hr. Auto-returns when full HP.", "notes": ["Shift-tooltip rate for Medbay."]},
    {"ctx": "", "id": "soldiers.tooltip.assignment_details.training_gym", "default": "Training Gym: +2 XP/hr passively for assigned heroes.", "notes": ["Shift-tooltip rate for Training Gym."]},
    {"ctx": "", "id": "soldiers.tooltip.brawn_hp", "default": "Brawn also grants +1 Max HP per level!", "notes": ["Extra detail in Brawn Shift-tooltip."]},
    {"ctx": "", "id": "soldiers.tooltip.attr_effect", "default": "Improves matching challenge skill odds by +3% per level.", "notes": ["Extra detail in non-Brawn attribute Shift-tooltip."]},
    {"ctx": "", "id": "soldiers.tooltip.attr_summary", "default": "Upgrade {level} -> {next} for {cost} XP", "notes": ["Compact tooltip summary for attribute +1 button."]},
    {"ctx": "", "id": "soldiers.tooltip.attr_details", "default": "Cost Formula: 20 × {level}^1.4 (rounded) = {cost} XP\n{extra}", "notes": ["Shift-tooltip math for attribute upgrade cost."]},
    {"ctx": "", "id": "soldiers.tooltip.skill_details", "default": "Skill Bonus: +{bonus}% | Scaling: {scaling}\nRequires: {reqs}\nTags: {tags}", "notes": ["Shift-tooltip details for skill card on SoldiersScreen."]},
    {"ctx": "", "id": "interceptors.header.list", "default": "INTERCEPTORS ({count})", "notes": ["Right-panel craft list header on InterceptorsScreen."]},
    {"ctx": "", "id": "interceptors.header.support_craft", "default": "SUPPORT CRAFT", "notes": ["Subheader for Transports & Star-Breacher Shuttle on InterceptorsScreen."]},
    {"ctx": "", "id": "interceptors.header.pilot_slot", "default": "ASSIGNED PILOT (DRAG & DROP)", "notes": ["Pilot drop slot header on InterceptorsScreen."]},
    {"ctx": "", "id": "interceptors.header.pods", "default": "UPGRADE POD SLOTS ({count}/{max})", "notes": ["Upgrade pods header on InterceptorsScreen."]},
    {"ctx": "", "id": "interceptors.header.storage", "default": "HANGAR TRAY", "notes": ["Bottom tray header on InterceptorsScreen."]},
    {"ctx": "", "id": "interceptors.list_line", "default": "{status} · {pilot}", "notes": ["Compact second line on fighter card in InterceptorsScreen list."]},
    {"ctx": "", "id": "interceptors.transport_line", "default": "{name} — {status}", "notes": ["Transport status card line on InterceptorsScreen."]},
    {"ctx": "", "id": "interceptors.special_shuttle_ready", "default": "★ Star-Breacher Shuttle READY", "notes": ["Special craft status card when Star-Breacher Shuttle is built."]},
    {"ctx": "", "id": "interceptors.button.recruit_pilot", "default": "Recruit Pilot ({cost} Cr · {count}/{cap})", "notes": ["Recruit pilot button on InterceptorsScreen."]},
    {"ctx": "", "id": "interceptors.button.build_fighter", "default": "Build New Fighter →", "notes": ["Shortcut button routing from InterceptorsScreen to Manufacturing."]},
    {"ctx": "", "id": "interceptors.stats_summary", "default": "Pod Bonuses: GUN +{gun}% · SYS +{sys}% · Crash +{crash}% · Exh +{exh}", "notes": ["Fighter pod bonus summary line on InterceptorsScreen."]},
    {"ctx": "", "id": "interceptors.tooltip.stats_details", "default": "Installed Pods: {pods}/{max_pods}\nGunnery Bonus: +{gun}% | Systems Bonus: +{sys}%\nCrash-Land Bonus: +{crash}% | Exhaustion Bonus: +{exh}", "notes": ["Shift-tooltip breakdown for fighter pod bonuses."]},
    {"ctx": "", "id": "interceptors.tray_tab.upgrades", "default": "Fighter Upgrades", "notes": ["Bottom tray tab: Fighter Upgrades."]},
    {"ctx": "", "id": "interceptors.tray_tab.pilots", "default": "Available Pilots", "notes": ["Bottom tray tab: Available Pilots."]},
    {"ctx": "", "id": "interceptors.upgrades_empty", "default": "No fighter upgrade pods in storage. Craft them in Manufacturing!", "notes": ["Empty message on Fighter Upgrades tray tab."]},
    # --- Phase 3 UX: Globe Command Dock ---
    {"ctx": "", "id": "geoscape.dock.soldiers_badge", "default": "Soldiers ({count})", "notes": ["Globe dock button with count of wounded heroes needing Medbay."]},
    {"ctx": "", "id": "geoscape.dock.manufacturing_badge", "default": "Manufacturing ({count})", "notes": ["Globe dock button with count of active workshop orders."]},
    {"ctx": "", "id": "geoscape.dock.research_badge", "default": "Research ({count} idle)", "notes": ["Globe dock button with count of idle scientists."]},
    # --- Phase 3 UX: Manufacturing Screen & New Production Modal ---
    {"ctx": "", "id": "mfg.title", "default": "MANUFACTURING", "notes": ["Header title on ManufacturingScreen."]},
    {"ctx": "", "id": "mfg.header.technicians", "default": "Technicians: {idle} idle / {total} (Cap {cap})", "notes": ["Global technician pool summary on ManufacturingScreen."]},
    {"ctx": "", "id": "mfg.header.speed_bonus", "default": "Workshop +15%", "notes": ["Global speed bonus badge when advanced_terran_metallurgy is researched."]},
    {"ctx": "", "id": "mfg.header.storage", "default": "STORAGE & RESOURCES", "notes": ["Right panel header on ManufacturingScreen."]},
    {"ctx": "", "id": "mfg.tooltip.speed_summary", "default": "Advanced Terran Metallurgy is boosting all orders by +15%!", "notes": ["Base hover tooltip for Workshop speed bonus."]},
    {"ctx": "", "id": "mfg.tooltip.speed_details", "default": "ETA = Base Work Hours / (Technicians × 1.15)\nApplies globally across all active production orders.", "notes": ["Shift-expanded tooltip for Workshop speed bonus."]},
    {"ctx": "", "id": "mfg.button.hire_tech", "default": "Hire Technician ({cost} Cr)", "notes": ["Button to hire a global technician."]},
    {"ctx": "", "id": "mfg.button.new_production", "default": "+ New Production", "notes": ["Button opening the NewProductionModal."]},
    {"ctx": "", "id": "mfg.button.cancel_refund", "default": "Cancel (Refund)", "notes": ["Cancel active order and refund remaining uncompleted batches."]},
    {"ctx": "", "id": "mfg.empty_queue", "default": "No active workshop orders. Queue Earth materials, gear, or fighter pods!", "notes": ["Empty state message when manufacturing queue is empty."]},
    {"ctx": "", "id": "mfg.order.remaining", "default": "Remaining: {rem} batch(es) (×{batch} each)", "notes": ["Remaining batch readout on active manufacturing card."]},
    {"ctx": "", "id": "mfg.order.eta", "default": "ETA: {hours} h · {techs} tech(s)", "notes": ["Live ETA readout on active manufacturing card."]},
    {"ctx": "", "id": "mfg.order.paused", "default": "Paused (0 technicians assigned)", "notes": ["Shown when an active manufacturing order has 0 technicians."]},
    {"ctx": "", "id": "mfg.batch_yield", "default": "Yield: ×{qty}", "notes": ["Batch yield badge on NewProductionModal blueprint cards."]},
    {"ctx": "", "id": "mfg.modal.title", "default": "NEW PRODUCTION ORDER", "notes": ["Header title of NewProductionModal."]},
    {"ctx": "", "id": "mfg.modal.start", "default": "Start Production", "notes": ["Confirm button inside NewProductionModal."]},
    {"ctx": "", "id": "mfg.modal.none_unlocked", "default": "No blueprints unlocked in this category yet. Complete research to unlock more!", "notes": ["Empty category message inside NewProductionModal."]},
    {"ctx": "", "id": "mfg.modal.select_prompt", "default": "Select a blueprint on the left to configure quantity and technicians.", "notes": ["Right-pane prompt before selecting a blueprint."]},
    {"ctx": "", "id": "mfg.config.quantity", "default": "Quantity: {qty} (Total ×{total})", "notes": ["Quantity selector readout in NewProductionModal."]},
    {"ctx": "", "id": "mfg.config.technicians", "default": "Technicians: {count} ({idle} idle)", "notes": ["Technician selector readout in NewProductionModal."]},
    {"ctx": "", "id": "mfg.config.total_cost", "default": "Total Cost: {cost}", "notes": ["Total upfront cost readout in NewProductionModal."]},
    {"ctx": "", "id": "mfg.config.eta", "default": "Estimated Time: {hours} h", "notes": ["Estimated completion hours in NewProductionModal."]},
    {"ctx": "", "id": "mfg.cat.material", "default": "Earth Materials", "notes": ["Workshop category tab for Terran material synthesis."]},
    {"ctx": "", "id": "mfg.cat.consumable", "default": "Consumables", "notes": ["Workshop category tab for skill consumables."]},
    {"ctx": "", "id": "mfg.cat.weapon", "default": "Weapons", "notes": ["Workshop category tab for soldier weapons."]},
    {"ctx": "", "id": "mfg.cat.armor", "default": "Armor", "notes": ["Workshop category tab for soldier armor."]},
    {"ctx": "", "id": "mfg.cat.fighter_upgrade", "default": "Fighter Pods", "notes": ["Workshop category tab for fighter upgrade pods."]},
    {"ctx": "", "id": "mfg.cat.craft", "default": "Craft", "notes": ["Workshop category tab for special craft."]},
    {"ctx": "", "id": "mfg.filter.resources", "default": "Res", "notes": ["Compact storage filter chip: Resources."]},
    {"ctx": "", "id": "mfg.filter.consumable", "default": "Ammo", "notes": ["Compact storage filter chip: Consumables."]},
    {"ctx": "", "id": "mfg.filter.weapon", "default": "Wpn", "notes": ["Compact storage filter chip: Weapons."]},
    {"ctx": "", "id": "mfg.filter.armor", "default": "Arm", "notes": ["Compact storage filter chip: Armor."]},
    {"ctx": "", "id": "mfg.filter.fighter_upgrade", "default": "Pods", "notes": ["Compact storage filter chip: Fighter Pods."]},
    # --- Phase 3 UX: Research Screen & New Research Modal ---
    {"ctx": "", "id": "res.title", "default": "RESEARCH LAB", "notes": ["Header title on ResearchScreen."]},
    {"ctx": "", "id": "res.header.scientists", "default": "Scientists: {idle} idle / {total} (Cap {cap})", "notes": ["Global scientist pool summary on ResearchScreen."]},
    {"ctx": "", "id": "res.button.hire_sci", "default": "Hire Scientist ({cost} Cr)", "notes": ["Button to hire a global scientist."]},
    {"ctx": "", "id": "res.button.new_research", "default": "+ New Research", "notes": ["Button opening the NewResearchModal."]},
    {"ctx": "", "id": "res.empty_projects", "default": "No active research projects. Assign scientists to unlock new gear and intel!", "notes": ["Empty state when no research projects are running."]},
    {"ctx": "", "id": "res.project.status", "default": "Breakthrough: {tier} · {hours} h · {sci} sci", "notes": ["Status line on active research card."]},
    {"ctx": "", "id": "res.tooltip.breakthrough_summary", "default": "Hourly Breakthrough: {tier} (~{pct}%/hr)", "notes": ["Base hover tooltip for research breakthrough gauge."]},
    {"ctx": "", "id": "res.tooltip.breakthrough_details", "default": "Formula: ({sci}^0.7 × (1 + 0.05 × {hours})) / {comp} = {pct}%/hr\nMore scientists help, with gentle diminishing returns.", "notes": ["Shift-expanded tooltip with exact breakthrough formula."]},
    {"ctx": "", "id": "res.formula.tooltip_details", "default": "Formula: P = (Scientists^0.7 × (1 + 0.05 × Hours)) / Complexity\nMultiple projects can run in parallel across your global lab pool.", "notes": ["Generic Shift-tooltip explaining the research breakthrough formula."]},
    {"ctx": "", "id": "res.header.alien_tech", "default": "ALIEN TECH ({count}/{total})", "notes": ["Right column checklist header for binary alien tech unlocks."]},
    {"ctx": "", "id": "res.alien_tech.collected", "default": "✓ {name} (dup +{credits} Cr)", "notes": ["Collected alien tech item row showing duplicate sell value."]},
    {"ctx": "", "id": "res.alien_tech.missing", "default": "? Unrecovered Alien Artifact", "notes": ["Zero-spoiler placeholder for uncollected alien tech."]},
    {"ctx": "", "id": "res.alien_tech.dup_note", "default": "Unlocked! Future duplicates convert to +{credits} Credits.", "notes": ["Tooltip summary explaining binary unlock duplicate conversion."]},
    {"ctx": "", "id": "res.header.completed", "default": "COMPLETED RESEARCH ({count})", "notes": ["Header for completed technologies archive on ResearchScreen."]},
    {"ctx": "", "id": "res.completed_none", "default": "No technologies completed yet.", "notes": ["Empty message for completed research archive."]},
    {"ctx": "", "id": "res.modal.title", "default": "NEW RESEARCH PROJECT", "notes": ["Header title of NewResearchModal."]},
    {"ctx": "", "id": "res.modal.start", "default": "Start Research", "notes": ["Confirm button in NewResearchModal."]},
    {"ctx": "", "id": "res.modal.show_locked", "default": "Show Locked", "notes": ["Toggle checkbox in NewResearchModal to show known locked non-hidden techs."]},
    {"ctx": "", "id": "res.modal.select_prompt", "default": "Select a technology on the left to inspect unlocks and assign scientists.", "notes": ["Prompt in NewResearchModal configurator before selecting a tech."]},
    {"ctx": "", "id": "res.badge.locked", "default": "Locked", "notes": ["Compact badge for technologies missing prerequisites."]},
    {"ctx": "", "id": "res.card.complexity", "default": "Complexity: {val}", "notes": ["Complexity label on technology card in NewResearchModal."]},
    {"ctx": "", "id": "res.config.unlocks", "default": "Unlocks: {items}", "notes": ["List of manufacturables/effects unlocked by a technology."]},
    {"ctx": "", "id": "res.config.scientists", "default": "Scientists: {count} ({idle} idle)", "notes": ["Scientist count selector in NewResearchModal."]},
    {"ctx": "", "id": "res.config.preview_tier", "default": "Starting Odds: {tier} (~{pct}%/hr)", "notes": ["Live starting hourly breakthrough preview in NewResearchModal."]},
    {"ctx": "", "id": "res.branch.all", "default": "All", "notes": ["Research branch filter: All."]},
    {"ctx": "", "id": "res.branch.core", "default": "Core", "notes": ["Research branch: Core."]},
    {"ctx": "", "id": "res.branch.engineering", "default": "Engineering", "notes": ["Research branch: Engineering."]},
    {"ctx": "", "id": "res.branch.military", "default": "Military", "notes": ["Research branch: Military."]},
    {"ctx": "", "id": "res.branch.harassment", "default": "Harassment", "notes": ["Research branch: Harassment."]},
    {"ctx": "", "id": "res.branch.diplomacy", "default": "Diplomacy", "notes": ["Research branch: Diplomacy."]},
    # --- Phase 3 UX: Base Building Screen ---
    {"ctx": "", "id": "bld.header.title", "default": "BASE BUILDING", "notes": ["Header title on BaseBuildingScreen."]},
    {"ctx": "", "id": "bld.badge.untouchable", "default": "★ Untouchable HQ — Bases cannot be attacked", "notes": ["Kid-friendly reassurance badge on BaseBuildingScreen."]},
    {"ctx": "", "id": "bld.header.under_construction", "default": "UNDER CONSTRUCTION", "notes": ["Section header for active facility queue."]},
    {"ctx": "", "id": "bld.header.completed", "default": "COMPLETED BUILDINGS", "notes": ["Section header for completed facilities grid."]},
    {"ctx": "", "id": "bld.header.owned_bases", "default": "YOUR BASES ({count})", "notes": ["Right panel header listing owned bases."]},
    {"ctx": "", "id": "bld.header.construct", "default": "CONSTRUCT FACILITY", "notes": ["Right panel header for building new facilities."]},
    {"ctx": "", "id": "bld.summary.name_line", "default": "{name} · {continent}", "notes": ["Selected base title and continent."]},
    {"ctx": "", "id": "bld.summary.stats", "default": "Radar {radar}% · Quarters {soldiers} · Hangar {pilots} · Lab {scientists} · Workshop {technicians}", "notes": ["Selected base capacity summary line."]},
    {"ctx": "", "id": "bld.queue.empty", "default": "No facilities currently under construction.", "notes": ["Empty message for base construction queue."]},
    {"ctx": "", "id": "bld.queue.hours_left", "default": "{hours} h left", "notes": ["Remaining hours label on construction queue card."]},
    {"ctx": "", "id": "bld.base_item", "default": "{name} ({continent}) · {count} bld", "notes": ["Compact button text for owned base switcher card."]},
    {"ctx": "", "id": "bld.button.build_new_base", "default": "Build New Base on Globe ({credits} Cr · {steelite} Steelite)", "notes": ["Button that switches to Globe base placement mode."]},
    {"ctx": "", "id": "bld.button.built", "default": "Built", "notes": ["Disabled button label for already-built facility."]},
    {"ctx": "", "id": "bld.button.building", "default": "Under Construction", "notes": ["Disabled button label for queued facility."]},
    {"ctx": "", "id": "bld.button.construct", "default": "Construct", "notes": ["Action button to start building a facility."]},
    {"ctx": "", "id": "bld.requires_tech", "default": "Requires Research: {tech}", "notes": ["Warning label when facility needs a researched technology."]},
    {"ctx": "", "id": "bld.status.started", "default": "Construction started: {facility} ({hours} h).", "notes": ["Status feedback after starting facility construction."]},
    {"ctx": "", "id": "bld.facility_bonus.soldier_quarters", "default": "Houses up to 12 Soldiers stationed at this base.", "notes": ["Short bonus text for Soldier Quarters."]},
    {"ctx": "", "id": "bld.facility_bonus.storage", "default": "Connects this base to Global Shared Storage.", "notes": ["Short bonus text for Storage."]},
    {"ctx": "", "id": "bld.facility_bonus.radar_array", "default": "Scans nearby airspace to detect incoming UFOs.", "notes": ["Short bonus text for Radar Array."]},
    {"ctx": "", "id": "bld.facility_bonus.pilot_hangar", "default": "Supports up to 6 Pilots & Interceptors at this base.", "notes": ["Short bonus text for Pilot Hangar."]},
    {"ctx": "", "id": "bld.facility_bonus.medbay", "default": "Heals stationed heroes at 1.0 HP/hr.", "notes": ["Short bonus text for Medbay."]},
    {"ctx": "", "id": "bld.facility_bonus.research_lab", "default": "Adds +8 global Scientist capacity.", "notes": ["Short bonus text for Research Lab."]},
    {"ctx": "", "id": "bld.facility_bonus.workshop", "default": "Adds +8 global Technician capacity.", "notes": ["Short bonus text for Workshop."]},
    {"ctx": "", "id": "bld.facility_bonus.training_gym", "default": "Grants +2 passive XP/hr to assigned heroes.", "notes": ["Short bonus text for Training Gym."]},
    {"ctx": "", "id": "bld.facility_bonus.advanced_medbay", "default": "Upgrades healing speed to 2.0 HP/hr.", "notes": ["Short bonus text for Advanced Medbay."]},
    {"ctx": "", "id": "bld.facility_bonus.hyper_radar", "default": "Dramatically expands radar detection radius.", "notes": ["Short bonus text for Hyper Radar."]},
    {"ctx": "", "id": "bld.facility_details.soldier_quarters", "default": "Core facility included in every base.\nCapacity: 12 Soldiers.", "notes": ["Shift-tooltip details for Soldier Quarters."]},
    {"ctx": "", "id": "bld.facility_details.storage", "default": "Core facility included in every base.\nAll crafted gear, consumables, and resources share one global pool.", "notes": ["Shift-tooltip details for Storage."]},
    {"ctx": "", "id": "bld.facility_details.radar_array", "default": "Base radar range: 23% of map width (+25% bonus from deep-space radar research).", "notes": ["Shift-tooltip details for Radar Array."]},
    {"ctx": "", "id": "bld.facility_details.pilot_hangar", "default": "Allows recruiting and launching fighters from this base.\nCapacity: 6 Pilots.", "notes": ["Shift-tooltip details for Pilot Hangar."]},
    {"ctx": "", "id": "bld.facility_details.medbay", "default": "Heals wounded heroes automatically and returns them to prior duty at full HP.", "notes": ["Shift-tooltip details for Medbay."]},
    {"ctx": "", "id": "bld.facility_details.research_lab", "default": "Expands the global shared lab pool across all bases by +8 Scientists.", "notes": ["Shift-tooltip details for Research Lab."]},
    {"ctx": "", "id": "bld.facility_details.workshop", "default": "Expands the global shared workshop pool across all bases by +8 Technicians.", "notes": ["Shift-tooltip details for Workshop."]},
    {"ctx": "", "id": "bld.facility_details.training_gym", "default": "Unlocked by Terran Field Gadgets. Assign idle heroes for steady XP gain.", "notes": ["Shift-tooltip details for Training Gym."]},
    {"ctx": "", "id": "bld.facility_details.advanced_medbay", "default": "Unlocked by Alien Materials Analysis. Doubles Medbay healing rate to 2.0 HP/hr.", "notes": ["Shift-tooltip details for Advanced Medbay."]},
    {"ctx": "", "id": "bld.facility_details.hyper_radar", "default": "Unlocked by EMP Countermeasures. Massive continent-spanning UFO tracking.", "notes": ["Shift-tooltip details for Hyper Radar."]},
    # --- Phase 3 UX: Star-Pedia Encyclopedia ---
    {"ctx": "", "id": "pedia.header.title", "default": "STAR-PEDIA", "notes": ["Header title on EncyclopediaScreen."]},
    {"ctx": "", "id": "pedia.filter.unlocked_only", "default": "Unlocked Only", "notes": ["Toggle filter on EncyclopediaScreen."]},
    {"ctx": "", "id": "pedia.empty", "default": "No matching entries found.", "notes": ["Empty state on EncyclopediaScreen."]},
    {"ctx": "", "id": "pedia.cat.equipment", "default": "Equipment", "notes": ["Encyclopedia category tab: Equipment."]},
    {"ctx": "", "id": "pedia.cat.technologies", "default": "Research", "notes": ["Encyclopedia category tab: Research."]},
    {"ctx": "", "id": "pedia.cat.buildings", "default": "Buildings", "notes": ["Encyclopedia category tab: Buildings."]},
    {"ctx": "", "id": "pedia.cat.interceptors", "default": "Interceptors", "notes": ["Encyclopedia category tab: Interceptors."]},
    {"ctx": "", "id": "pedia.subcat.material", "default": "Earth Material", "notes": ["Encyclopedia subcategory badge."]},
    {"ctx": "", "id": "pedia.subcat.consumable", "default": "Consumable", "notes": ["Encyclopedia subcategory badge."]},
    {"ctx": "", "id": "pedia.subcat.weapon", "default": "Weapon", "notes": ["Encyclopedia subcategory badge."]},
    {"ctx": "", "id": "pedia.subcat.armor", "default": "Armor", "notes": ["Encyclopedia subcategory badge."]},
    {"ctx": "", "id": "pedia.subcat.core", "default": "Core", "notes": ["Encyclopedia subcategory badge."]},
    {"ctx": "", "id": "pedia.subcat.engineering", "default": "Engineering", "notes": ["Encyclopedia subcategory badge."]},
    {"ctx": "", "id": "pedia.subcat.military", "default": "Military", "notes": ["Encyclopedia subcategory badge."]},
    {"ctx": "", "id": "pedia.subcat.harassment", "default": "Harassment", "notes": ["Encyclopedia subcategory badge."]},
    {"ctx": "", "id": "pedia.subcat.diplomacy", "default": "Diplomacy", "notes": ["Encyclopedia subcategory badge."]},
    {"ctx": "", "id": "pedia.subcat.facility", "default": "Facility", "notes": ["Encyclopedia subcategory badge."]},
    {"ctx": "", "id": "pedia.subcat.fighter_upgrade", "default": "Fighter Pod", "notes": ["Encyclopedia subcategory badge."]},
    {"ctx": "", "id": "pedia.subcat.craft", "default": "Craft", "notes": ["Encyclopedia subcategory badge."]},
    {"ctx": "", "id": "pedia.status.unlocked", "default": "Unlocked", "notes": ["Encyclopedia status badge."]},
    {"ctx": "", "id": "pedia.status.locked", "default": "Locked", "notes": ["Encyclopedia status badge."]},
    {"ctx": "", "id": "pedia.status.researched", "default": "Researched", "notes": ["Encyclopedia status badge."]},
    {"ctx": "", "id": "pedia.status.active", "default": "In Progress", "notes": ["Encyclopedia status badge."]},
    {"ctx": "", "id": "pedia.status.available", "default": "Available", "notes": ["Encyclopedia status badge."]},
    {"ctx": "", "id": "pedia.dossier.meta", "default": "{category} · {status}", "notes": ["Dossier subtitle line combining category and unlock status."]},
    {"ctx": "", "id": "pedia.dossier.stats", "default": "Stats: {stats}", "notes": ["Dossier stat summary line."]},
    {"ctx": "", "id": "pedia.dossier.complexity", "default": "Complexity: {value}", "notes": ["Dossier research complexity line."]},
    {"ctx": "", "id": "pedia.dossier.cost", "default": "Cost: {cost}", "notes": ["Dossier cost line."]},
    {"ctx": "", "id": "pedia.dossier.unlocks", "default": "Unlocks: {items}", "notes": ["Dossier unlocks line."]},
    {"ctx": "", "id": "pedia.stat.yields", "default": "{resource} ×{qty}", "notes": ["Encyclopedia material synthesis yield badge."]},
    {"ctx": "", "id": "pedia.stat.hp", "default": "Hull {val} HP", "notes": ["Encyclopedia interceptor hull HP stat chip."]},
    {"ctx": "", "id": "pedia.stat.speed", "default": "Speed {val}×", "notes": ["Encyclopedia interceptor speed multiplier chip."]},
    {"ctx": "", "id": "pedia.stat.pods", "default": "{val} Pods", "notes": ["Encyclopedia interceptor upgrade pod slot count chip."]},
    {"ctx": "", "id": "pedia.stat.armor_dr", "default": "Armor -{val}", "notes": ["Encyclopedia interceptor damage reduction chip."]},
    {"ctx": "", "id": "pedia.stat.gun", "default": "Gunnery {val}", "notes": ["Encyclopedia interceptor gunnery bonus chip."]},
    {"ctx": "", "id": "pedia.stat.eva", "default": "Evasion {val}", "notes": ["Encyclopedia interceptor evasion bonus chip."]},
    {"ctx": "", "id": "pedia.stat.sys", "default": "Systems {val}", "notes": ["Encyclopedia interceptor systems bonus chip."]},
    {"ctx": "", "id": "pedia.stat.diff", "default": "Difficulty {val}", "notes": ["Encyclopedia UFO interception difficulty chip."]},
    {"ctx": "", "id": "pedia.stat.dmg", "default": "Damage {val}", "notes": ["Encyclopedia UFO fail damage chip."]},
    {"ctx": "", "id": "pedia.stat.grid", "default": "Grid {w}×{h}", "notes": ["Encyclopedia UFO mission map size chip."]},
    {"ctx": "", "id": "pedia.stat.exh", "default": "Exhaustion +{val}", "notes": ["Encyclopedia UFO exhaustion reward chip."]},
    {"ctx": "", "id": "pedia.stat.weak", "default": "Weak: {tags}", "notes": ["Encyclopedia UFO weak-point counter tags chip."]},
    {"ctx": "", "id": "pedia.stat.atk_pct", "default": "+{val}% Attack", "notes": ["Encyclopedia fighter upgrade attack bonus chip."]},
    {"ctx": "", "id": "pedia.stat.eva_pct", "default": "+{val}% Evasion", "notes": ["Encyclopedia fighter upgrade evasion bonus chip."]},
    {"ctx": "", "id": "pedia.stat.cd", "default": "CD {val}", "notes": ["Encyclopedia skill cooldown chip."]},
    {"ctx": "", "id": "pedia.stat.tags", "default": "Tags: {tags}", "notes": ["Encyclopedia skill counter tags chip."]},
    {"ctx": "", "id": "pedia.stat.pilot_badge", "default": "Pilot", "notes": ["Encyclopedia pilot skill category badge."]},
    {"ctx": "", "id": "pedia.interceptor.hull_name", "default": "Star Interceptor", "notes": ["Base interceptor hull title in Star-Pedia."]},
    {"ctx": "", "id": "pedia.interceptor.hull_desc", "default": "Agile Earth defense fighter built to intercept UFOs and crash-land alien scouts for ground missions.", "notes": ["Base interceptor hull lore in Star-Pedia."]},
    {"ctx": "", "id": "pedia.interceptor.hull_details", "default": "Base Hull: 10 HP · Up to 3 upgrade pods · Crew: 1 Pilot (Gunnery, Evasion, Systems).", "notes": ["Base interceptor hull stats details in Star-Pedia."]},
    {"ctx": "", "id": "pedia.classified.one", "plural_id": "pedia.classified.many", "default": "{count} classified signal remains undiscovered.", "default_plural": "{count} classified signals remain undiscovered.", "notes": ["Zero-spoiler footer count of hidden technologies not yet unlocked."]},
    # --- Bugfix Round: Soldiers/Interceptors upgrade buttons, skill badges & status keys ---
    {"ctx": "", "id": "soldiers.button.upgrade_attr", "default": "+1 ({cost} XP)", "notes": ["Compact stat upgrade button label on SoldiersScreen and InterceptorsScreen."]},
    {"ctx": "", "id": "soldiers.skill_badge.locked_needs_research", "default": "🔒 Needs Research", "notes": ["Short badge next to an equipped consumable skill whose blueprint is not yet researched."]},
    {"ctx": "", "id": "soldiers.skill_badge.out_of_stock", "default": "⚠ Out of Stock", "notes": ["Short badge next to an equipped consumable skill with zero stock in Global Storage."]},
    {"ctx": "", "id": "geoscape.craft_status.in_flight", "default": "In Flight", "notes": ["Craft status when a transport or craft is en route to a site."]},
    {"ctx": "", "id": "geoscape.craft_status.repairing", "default": "Repairing", "notes": ["Craft status when a fighter is repairing at base."]},
    {"ctx": "", "id": "geoscape.run_end.victory_military", "default": "★ VICTORY! The Alien Mothership has fallen! Start a new run with your Veterans!", "notes": ["Geoscape banner/log message on Military Victory."]},
    {"ctx": "", "id": "geoscape.run_end.victory_diplomatic", "default": "★ VICTORY! Peace has been forged with the aliens! Start a new run with your Veterans!", "notes": ["Geoscape banner/log message on Diplomatic Victory."]},
    {"ctx": "map_tag", "id": "geoscape.site_tag.mothership_finale", "default": "MOTHERSHIP", "notes": ["Short uppercase map pin label for the Mothership Finale site."]},
    {"ctx": "map_tag", "id": "geoscape.site_tag.peace_summit", "default": "SUMMIT", "notes": ["Short uppercase map pin label for the Peace Summit site."]},
    # --- GDD v1.3 Scaling & Balance: Hulls, UFO classes, pod cap & victory-meter tooltips ---
    {"ctx": "", "id": "base.error.pod_slots_full", "default": "All upgrade pod slots on this hull are full.", "notes": ["Error when trying to install a pod beyond the hull's upgrade_slots cap."]},
    {"ctx": "", "id": "interceptors.hull_stats_badge", "default": "{hull} · Speed {speed}× · Armor -{armor}", "notes": ["Hull summary badge on InterceptorsScreen header card."]},
    {"ctx": "", "id": "tooltip.victory_meter.raw", "default": "Progress: {raw} / {target} points", "notes": ["Shift-expanded tooltip showing raw Exhaustion or Diplomatic Trust progress."]},
    {"ctx": "", "id": "pedia.subcat.hull", "default": "Interceptor Hull", "notes": ["Encyclopedia subcategory badge for Earth Interceptor hulls."]},
    {"ctx": "", "id": "pedia.subcat.ufo_class", "default": "UFO Class", "notes": ["Encyclopedia subcategory badge for Alien UFO classes."]},
    # --- GDD v1.4 Tactical Skill Tiers, Cooldowns, Passives, Counters & Dogfights ---
    {"ctx": "", "id": "base.error.passive_slots_full", "default": "All passive skill slots are full.", "notes": ["Error when trying to equip a passive skill beyond the unit's passive slot cap."]},
    {"ctx": "", "id": "skill.tier.all", "default": "All", "notes": ["Tier filter chip showing all skills."]},
    {"ctx": "", "id": "skill.tier.basic", "default": "Basic", "notes": ["Skill tier badge for Basic skills (cooldown 0)."]},
    {"ctx": "", "id": "skill.tier.advanced", "default": "Advanced", "notes": ["Skill tier badge for Advanced skills (cooldown 2-3)."]},
    {"ctx": "", "id": "skill.tier.consumable", "default": "Consumable", "notes": ["Skill tier badge for Consumable skills (max 3 charges, no cooldown)."]},
    {"ctx": "", "id": "skill.tier.passive", "default": "Passive", "notes": ["Skill tier badge for Passive aura/trigger skills."]},
    {"ctx": "", "id": "skill.pill.consumable_nocd", "default": "CONSUMABLE · No CD", "notes": ["Compact pill on equipped consumable skill."]},
    {"ctx": "", "id": "skill.pill.advanced_cd", "default": "ADV · CD {count}", "notes": ["Compact pill on advanced skill showing cooldown in cleared tiles."]},
    {"ctx": "badge", "id": "skill.badge.counter", "default": "COUNTER!", "notes": ["Bright gold badge highlighting Prominent Counter skills (+15%)."]},
    {"ctx": "cooldown", "id": "skill.badge.cd", "default": "CD: {count}", "notes": ["Short overlay badge showing remaining cooldown."]},
    {"ctx": "cooldown", "id": "skill.unavailable_cooldown", "default": "Ready in {count} tiles", "notes": ["Disabled reason when an advanced skill is on cooldown."]},
    {"ctx": "", "id": "soldiers.header.equipped_passives", "default": "EQUIPPED PASSIVES ({count}/{max})", "notes": ["Section header above the 2 passive skill slots."]},
    {"ctx": "", "id": "soldiers.passives.empty", "default": "No passive skills equipped yet.", "notes": ["Empty state inside passive slots card."]},
    {"ctx": "", "id": "soldiers.skill_badge.match_class", "default": "★ Class", "notes": ["Badge when a skill matches the soldier's role affinity."]},
    {"ctx": "", "id": "soldiers.skill_badge.cross_class", "default": "Cross", "notes": ["Subtle badge for cross-class learnable skills."]},
    {"ctx": "", "id": "tooltip.passive.active", "default": "Passive aura is active while this hero stands.", "notes": ["Tooltip detail for active passive aura badge in MissionScreen."]},
    {"ctx": "", "id": "tooltip.passive.ko_disabled", "default": "Disabled while this hero is knocked out.", "notes": ["Tooltip detail when passive aura owner is KO'd."]},
    {"ctx": "", "id": "tooltip.skill.prominent_line", "default": "Prominent Counter: +{bonus}%", "notes": ["Shift-tooltip line for prominent counter bonus."]},
    {"ctx": "", "id": "tooltip.skill.passive_chance_line", "default": "{soldier} ({skill}): +{bonus}% chance", "notes": ["Shift-tooltip line showing named ally passive chance bonus."]},
    {"ctx": "", "id": "tooltip.skill.passive_dr_line", "default": "{soldier} ({skill}): -{dr} fail HP dmg", "notes": ["Shift-tooltip line showing named ally passive fail damage reduction."]},
    {"ctx": "", "id": "tooltip.skill.passive_analyzed_line", "default": "{soldier} ({skill}): +{bonus}% Analyzed", "notes": ["Shift-tooltip line showing named ally passive Analyzed bonus boost."]},
    {"ctx": "", "id": "interceptors.header.pilot_skills", "default": "PILOT SKILLS (Active {active}/{max_active} · Passive {passive}/{max_passive})", "notes": ["Section header for pilot skill slots in InterceptorsScreen."]},
    {"ctx": "", "id": "interceptors.tooltip.pilot_skill_details", "default": "Bonus: +{bonus}% · Cooldown: {cd} · Crash-Land: +{crash}%", "notes": ["Shift-tooltip details for pilot skills."]},
    {"ctx": "", "id": "intercept.ufo_weakpoints", "default": "Weak: {tags}", "notes": ["Header badge listing target UFO prominent weak-point tags."]},
    {"ctx": "", "id": "intercept.button.disengage", "default": "Disengage to Base", "notes": ["Dogfight button to break off after a non-fatal failed pass."]},
    {"ctx": "", "id": "intercept.tooltip.breakdown", "default": "Base {base} + Attr +{attr} + Skill +{skill} + Gear +{gear} + Counter +{prominent} + Wingman +{wingman} - Diff {diff} = {chance}%", "notes": ["Shift-tooltip math breakdown for interception skill buttons."]},
    {"ctx": "", "id": "pedia.cat.skills", "default": "Skills", "notes": ["Encyclopedia category tab for soldier and pilot skills."]},
    {"ctx": "", "id": "pedia.subcat.basic", "default": "Basic Skill", "notes": ["Encyclopedia subcategory badge for basic skills."]},
    {"ctx": "", "id": "pedia.subcat.advanced", "default": "Advanced Skill", "notes": ["Encyclopedia subcategory badge for advanced skills."]},
    {"ctx": "", "id": "pedia.subcat.consumable", "default": "Consumable Skill", "notes": ["Encyclopedia subcategory badge for consumable skills."]},
    {"ctx": "", "id": "pedia.subcat.passive", "default": "Passive Skill", "notes": ["Encyclopedia subcategory badge for passive skills."]},
    {"ctx": "", "id": "soldiers.legend.role_dot", "default": "● {role}", "notes": ["Role color legend dot label in SoldiersScreen skill library."]},
    {"ctx": "", "id": "interceptors.ordnance_charges", "default": "{charges}/{max} ({stock})", "notes": ["Pilot ordnance sortie charges and global stock display."]},
    {"ctx": "", "id": "base.error.fighter_not_found", "default": "Interceptor not found.", "notes": ["Error when attempting to decommission a nonexistent interceptor."]},
    {"ctx": "", "id": "base.error.hangar_full", "default": "Hangar bays full! Scrap an old interceptor or build another Pilot Hangar.", "notes": ["Error when trying to queue a new interceptor with no open hangar bays."]},
    # --- Pass 2 Multi-Base Logistics ---
    {"ctx": "", "id": "base.error.target_base_needs_hangar", "default": "Target base needs a Pilot Hangar first.", "notes": ["Error when transferring/building aircraft or pilots to a base without a Pilot Hangar."]},
    {"ctx": "", "id": "base.error.same_base", "default": "Already stationed at that base.", "notes": ["Error when transferring to current base."]},
    {"ctx": "", "id": "base.error.already_in_transit", "default": "Already in transit between bases.", "notes": ["Error when starting a duplicate transfer."]},
    {"ctx": "", "id": "base.error.quarters_full", "default": "Target base Soldier Quarters are full.", "notes": ["Error when transferring a soldier to a full base."]},
    {"ctx": "", "id": "base.error.craft_busy", "default": "Craft must be Ready at base to transfer.", "notes": ["Error when transferring an in-flight or damaged/destroyed craft."]},
    {"ctx": "", "id": "base.status.in_transit", "default": "In Transit", "notes": ["Compact badge for units/craft transferring between bases."]},
    {"ctx": "", "id": "base.transfer.in_transit_eta", "default": "In Transit — arrives in {hours}h", "notes": ["Transfer ETA readout on unit/fighter dossier."]},
    {"ctx": "", "id": "base.button.transfer", "default": "Transfer", "notes": ["Transfer button on SoldiersScreen / InterceptorsScreen."]},
    {"ctx": "", "id": "base.button.transfer_to", "default": "Send → {base}", "notes": ["Compact transfer button targeting another hangar base."]},
    {"ctx": "", "id": "base.transfer.kind.soldier", "default": "Soldier", "notes": ["Unit kind label in transfer arrival log."]},
    {"ctx": "", "id": "base.transfer.kind.pilot", "default": "Pilot", "notes": ["Unit kind label in transfer arrival log."]},
    {"ctx": "", "id": "base.transfer.kind.fighter", "default": "Interceptor", "notes": ["Unit kind label in transfer arrival log."]},
    {"ctx": "", "id": "base.transfer.kind.transport", "default": "Transport", "notes": ["Unit kind label in transfer arrival log."]},
    {"ctx": "", "id": "mfg.config.target_base", "default": "Deliver to Base:", "notes": ["Destination hangar selector label in NewProductionModal."]},
    {"ctx": "", "id": "geoscape.log.transfer_completed", "default": "[color=#00d4ff]Transfer Arrived:[/color] {kind} stationed at {base}.", "notes": ["Geoscape event log line when a base-to-base transfer completes."]},
    # --- Pass 3 Content Depth, Special Missions & Multi-Slot Saves ---
    {"ctx": "", "id": "mission.objective_locked_relays", "default": "SHIELD LOCKED — Disable {count} Shield Pylon(s) first!", "notes": ["Shown when Mothership Overmind Core is locked behind Shield Pylons."]},
    {"ctx": "", "id": "log.sub_objective_cleared", "default": "[color=#ffd166]Shield Pylon Down![/color] {count} pylon(s) still protecting the Overmind Core.", "notes": ["Mission log line when clearing 1 of 2 Mothership Shield Pylons."]},
    {"ctx": "", "id": "log.objective_unlocked", "default": "[color=#7ae582][b]CORE SHIELD DROPPED![/b][/color] The Overmind Core is now vulnerable!", "notes": ["Mission log line when all Mothership Shield Pylons are cleared."]},
    {"ctx": "", "id": "menu.slot.filled", "default": "Slot {slot}: {diff} · Day {day}", "notes": ["Save slot chip button showing saved campaign difficulty and day."]},
    {"ctx": "", "id": "menu.slot.empty", "default": "Slot {slot}: Empty", "notes": ["Save slot chip button when empty."]},
    {"ctx": "", "id": "interceptors.header.list_cap", "default": "INTERCEPTORS ({count}/{cap})", "notes": ["Right-column header on InterceptorsScreen showing active craft count vs base hangar capacity."]},
    {"ctx": "", "id": "interceptors.hangar_empty", "default": "No interceptors stationed at this base. Build one in Manufacturing or switch bases.", "notes": ["Empty-state card shown in InterceptorsScreen hangar panel when no craft are stationed at the selected base."]},
    {"ctx": "", "id": "interceptors.button.decommission", "default": "Scrap (+{credits} Cr)", "notes": ["Button to decommission the selected interceptor for partial Credit salvage."]},
    {"ctx": "", "id": "interceptors.button.confirm_decommission", "default": "Confirm Scrap?", "notes": ["Second-click confirmation state for the interceptor scrap button."]},
    {"ctx": "", "id": "interceptors.button.clear_wreck", "default": "Clear Wreck", "notes": ["Button to remove a destroyed interceptor wreck from the hangar list."]},
    {"ctx": "", "id": "interceptors.feedback.confirm_decommission", "default": "Click again to scrap {fighter} for +{credits} Credits. Installed pods return to Storage and your pilot stays on roster.", "notes": ["Confirmation prompt shown in status bar after first click on Scrap button."]},
    {"ctx": "", "id": "interceptors.feedback.decommissioned", "default": "Scrapped {fighter} (+{credits} Credits). Pods returned to Storage: {pods}.", "notes": ["Status feedback after scrapping an interceptor."]},
    {"ctx": "", "id": "interceptors.feedback.wreck_cleared", "default": "Cleared wreck of {fighter} from hangar.", "notes": ["Status feedback after removing a destroyed interceptor wreck."]},
    {"ctx": "", "id": "interceptors.tooltip.decommission_summary", "default": "Retire this interceptor and salvage +{credits} Credits.", "notes": ["Base tooltip summary on the Scrap button."]},
    {"ctx": "", "id": "interceptors.tooltip.clear_wreck_summary", "default": "Remove this destroyed wreck from the hangar bay (0 Credits).", "notes": ["Base tooltip summary on the Clear Wreck button."]},
    {"ctx": "", "id": "interceptors.tooltip.decommission_details", "default": "Hangar bays: {count}/{cap}\nSalvage refund: +{credits} Credits\nInstalled pods returned to Storage: {pods}\nAssigned pilot stays on your roster (unassigned).", "notes": ["Shift-expanded tooltip details on the Scrap / Clear Wreck button."]},
    {"ctx": "", "id": "interceptors.tooltip.pilot_assigned", "default": "Assigned to: {fighter}", "notes": ["Tooltip line on pilot tray tile showing which interceptor the pilot is currently assigned to."]},
    {"ctx": "", "id": "mfg.config.hangar_bays", "default": "Hangar bays (incl. queued): {used}/{cap}", "notes": ["Manufacturing modal configurator readout showing occupied + queued interceptor bays vs total hangar capacity."]},
]


@dataclass
class CatalogEntry:
    msgctxt: str
    msgid: str
    msgid_plural: str = ""
    default_singular: str = ""
    default_plural: str = ""
    extracted_comments: list[str] = field(default_factory=list)
    references: list[str] = field(default_factory=list)

    @property
    def key(self) -> tuple[str, str]:
        return (self.msgctxt, self.msgid)


def po_escape(text: str) -> str:
    return (
        text.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\t", "\\t")
        .replace("\r", "")
        .replace("\n", "\\n")
    )


def po_unescape(text: str) -> str:
    s = text.strip()
    if len(s) >= 2 and s[0] == '"' and s[-1] == '"':
        s = s[1:-1]
    out: list[str] = []
    i = 0
    while i < len(s):
        ch = s[i]
        if ch == "\\" and i + 1 < len(s):
            nxt = s[i + 1]
            if nxt == "n":
                out.append("\n")
            elif nxt == "t":
                out.append("\t")
            elif nxt == '"':
                out.append('"')
            elif nxt == "\\":
                out.append("\\")
            else:
                out.append(nxt)
            i += 2
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def parse_po_file(path: Path) -> tuple[dict[str, str], dict[tuple[str, str], dict[str, Any]]]:
    """Parse an existing .po file into (header_dict, entries_by_key)."""
    if not path.exists():
        return {}, {}

    entries: dict[tuple[str, str], dict[str, Any]] = {}
    headers: dict[str, str] = {}

    cur_ctx = ""
    cur_id = ""
    cur_id_plural = ""
    cur_str = ""
    cur_plurals: dict[int, str] = {}
    cur_flags: list[str] = []
    has_entry = False
    active = ""
    active_pidx = -1

    def commit() -> None:
        nonlocal cur_ctx, cur_id, cur_id_plural, cur_str, cur_plurals, cur_flags, has_entry, active, active_pidx
        if not has_entry:
            return
        if cur_id == "" and cur_ctx == "":
            for hline in cur_str.splitlines():
                if ":" in hline:
                    k, v = hline.split(":", 1)
                    headers[k.strip()] = v.strip()
        else:
            entries[(cur_ctx, cur_id)] = {
                "msgctxt": cur_ctx,
                "msgid": cur_id,
                "msgid_plural": cur_id_plural,
                "msgstr": cur_str,
                "plurals": dict(cur_plurals),
                "flags": list(cur_flags),
            }
        cur_ctx = ""
        cur_id = ""
        cur_id_plural = ""
        cur_str = ""
        cur_plurals = {}
        cur_flags = []
        has_entry = False
        active = ""
        active_pidx = -1

    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line:
            commit()
            continue
        if line.startswith("#,"):
            cur_flags.extend([f.strip() for f in line[2:].split(",") if f.strip()])
            continue
        if line.startswith("#"):
            continue
        if line.startswith("msgctxt "):
            if has_entry and cur_id:
                commit()
            cur_ctx = po_unescape(line[8:])
            has_entry = True
            active = "msgctxt"
        elif line.startswith("msgid_plural "):
            cur_id_plural = po_unescape(line[13:])
            has_entry = True
            active = "msgid_plural"
        elif line.startswith("msgid "):
            cur_id = po_unescape(line[6:])
            has_entry = True
            active = "msgid"
        elif line.startswith("msgstr["):
            end_b = line.find("]")
            if end_b > 7:
                active_pidx = int(line[7:end_b])
                cur_plurals[active_pidx] = po_unescape(line[end_b + 1:])
                has_entry = True
                active = "msgstr_plural"
        elif line.startswith("msgstr "):
            cur_str = po_unescape(line[7:])
            has_entry = True
            active = "msgstr"
        elif line.startswith('"'):
            frag = po_unescape(line)
            if active == "msgctxt":
                cur_ctx += frag
            elif active == "msgid":
                cur_id += frag
            elif active == "msgid_plural":
                cur_id_plural += frag
            elif active == "msgstr":
                cur_str += frag
            elif active == "msgstr_plural" and active_pidx >= 0:
                cur_plurals[active_pidx] = cur_plurals.get(active_pidx, "") + frag

    commit()
    return headers, entries


def scan_gdscript_references() -> dict[str, list[str]]:
    """Find file:line references for every string key appearing in scripts/**/*.gd."""
    refs: dict[str, list[str]] = {}
    key_literal_re = re.compile(r'"([a-z][a-z0-9_]*(?:\.[a-z0-9_]+)+)"')
    for gd_file in sorted(SCRIPTS_DIR.rglob("*.gd")):
        rel = gd_file.relative_to(ROOT_DIR).as_posix()
        for lineno, line in enumerate(gd_file.read_text(encoding="utf-8").splitlines(), start=1):
            for match in key_literal_re.finditer(line):
                key = match.group(1)
                refs.setdefault(key, []).append(f"{rel}:{lineno}")
    return refs


def collect_entries() -> list[CatalogEntry]:
    entries: list[CatalogEntry] = []
    seen: set[tuple[str, str]] = set()
    gd_refs = scan_gdscript_references()

    def add_entry(e: CatalogEntry) -> None:
        if e.key not in seen:
            seen.add(e.key)
            entries.append(e)

    # 1. UI & gameplay strings from UI_CATALOG_SPEC
    for spec in UI_CATALOG_SPEC:
        ctx = spec.get("ctx", "")
        msgid = spec["id"]
        plural_id = spec.get("plural_id", "")
        default_s = spec["default"]
        default_p = spec.get("default_plural", "")
        notes = list(spec.get("notes", []))
        placeholders = sorted(set(PLACEHOLDER_RE.findall(default_s + " " + default_p)))
        if placeholders:
            notes.append(f"Named placeholders: {', '.join('{' + p + '}' for p in placeholders)}")
        refs = gd_refs.get(msgid, [])

        add_entry(CatalogEntry(
            msgctxt=ctx,
            msgid=msgid,
            msgid_plural=plural_id,
            default_singular=default_s,
            default_plural=default_p,
            extracted_comments=notes,
            references=refs,
        ))

        if spec.get("gendered", False):
            for gcode, glabel in (
                ("m", "Masculine animate (e.g., Rex, Pip) — required in Czech"),
                ("f", "Feminine (e.g., Nova) — required in Czech"),
                ("n", "Neuter / robot unit — optional fallback"),
            ):
                gctx = f"{ctx}|gender:{gcode}" if ctx else f"gender:{gcode}"
                gnotes = notes + [f"Grammatical gender variant ({gcode}): {glabel}. English/default may fall back to base context."]
                add_entry(CatalogEntry(
                    msgctxt=gctx,
                    msgid=msgid,
                    msgid_plural=plural_id,
                    default_singular=default_s,
                    default_plural=default_p,
                    extracted_comments=gnotes,
                    references=refs,
                ))

    # 2. Data strings from data/skills.json
    skills_doc = json.loads((DATA_DIR / "skills.json").read_text(encoding="utf-8"))
    for role in skills_doc.get("roles", []):
        rid = role["id"]
        attrs = ", ".join(role.get("core_attributes", []))
        add_entry(CatalogEntry(
            msgctxt="", msgid=f"data.role.{rid}.name", default_singular=role["name"],
            extracted_comments=[f"Squad Role name (core attributes: {attrs}). Keep short for squad card badge."],
            references=["data/skills.json"],
        ))
        add_entry(CatalogEntry(
            msgctxt="", msgid=f"data.role.{rid}.description", default_singular=role["description"],
            extracted_comments=[f"Squad Role description for '{rid}' (attributes: {attrs}). Kid-friendly sci-fi tone."],
            references=["data/skills.json"],
        ))

    for skill in skills_doc.get("skills", []):
        sid = skill["id"]
        tier = skill.get("tier", "basic")
        roles_str = ", ".join(skill.get("suggested_roles", []))
        attr_str = skill.get("primary_attribute", "")
        if skill.get("secondary_attribute"):
            attr_str += f" + {skill['secondary_attribute']} ({skill.get('scaling_mode', '')})"
        cons = skill.get("consumable")
        cons_note = f"Consumable: {cons['consumable_id']} (max {cons['max_charges_per_mission']} charges)" if cons else "No consumable (unlimited)"
        add_entry(CatalogEntry(
            msgctxt="", msgid=f"data.skill.{sid}.name", default_singular=skill["name"],
            extracted_comments=[f"Soldier Skill name ({tier}; roles: {roles_str}; attr: {attr_str}; {cons_note}). Keep crisp for skill button."],
            references=["data/skills.json"],
        ))
        add_entry(CatalogEntry(
            msgctxt="", msgid=f"data.skill.{sid}.description", default_singular=skill["description"],
            extracted_comments=[f"Soldier Skill description for '{sid}' ({tier}, {attr_str}). Challenge-only action skill."],
            references=["data/skills.json"],
        ))

    # 3. Data strings from data/challenges.json
    challenges_doc = json.loads((DATA_DIR / "challenges.json").read_text(encoding="utf-8"))
    for ch in challenges_doc.get("challenges", []):
        cid = ch["id"]
        ttype = ch.get("tile_type", "")
        tier = ch.get("tier", 1)
        dmg = ch.get("fail_hp_damage", 2)
        missions = ", ".join(ch.get("mission_types", []))
        add_entry(CatalogEntry(
            msgctxt="", msgid=f"data.challenge.{cid}.name", default_singular=ch["name"],
            extracted_comments=[f"Mission Challenge title (tile: {ttype}, tier {tier}, fail -{dmg} HP, missions: {missions})."],
            references=["data/challenges.json"],
        ))
        add_entry(CatalogEntry(
            msgctxt="", msgid=f"data.challenge.{cid}.description", default_singular=ch["description"],
            extracted_comments=[f"Mission Challenge flavor text for '{cid}' ({ttype}, tier {tier}). Playful Saturday-morning sci-fi tone."],
            references=["data/challenges.json"],
        ))
        for app in ch.get("approaches", []):
            aid = app["id"]
            acc = ", ".join(app.get("accepted_attributes", []))
            tags = ", ".join(app.get("great_match_tags", []))
            vp = app.get("victory_path_impact", {})
            add_entry(CatalogEntry(
                msgctxt="", msgid=f"data.approach.{cid}.{aid}.label", default_singular=app["label"],
                extracted_comments=[
                    f"Challenge approach button subtitle for '{cid}' (attrs: {acc}; great match tags: {tags}; "
                    f"exhaustion={vp.get('alien_exhaustion', 0)}, trust={vp.get('diplomatic_trust', 0)}). Keep concise (~30 chars)."
                ],
                references=["data/challenges.json"],
            ))

    # 4. Data strings from data/tech_tree.json
    tech_doc = json.loads((DATA_DIR / "tech_tree.json").read_text(encoding="utf-8"))
    for item in tech_doc.get("alien_tech_items", []):
        iid = item["id"]
        dup_val = item.get("duplicate_credit_value", 0)
        add_entry(CatalogEntry(
            msgctxt="", msgid=f"data.alien_tech.{iid}.name", default_singular=item["name"],
            extracted_comments=[f"Binary Alien Tech loot item name (duplicate auto-sells for {dup_val} Credits)."],
            references=["data/tech_tree.json"],
        ))
        add_entry(CatalogEntry(
            msgctxt="", msgid=f"data.alien_tech.{iid}.description", default_singular=item["description"],
            extracted_comments=[f"Binary Alien Tech loot description for '{iid}'."],
            references=["data/tech_tree.json"],
        ))

    for manuf in tech_doc.get("manufacturables", []):
        mid = manuf["id"]
        cat = manuf.get("category", "")
        add_entry(CatalogEntry(
            msgctxt="", msgid=f"data.manufacturable.{mid}.name", default_singular=manuf["name"],
            extracted_comments=[f"Manufacturable gear/consumable name (category: {cat})."],
            references=["data/tech_tree.json"],
        ))
        add_entry(CatalogEntry(
            msgctxt="", msgid=f"data.manufacturable.{mid}.description", default_singular=manuf["description"],
            extracted_comments=[f"Manufacturable description for '{mid}' (category: {cat})."],
            references=["data/tech_tree.json"],
        ))

    for tech in tech_doc.get("technologies", []):
        tid = tech["id"]
        branch = tech.get("branch", "")
        comp = tech.get("complexity", 50)
        add_entry(CatalogEntry(
            msgctxt="", msgid=f"data.technology.{tid}.name", default_singular=tech["name"],
            extracted_comments=[f"Research Technology name (branch: {branch}, complexity: {comp})."],
            references=["data/tech_tree.json"],
        ))
        add_entry(CatalogEntry(
            msgctxt="", msgid=f"data.technology.{tid}.description", default_singular=tech["description"],
            extracted_comments=[f"Research Technology description for '{tid}' (branch: {branch})."],
            references=["data/tech_tree.json"],
        ))

    # 5. Data strings from data/interceptors.json (GDD v1.3)
    ic_path = DATA_DIR / "interceptors.json"
    if ic_path.exists():
        ic_doc = json.loads(ic_path.read_text(encoding="utf-8"))
        for hull in ic_doc.get("interceptor_hulls", []):
            hid = hull["id"]
            add_entry(CatalogEntry(
                msgctxt="", msgid=f"data.interceptor_hull.{hid}.name", default_singular=hull["name"],
                extracted_comments=[f"Earth Interceptor hull class name (HP {hull['max_hp']}, {hull['upgrade_slots']} pod slots)."],
                references=["data/interceptors.json"],
            ))
            add_entry(CatalogEntry(
                msgctxt="", msgid=f"data.interceptor_hull.{hid}.description", default_singular=hull["description"],
                extracted_comments=[f"Earth Interceptor hull class description for '{hid}'."],
                references=["data/interceptors.json"],
            ))
        for uc in ic_doc.get("ufo_classes", []):
            uid = uc["id"]
            add_entry(CatalogEntry(
                msgctxt="", msgid=f"data.ufo_class.{uid}.name", default_singular=uc["name"],
                extracted_comments=[f"Alien UFO class name (diff {uc['interception_difficulty']}, {uc['grid_size']}x{uc['grid_size']} grid)."],
                references=["data/interceptors.json"],
            ))
            add_entry(CatalogEntry(
                msgctxt="", msgid=f"data.ufo_class.{uid}.description", default_singular=uc["description"],
                extracted_comments=[f"Alien UFO class description for '{uid}'."],
                references=["data/interceptors.json"],
            ))
        for psk in ic_doc.get("pilot_skills", []):
            psid = psk["id"]
            ptier = psk.get("skill_tier", "basic")
            add_entry(CatalogEntry(
                msgctxt="", msgid=f"data.pilot_skill.{psid}.name", default_singular=psk["name"],
                extracted_comments=[f"Pilot interception skill name ({ptier}, attr: {psk.get('attribute', '')})."],
                references=["data/interceptors.json"],
            ))
            add_entry(CatalogEntry(
                msgctxt="", msgid=f"data.pilot_skill.{psid}.description", default_singular=psk["description"],
                extracted_comments=[f"Pilot interception skill description for '{psid}' ({ptier})."],
                references=["data/interceptors.json"],
            ))

    return entries


def format_header(locale_code: str, is_pot: bool = False) -> str:
    if is_pot:
        lang_line = '"Language: \\n"'
        plural_line = '"Plural-Forms: nplurals=2; plural=(n != 1);\\n"'
        extra = ""
    elif locale_code == "cs":
        lang_line = '"Language: cs\\n"'
        plural_line = '"Plural-Forms: nplurals=3; plural=(n==1) ? 0 : (n>=2 && n<=4) ? 1 : 2;\\n"'
        extra = '"X-StarSquad-Locale: cs\\n"\n'
    elif locale_code == "en":
        lang_line = '"Language: en\\n"'
        plural_line = '"Plural-Forms: nplurals=2; plural=(n != 1);\\n"'
        extra = '"X-StarSquad-Locale: en\\n"\n'
    else:
        # Use valid ISO language tag in header so Godot's PO importer never logs an invalid locale error,
        # while Loc loads default.po cleanly as the isolated "default" WIP catalog.
        lang_line = '"Language: en_US\\n"'
        plural_line = '"Plural-Forms: nplurals=2; plural=(n != 1);\\n"'
        extra = '"X-StarSquad-Locale: default\\n"\n'

    return (
        'msgid ""\n'
        'msgstr ""\n'
        '"Project-Id-Version: Project Star Squad 1.1\\n"\n'
        '"MIME-Version: 1.0\\n"\n'
        '"Content-Type: text/plain; charset=UTF-8\\n"\n'
        '"Content-Transfer-Encoding: 8bit\\n"\n'
        f"{lang_line}\n"
        f"{extra}"
        f"{plural_line}\n"
    )


def is_gender_context(ctx: str) -> bool:
    return ctx.startswith("gender:") or "|gender:" in ctx


def write_pot(path: Path, entries: list[CatalogEntry]) -> None:
    blocks = [format_header("", is_pot=True)]
    for e in entries:
        lines: list[str] = []
        for note in e.extracted_comments:
            lines.append(f"#. {note}")
        if e.references:
            lines.append(f"#: {' '.join(e.references[:4])}")
        if e.msgctxt:
            lines.append(f'msgctxt "{po_escape(e.msgctxt)}"')
        lines.append(f'msgid "{po_escape(e.msgid)}"')
        if e.msgid_plural:
            lines.append(f'msgid_plural "{po_escape(e.msgid_plural)}"')
            lines.append('msgstr[0] ""')
            lines.append('msgstr[1] ""')
        else:
            lines.append('msgstr ""')
        blocks.append("\n".join(lines))
    path.write_text("\n\n".join(blocks) + "\n", encoding="utf-8")


def write_po(path: Path, locale_code: str, entries: list[CatalogEntry], existing: dict[tuple[str, str], dict[str, Any]]) -> tuple[int, int]:
    nplurals = 3 if locale_code == "cs" else 2
    blocks = [format_header(locale_code, is_pot=False)]
    written = 0
    untranslated = 0

    for e in entries:
        # English & default don't require separate Czech gender:* variants (Loc falls back cleanly to base context)
        if locale_code in ("default", "en") and is_gender_context(e.msgctxt):
            continue

        lines: list[str] = []
        for note in e.extracted_comments:
            lines.append(f"#. {note}")
        if e.references:
            lines.append(f"#: {' '.join(e.references[:4])}")

        prev = existing.get(e.key)
        if prev and prev.get("flags"):
            lines.append(f"#, {', '.join(prev['flags'])}")
        if e.msgctxt:
            lines.append(f'msgctxt "{po_escape(e.msgctxt)}"')
        lines.append(f'msgid "{po_escape(e.msgid)}"')

        if e.msgid_plural:
            lines.append(f'msgid_plural "{po_escape(e.msgid_plural)}"')
            for idx in range(nplurals):
                if locale_code == "default":
                    val = e.default_singular if idx == 0 else e.default_plural
                else:
                    val = str(prev.get("plurals", {}).get(idx, "")) if prev else ""
                if not val:
                    untranslated += 1
                lines.append(f'msgstr[{idx}] "{po_escape(val)}"')
        else:
            if locale_code == "default":
                val = e.default_singular
            else:
                val = str(prev.get("msgstr", "")) if prev else ""
            if not val:
                untranslated += 1
            lines.append(f'msgstr "{po_escape(val)}"')

        blocks.append("\n".join(lines))
        written += 1

    path.write_text("\n\n".join(blocks) + "\n", encoding="utf-8")
    return written, untranslated


def main() -> int:
    LOC_DIR.mkdir(parents=True, exist_ok=True)
    entries = collect_entries()

    pot_path = LOC_DIR / "messages.pot"
    write_pot(pot_path, entries)

    _, existing_default = parse_po_file(LOC_DIR / "default.po")
    _, existing_en = parse_po_file(LOC_DIR / "en.po")
    _, existing_cs = parse_po_file(LOC_DIR / "cs.po")

    w_def, u_def = write_po(LOC_DIR / "default.po", "default", entries, existing_default)
    w_en, u_en = write_po(LOC_DIR / "en.po", "en", entries, existing_en)
    w_cs, u_cs = write_po(LOC_DIR / "cs.po", "cs", entries, existing_cs)

    print("=== Project Star Squad String Extraction ===")
    print(f"Template   : {pot_path.relative_to(ROOT_DIR)} ({len(entries)} entries)")
    print(f"default.po : {w_def} entries (untranslated: {u_def})")
    print(f"en.po      : {w_en} entries (untranslated: {u_en})")
    print(f"cs.po      : {w_cs} entries (untranslated: {u_cs})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
