#!/usr/bin/env python3
"""
Lightweight CI validation script for Project Star Squad JSON data files.
Validates JSON Schema (Draft 2020-12), cross-file referential integrity,
tech tree DAG acyclicity, and GDD v1.1 design invariants.

Usage:
    python tools/validate_data.py
    python tools/validate_data.py --data-dir data --strict
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

try:
    from jsonschema import Draft202012Validator
    HAS_JSONSCHEMA = True
except ImportError:
    HAS_JSONSCHEMA = False


REQUIRED_DATA_FILES = {
    "skills": ("skills.json", "schemas/skills.schema.json"),
    "challenges": ("challenges.json", "schemas/challenges.schema.json"),
    "tech_tree": ("tech_tree.json", "schemas/tech_tree.schema.json"),
    "interceptors": ("interceptors.json", "schemas/interceptors.schema.json"),
    "balance": ("balance.json", "schemas/balance.schema.json"),
}

REQUIRED_TILE_TYPES = {
    "open_terrain",
    "alien_guard",
    "alien_tech",
    "contact_zone",
    "loot_cache",
    "objective",
}

FORBIDDEN_NON_CHALLENGE_KEYWORDS = ("heal", "medkit", "med_spray", "regen", "revive", "restore_hp")
TERRAN_MATERIALS = {"steelite", "titan_alloy", "volt_cells"}
ALIEN_MATERIALS = {"xeno_shell", "star_crystal", "plasma_core"}


def load_json(path: Path, errors: list[str]) -> dict[str, Any] | None:
    if not path.exists():
        errors.append(f"Missing required file: {path}")
        return None
    try:
        with path.open("r", encoding="utf-8") as fh:
            data = json.load(fh)
    except json.JSONDecodeError as exc:
        errors.append(f"Invalid JSON in {path}: line {exc.lineno}, col {exc.colno}: {exc.msg}")
        return None
    if not isinstance(data, dict):
        errors.append(f"Root of {path} must be a JSON object.")
        return None
    return data


def validate_schema(name: str, instance: dict[str, Any], schema: dict[str, Any], errors: list[str]) -> None:
    if not HAS_JSONSCHEMA:
        errors.append(
            "Python package 'jsonschema' is not installed. Run `pip install jsonschema` before running CI."
        )
        return
    validator = Draft202012Validator(schema)
    schema_errors = sorted(validator.iter_errors(instance), key=lambda e: list(e.path))
    for err in schema_errors:
        loc = ".".join(str(p) for p in err.path) or "<root>"
        errors.append(f"[Schema:{name}] at '{loc}': {err.message}")


def check_unique_ids(items: list[dict[str, Any]], label: str, errors: list[str]) -> set[str]:
    seen: set[str] = set()
    for item in items:
        item_id = item.get("id")
        if not item_id:
            errors.append(f"[Integrity:{label}] Item missing 'id'.")
            continue
        if item_id in seen:
            errors.append(f"[Integrity:{label}] Duplicate id '{item_id}'.")
        seen.add(item_id)
    return seen


def validate_cross_references(
    skills_doc: dict[str, Any],
    challenges_doc: dict[str, Any],
    tech_doc: dict[str, Any],
    errors: list[str],
    warnings: list[str],
) -> None:
    roles = skills_doc.get("roles", [])
    skills = skills_doc.get("skills", [])
    challenges = challenges_doc.get("challenges", [])
    alien_tech_items = tech_doc.get("alien_tech_items", [])
    manufacturables = tech_doc.get("manufacturables", [])
    technologies = tech_doc.get("technologies", [])

    # 1. Unique IDs
    check_unique_ids(roles, "roles", errors)
    skill_ids = check_unique_ids(skills, "skills", errors)
    check_unique_ids(challenges, "challenges", errors)
    alien_tech_ids = check_unique_ids(alien_tech_items, "alien_tech_items", errors)
    manuf_by_id = {m["id"]: m for m in manufacturables if "id" in m}
    manuf_ids = check_unique_ids(manufacturables, "manufacturables", errors)
    tech_ids = check_unique_ids(technologies, "technologies", errors)

    # 2. Tech unlocks & prerequisites
    unlocked_manufs: set[str] = set()
    unlocked_special_missions: set[str] = set()
    tech_graph: dict[str, list[str]] = {}

    for tech in technologies:
        tid = tech["id"]
        prereq_techs = tech.get("prerequisite_techs", [])
        tech_graph[tid] = prereq_techs
        for pt in prereq_techs:
            if pt not in tech_ids:
                errors.append(f"[TechTree] '{tid}' references unknown prerequisite_tech '{pt}'.")
        for pat in tech.get("prerequisite_alien_tech", []):
            if pat not in alien_tech_ids:
                errors.append(f"[TechTree] '{tid}' references unknown prerequisite_alien_tech '{pat}'.")

        unlocks = tech.get("unlocks", {})
        for mid in unlocks.get("manufacturables", []):
            if mid not in manuf_ids:
                errors.append(f"[TechTree] '{tid}' unlocks unknown manufacturable '{mid}'.")
            else:
                unlocked_manufs.add(mid)
        unlocked_special_missions.update(unlocks.get("special_missions", []))

    # 3. Detect cycles in tech_tree DAG
    visit_state: dict[str, int] = {}

    def dfs_cycle(node: str, stack: list[str]) -> None:
        state = visit_state.get(node, 0)
        if state == 1:
            cycle_path = " -> ".join(stack[stack.index(node):])
            errors.append(f"[TechTree] Cyclic dependency detected: {cycle_path}")
            return
        if state == 2:
            return
        visit_state[node] = 1
        for dep in tech_graph.get(node, []):
            if dep in tech_graph:
                dfs_cycle(dep, stack + [dep])
        visit_state[node] = 2

    for tid in tech_graph:
        if visit_state.get(tid, 0) == 0:
            dfs_cycle(tid, [tid])

    # 4. Consumable parity between skills.json and tech_tree.json & v1.4 tier rules
    all_skill_tags: set[str] = set()
    all_counter_tags: set[str] = set()
    soldier_role_tiers: dict[tuple[str, str], list[int]] = {}
    for skill in skills:
        sid = skill["id"]
        tags = skill.get("action_tags", [])
        all_skill_tags.update(tags)
        all_counter_tags.update(skill.get("counter_tags", []))

        stier = str(skill.get("skill_tier", "basic"))
        role_aff = str(skill.get("role_affinity", "assault"))
        cd = int(skill.get("cooldown", 0))
        if stier in ("basic", "consumable", "passive") and cd != 0:
            errors.append(f"[Skills:v1.4] '{sid}' ({stier}) must have cooldown == 0, got {cd}.")
        if stier == "advanced" and cd < 1:
            errors.append(f"[Skills:v1.4] '{sid}' (advanced) must have cooldown >= 1, got {cd}.")
        if stier == "passive" and not isinstance(skill.get("passive_effect"), dict):
            errors.append(f"[Skills:v1.4] Passive skill '{sid}' missing passive_effect dict.")
        if stier != "passive" and "passive_effect" in skill:
            errors.append(f"[Skills:v1.4] Active skill '{sid}' ({stier}) cannot define passive_effect.")
        if stier == "consumable" and skill.get("consumable") is None:
            errors.append(f"[Skills:v1.4] Consumable skill '{sid}' must define consumable spec.")
        if stier != "consumable" and skill.get("consumable") is not None:
            errors.append(f"[Skills:v1.4] Non-consumable skill '{sid}' ({stier}) cannot define consumable spec.")
        if stier != "passive" and not tags:
            errors.append(f"[Skills:v1.4] Active skill '{sid}' must define at least 1 action_tag.")
        soldier_role_tiers.setdefault((role_aff, stier), []).append(int(skill.get("skill_bonus", 0)))

        # GDD v1.4 invariant: in-mission HP healing skills remain strictly forbidden
        lower_blob = f"{sid} {' '.join(tags)} {skill.get('description', '')}".lower()
        for banned in FORBIDDEN_NON_CHALLENGE_KEYWORDS:
            if banned in lower_blob:
                errors.append(
                    f"[GDD Invariant] Skill '{sid}' looks like a prohibited HP healing skill ('{banned}')."
                )

        # Scaling mode consistency
        if skill.get("scaling_mode") != "primary_only" and skill.get("secondary_attribute") is None:
            errors.append(
                f"[Skills] '{sid}' uses scaling_mode='{skill.get('scaling_mode')}' but secondary_attribute is null."
            )

        consumable = skill.get("consumable")
        if consumable is not None:
            cid = consumable["consumable_id"]
            if cid not in manuf_by_id:
                errors.append(f"[Skills] '{sid}' references unknown consumable '{cid}'.")
            else:
                if manuf_by_id[cid].get("category") != "consumable":
                    errors.append(
                        f"[Skills] '{sid}' consumable '{cid}' is not category='consumable' in tech_tree.json."
                    )
                if cid not in unlocked_manufs and not bool(manuf_by_id[cid].get("starter_unlocked", False)):
                    errors.append(
                        f"[Skills] Consumable '{cid}' (for skill '{sid}') is never unlocked by any technology."
                    )

    # Strict v1.4 power hierarchy per role: min(consumable) > max(advanced) > max(basic)
    for role_id in ("assault", "sniper", "tech", "envoy"):
        basics = soldier_role_tiers.get((role_id, "basic"), [])
        advs = soldier_role_tiers.get((role_id, "advanced"), [])
        cons = soldier_role_tiers.get((role_id, "consumable"), [])
        if basics and advs and min(advs) <= max(basics):
            errors.append(f"[Skills:v1.4] Role '{role_id}' hierarchy violation: min(advanced)={min(advs)} <= max(basic)={max(basics)}.")
        if advs and cons and min(cons) <= max(advs):
            errors.append(f"[Skills:v1.4] Role '{role_id}' hierarchy violation: min(consumable)={min(cons)} <= max(advanced)={max(advs)}.")

    # Verify manufacturable links, material rules, & weapon/armor tags
    for mid, manuf in manuf_by_id.items():
        is_starter = bool(manuf.get("starter_unlocked", False))
        if mid not in unlocked_manufs and not is_starter:
            warnings.append(f"[TechTree] Manufacturable '{mid}' is not unlocked by any technology.")
        cat = manuf.get("category")
        stats = manuf.get("stats", {})
        if cat == "material":
            yields_res = str(stats.get("yields_resource", ""))
            if yields_res in ALIEN_MATERIALS:
                errors.append(
                    f"[TechTree] Material synthesis '{mid}' cannot yield alien material '{yields_res}'."
                )
            elif yields_res not in TERRAN_MATERIALS:
                errors.append(
                    f"[TechTree] Material synthesis '{mid}' must set stats.yields_resource to a Terran material ({sorted(TERRAN_MATERIALS)}), got '{yields_res}'."
                )
            cost = manuf.get("cost", {})
            if int(cost.get("credits", 0)) <= 0:
                errors.append(f"[TechTree] Material synthesis '{mid}' must cost credits > 0.")
            if yields_res and int(cost.get(yields_res, 0)) > 0:
                errors.append(
                    f"[TechTree] Material synthesis '{mid}' cannot require the same resource '{yields_res}' it produces."
                )
        if cat == "consumable":
            linked = stats.get("linked_skill_id")
            if linked and linked not in skill_ids:
                errors.append(f"[TechTree] Consumable '{mid}' links to unknown skill '{linked}'.")
        if cat in ("weapon", "armor"):
            for tag in stats.get("applies_to_tags", []):
                if tag not in all_skill_tags:
                    errors.append(f"[TechTree] {cat.capitalize()} '{mid}' references unknown/unused tag '{tag}'.")

    # 5. Challenge drops, tags, and tile coverage
    droppable_alien_tech: set[str] = set()
    tile_type_counts: dict[str, int] = {t: 0 for t in REQUIRED_TILE_TYPES}
    objective_missions_covered: set[str] = set()

    for ch in challenges:
        cid = ch["id"]
        ttype = ch["tile_type"]
        if ttype in tile_type_counts:
            tile_type_counts[ttype] += 1
        if ttype == "objective":
            objective_missions_covered.update(ch.get("mission_types", []))

        rewards = ch.get("rewards", {})
        drop_pool = rewards.get("alien_tech_drop_pool", [])
        drop_chance = float(rewards.get("alien_tech_drop_chance", 0.0))
        if drop_pool and drop_chance <= 0.0:
            warnings.append(f"[Challenges] '{cid}' has alien_tech_drop_pool items but alien_tech_drop_chance is 0.")
        if not drop_pool and drop_chance > 0.0:
            errors.append(f"[Challenges] '{cid}' has alien_tech_drop_chance > 0 but empty alien_tech_drop_pool.")

        for drop_id in drop_pool:
            if drop_id not in alien_tech_ids:
                errors.append(f"[Challenges] '{cid}' drops unknown alien_tech '{drop_id}'.")
            else:
                droppable_alien_tech.add(drop_id)

        for app in ch.get("approaches", []):
            for tag in app.get("great_match_tags", []):
                if tag not in all_skill_tags:
                    errors.append(
                        f"[Challenges] '{cid}' approach '{app['id']}' uses great_match_tag '{tag}' not present on any skill."
                    )
        for ptag in ch.get("prominent_tags", []):
            if ptag not in all_counter_tags:
                errors.append(
                    f"[Challenges:v1.4] '{cid}' uses prominent_tag '{ptag}' not present on any soldier skill counter_tags."
                )

    # Ensure every alien tech item is obtainable somewhere
    unobtainable = sorted(alien_tech_ids - droppable_alien_tech)
    if unobtainable:
        errors.append(f"[Loot] Alien tech items never dropped in any challenge: {unobtainable}")

    # Ensure every tile type has content
    for ttype, count in sorted(tile_type_counts.items()):
        if count == 0:
            errors.append(f"[Coverage] Tile type '{ttype}' has 0 challenges.")
        elif count < 2:
            warnings.append(f"[Coverage] Tile type '{ttype}' has only {count} challenge (recommend >= 2).")

    # Ensure all 3 victory-path special missions have both a tech unlock and an objective challenge
    for mission in ("mothership_finale", "peace_summit", "alien_outpost"):
        if mission not in unlocked_special_missions:
            errors.append(f"[VictoryPaths] Special mission '{mission}' is not unlocked by any technology.")
        if mission not in objective_missions_covered:
            errors.append(f"[VictoryPaths] Special mission '{mission}' has no objective tile challenge.")


def validate_interceptors_and_balance(
    tech_doc: dict[str, Any],
    interceptors_doc: dict[str, Any],
    balance_doc: dict[str, Any],
    errors: list[str],
    warnings: list[str],
) -> None:
    hulls = interceptors_doc.get("interceptor_hulls", [])
    ufos = interceptors_doc.get("ufo_classes", [])
    pilot_skills = interceptors_doc.get("pilot_skills", [])
    hull_ids = check_unique_ids(hulls, "interceptor_hulls", errors)
    check_unique_ids(ufos, "ufo_classes", errors)
    pskill_ids = check_unique_ids(pilot_skills, "pilot_skills", errors)

    manuf_by_id = {m["id"]: m for m in tech_doc.get("manufacturables", []) if "id" in m}
    unlocked_manufs = set()
    for t in tech_doc.get("technologies", []):
        unlocked_manufs.update((t.get("unlocks") or {}).get("manufacturables", []))

    all_pilot_counter_tags: set[str] = set()
    ps_tiers: dict[str, list[int]] = {}
    for ps in pilot_skills:
        psid = ps["id"]
        ptier = str(ps.get("skill_tier", "basic"))
        cd = int(ps.get("cooldown", 0))
        all_pilot_counter_tags.update(ps.get("counter_tags", []))
        if ptier in ("basic", "consumable", "passive") and cd != 0:
            errors.append(f"[PilotSkills:v1.4] '{psid}' ({ptier}) must have cooldown == 0, got {cd}.")
        if ptier == "advanced" and cd < 1:
            errors.append(f"[PilotSkills:v1.4] '{psid}' (advanced) must have cooldown >= 1, got {cd}.")
        if ptier == "consumable":
            cons = ps.get("consumable")
            if not isinstance(cons, dict):
                errors.append(f"[PilotSkills:v1.4] Consumable pilot skill '{psid}' missing consumable spec.")
            else:
                cid = str(cons.get("consumable_id", ""))
                if cid not in manuf_by_id:
                    errors.append(f"[PilotSkills:v1.4] '{psid}' references unknown ordnance '{cid}'.")
                elif cid not in unlocked_manufs:
                    errors.append(f"[PilotSkills:v1.4] Ordnance '{cid}' is never unlocked by any technology.")
        ps_tiers.setdefault(ptier, []).append(int(ps.get("skill_bonus", 0)))

    if ps_tiers.get("basic") and ps_tiers.get("advanced") and min(ps_tiers["advanced"]) <= max(ps_tiers["basic"]):
        errors.append("[PilotSkills:v1.4] Hierarchy violation: min(advanced) <= max(basic).")
    if ps_tiers.get("advanced") and ps_tiers.get("consumable") and min(ps_tiers["consumable"]) <= max(ps_tiers["advanced"]):
        errors.append("[PilotSkills:v1.4] Hierarchy violation: min(consumable) <= max(advanced).")

    for m_id, m_def in manuf_by_id.items():
        if m_def.get("category") == "consumable":
            lps = (m_def.get("stats") or {}).get("linked_pilot_skill_id")
            if lps and lps not in pskill_ids:
                errors.append(f"[TechTree:v1.4] Ordnance '{m_id}' links to unknown pilot skill '{lps}'.")

    for u in ufos:
        for ptag in u.get("prominent_tags", []):
            if ptag not in all_pilot_counter_tags:
                errors.append(f"[Interceptors:v1.4] UFO class '{u['id']}' prominent_tag '{ptag}' not covered by any pilot skill.")

    tech_ids = {t["id"] for t in tech_doc.get("technologies", []) if "id" in t}
    for hull in hulls:
        ut = hull.get("unlock_tech")
        if ut is not None and ut not in tech_ids:
            errors.append(f"[Interceptors] Hull '{hull['id']}' references unknown unlock_tech '{ut}'.")

    for manuf in tech_doc.get("manufacturables", []):
        if manuf.get("category") == "craft":
            hid = (manuf.get("stats") or {}).get("interceptor_hull_id")
            if hid is not None and hid not in hull_ids:
                errors.append(
                    f"[TechTree] Craft '{manuf['id']}' references unknown interceptor_hull_id '{hid}'."
                )

    early_ufos = [u for u in ufos if u.get("unlock_day", 0) == 0 and u.get("unlock_missions_won", 0) == 0]
    if not early_ufos:
        errors.append("[Interceptors] Must define at least 1 Day-0 starter UFO class.")

    valid_goals = {"scout", "harvest", "propaganda", "construct_outpost", "raid"}
    for u in ufos:
        gs = int(u.get("grid_size", 5))
        if gs < 5 or gs > 8:
            errors.append(f"[Interceptors] UFO class '{u['id']}' grid_size={gs} out of range 5..8.")
        for g in u.get("allowed_goals", []):
            if g not in valid_goals:
                errors.append(f"[Interceptors] UFO class '{u['id']}' has invalid goal '{g}'.")

    # Anti-2-mission pacing guardrails
    vm = balance_doc.get("victory_meters", {})
    exh_target = int(vm.get("alien_war_exhaustion_target", 480))
    trust_target = int(vm.get("diplomatic_trust_target", 420))
    cap_exh = int(vm.get("mission_exhaustion_cap_standard", 22))
    cap_trust = int(vm.get("mission_trust_cap_standard", 22))
    max_early_ufo_exh = max((int(u.get("destroy_exhaustion", 0)) for u in early_ufos), default=0)

    two_mission_exh = (2 * cap_exh) + (2 * max_early_ufo_exh)
    if two_mission_exh >= 0.25 * exh_target:
        errors.append(
            f"[Balance] 2 early missions + 2 UFOs yield {two_mission_exh} exhaustion >= 25% of target {exh_target} (risk of rushed Harassment Victory)."
        )
    two_mission_trust = 2 * cap_trust
    if two_mission_trust >= 0.25 * trust_target:
        errors.append(
            f"[Balance] 2 early missions yield {two_mission_trust} trust >= 25% of target {trust_target} (risk of rushed Diplomacy Victory)."
        )
    if int(vm.get("exhaustion_reveal_pct", 30)) <= 0 or int(vm.get("exhaustion_reveal_pct", 30)) >= 100:
        warnings.append("[Balance] exhaustion_reveal_pct should be strictly between 1 and 99.")


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate Project Star Squad JSON data files.")
    parser.add_argument(
        "--data-dir",
        type=Path,
        default=Path("data"),
        help="Path to the data directory containing JSON files and schemas/ (default: ./data)",
    )
    parser.add_argument(
        "--strict",
        action="store_true",
        help="Treat warnings as errors (recommended for CI).",
    )
    args = parser.parse_args()

    errors: list[str] = []
    warnings: list[str] = []
    docs: dict[str, dict[str, Any]] = {}

    for key, (data_rel, schema_rel) in REQUIRED_DATA_FILES.items():
        data_obj = load_json(args.data_dir / data_rel, errors)
        schema_obj = load_json(args.data_dir / schema_rel, errors)
        if data_obj is not None and schema_obj is not None:
            validate_schema(key, data_obj, schema_obj, errors)
            docs[key] = data_obj

    if len(docs) == len(REQUIRED_DATA_FILES):
        validate_cross_references(
            docs["skills"], docs["challenges"], docs["tech_tree"], errors, warnings
        )
        validate_interceptors_and_balance(
            docs["tech_tree"], docs["interceptors"], docs["balance"], errors, warnings
        )

    print("=== Project Star Squad Data Validation ===")
    print(f"Data directory : {args.data_dir.resolve()}")
    print(f"Schema checker : {'jsonschema Draft 2020-12' if HAS_JSONSCHEMA else 'MISSING'}")
    print(f"Errors         : {len(errors)}")
    print(f"Warnings       : {len(warnings)}")

    if warnings:
        print("\nWarnings:")
        for w in warnings:
            print(f"  WARN  {w}")

    if errors:
        print("\nErrors:")
        for e in errors:
            print(f"  FAIL  {e}")
        return 1

    if args.strict and warnings:
        print("\nFailed because --strict is enabled and warnings were found.")
        return 1

    print("\nPASS: All schemas, cross-references, and GDD v1.1 invariants verified.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
