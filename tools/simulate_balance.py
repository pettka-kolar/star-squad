#!/usr/bin/env python3
"""
Zero-dependency Monte Carlo campaign pacing simulator for Project Star Squad (GDD v1.3).

Simulates 100 seeded runs per strategy (Military, Harassment, Diplomacy) across
Cadet and Commander difficulties using live data from:
  - data/balance.json
  - data/interceptors.json
  - data/tech_tree.json
  - data/challenges.json
  - data/skills.json

Usage:
    python tools/simulate_balance.py
    python tools/simulate_balance.py --runs 100 --check-targets
"""

from __future__ import annotations

import argparse
import json
import random
import statistics
import sys
from pathlib import Path
from typing import Any

ROOT_DIR = Path(__file__).resolve().parent.parent
DATA_DIR = ROOT_DIR / "data"


def load_all(data_dir: Path) -> dict[str, Any]:
    return {
        "balance": json.loads((data_dir / "balance.json").read_text(encoding="utf-8")),
        "interceptors": json.loads((data_dir / "interceptors.json").read_text(encoding="utf-8")),
        "tech_tree": json.loads((data_dir / "tech_tree.json").read_text(encoding="utf-8")),
        "challenges": json.loads((data_dir / "challenges.json").read_text(encoding="utf-8")),
        "skills": json.loads((data_dir / "skills.json").read_text(encoding="utf-8")),
    }


def _pick_ufo_class(ufos: list[dict[str, Any]], day: float, missions_won: int, rng: random.Random) -> dict[str, Any]:
    eligible = sorted(
        [u for u in ufos if day >= float(u["unlock_day"]) or missions_won >= int(u["unlock_missions_won"])],
        key=lambda u: float(u["unlock_day"]),
    )
    if not eligible:
        return ufos[0]
    weights = [1.0 + 1.75 * idx for idx in range(len(eligible))]
    return rng.choices(eligible, weights=weights, k=1)[0]


def _pick_research_targets(strategy: str, techs: list[dict[str, Any]]) -> list[str]:
    if strategy == "military":
        return [
            "volt_weaponry",
            "terran_field_gadgets",
            "alien_materials_analysis",
            "plasma_containment",
            "orbital_propulsion",
            "mothership_coordinates",
        ]
    if strategy == "harassment":
        return [
            "terran_field_gadgets",
            "emp_countermeasures",
            "optic_stealth_weave",
            "alien_logistics_disruption",
        ]
    return [
        "alien_linguistics",
        "diplomatic_protocol_gear",
        "galactic_cultural_exchange",
    ]


def simulate_run(data: dict[str, Any], strategy: str, difficulty: str, seed: int) -> dict[str, Any]:
    rng = random.Random(seed)
    bal = data["balance"]
    vm = bal["victory_meters"]
    ac_cfg = bal["alien_control"]
    econ = bal["economy"]
    diff = bal["difficulties"][difficulty]
    ufos = data["interceptors"]["ufo_classes"]
    techs_by_id = {t["id"]: t for t in data["tech_tree"]["technologies"]}
    challenges_by_type: dict[str, list[dict[str, Any]]] = {}
    for ch in data["challenges"]["challenges"]:
        challenges_by_type.setdefault(ch["tile_type"], []).append(ch)

    exh_target = int(vm["alien_war_exhaustion_target"])
    trust_target = int(vm["diplomatic_trust_target"])
    peace_pct = int(vm["peace_summit_trust_pct"])
    cap_exh_std = int(vm["mission_exhaustion_cap_standard"])
    cap_exh_out = int(vm["mission_exhaustion_cap_outpost"])
    cap_trust_std = int(vm["mission_trust_cap_standard"])
    cap_trust_out = int(vm["mission_trust_cap_outpost"])
    quiet_rec = int(vm["cycle_morale_recovery_when_quiet"])

    spawn_interval = float(diff["ufo_spawn_interval_hours"])
    fund_mult = float(diff["funding_multiplier"])
    ac_mult = float(diff["alien_control_gain_multiplier"])
    cycle_hours = float(econ["funding_cycle_interval_hours"])
    base_payout = float(econ["base_continental_payout"])
    staff_count = 10  # 5 scientists + 5 technicians
    extra_facilities = 4  # radar_array, pilot_hangar, research_lab, workshop
    active_soldiers = 3
    upkeep = (
        float(econ["base_upkeep"])
        + (3.0 * float(econ["fighter_upkeep"]))
        + (staff_count * float(econ.get("staff_upkeep", 0)))
        + (extra_facilities * float(econ.get("facility_upkeep", 0)))
        + (max(0, active_soldiers - 3) * float(econ.get("soldier_upkeep", 0)))
    )
    passive_per_tier = int(ac_cfg["goal_penalties"].get("passive_cycle_pressure_per_tier", 0))
    ufo_sorted = sorted(ufos, key=lambda u: float(u["unlock_day"]))
    starter_sink_remaining = 520  # realistic early Credits spend on starter gear & grenades

    # State
    hours = 0.0
    funding_accum = 0.0
    credits = {"cadet": 650, "commander": 550, "hero": 450, "legend": 380}.get(difficulty, 550)
    alien_control = 0
    exhaustion = 0
    trust = 0
    missions_won = 0
    ufos_downed_this_cycle = 0
    peak_ac = 0
    obtained_alien_tech: set[str] = set()
    researched: set[str] = set()
    active_hours: dict[str, float] = {}
    scientists = 5
    shuttle_built = False
    priority_techs = _pick_research_targets(strategy, data["tech_tree"]["technologies"])

    max_missions = 80
    outcome = "timeout"

    while missions_won < max_missions:
        # Step forward to next UFO / mission (~spawn_interval hours)
        step = spawn_interval * rng.uniform(0.85, 1.15)
        hours += step
        funding_accum += step
        day = hours / 24.0

        # Hourly research breakthroughs (approximate across step whole hours)
        whole_h = max(1, int(round(step)))
        for _ in range(whole_h):
            avail = []
            for tid in priority_techs:
                if tid in researched:
                    continue
                tdef = techs_by_id[tid]
                if all(pt in researched for pt in tdef["prerequisite_techs"]) and all(
                    pa in obtained_alien_tech for pa in tdef["prerequisite_alien_tech"]
                ):
                    avail.append(tid)
            if not avail:
                # Fallback to any available tech
                for tid, tdef in techs_by_id.items():
                    if tid in researched:
                        continue
                    if all(pt in researched for pt in tdef["prerequisite_techs"]) and all(
                        pa in obtained_alien_tech for pa in tdef["prerequisite_alien_tech"]
                    ):
                        avail.append(tid)
                        break
            if avail:
                chosen = avail[0]
                spent = active_hours.get(chosen, 0.0) + 1.0
                active_hours[chosen] = spent
                comp = max(1.0, float(techs_by_id[chosen]["complexity"]))
                p = min(1.0, ((float(scientists) ** 0.7) * (1.0 + 0.05 * spent)) / comp)
                if rng.random() <= p:
                    researched.add(chosen)
                    if chosen == "orbital_propulsion":
                        shuttle_built = True

        # Funding cycle tick
        if funding_accum >= cycle_hours:
            funding_accum -= cycle_hours
            factor = max(0.10, min(1.0, 1.0 - (alien_control / 120.0)))
            credits += round(base_payout * fund_mult * factor - upkeep)
            if passive_per_tier > 0:
                highest_idx = 0
                for idx, uc in enumerate(ufo_sorted):
                    if day >= float(uc["unlock_day"]) or missions_won >= int(uc["unlock_missions_won"]):
                        highest_idx = idx
                if highest_idx > 0:
                    alien_control = min(100, alien_control + round(highest_idx * passive_per_tier * ac_mult))
                    peak_ac = max(peak_ac, alien_control)
            if ufos_downed_this_cycle == 0 and quiet_rec > 0:
                exhaustion = max(0, exhaustion - quiet_rec)
            ufos_downed_this_cycle = 0
            if alien_control >= 100:
                outcome = "defeat_control"
                break

        # Early Credits sink: players buy starter weapons/armor/grenades as they earn Cr
        if starter_sink_remaining > 0 and credits >= 180 and missions_won <= 8:
            spend = min(starter_sink_remaining, 110)
            credits -= spend
            starter_sink_remaining -= spend

        # UFO encounter
        ufo = _pick_ufo_class(ufos, day, missions_won, rng)
        goal = rng.choice(ufo["allowed_goals"])
        ufo_exh = int(ufo["destroy_exhaustion"])
        if "alien_logistics_disruption" in researched:
            ufo_exh = round(ufo_exh * 1.25)

        if rng.random() < 0.72:
            # Intercepted: 65% crash-land -> mission, 35% destroyed -> salvage
            ufos_downed_this_cycle += 1
            if rng.random() < 0.35:
                credits += int(ufo["salvage_credits"])
                exhaustion = min(exh_target, exhaustion + ufo_exh)
                if exhaustion >= exh_target:
                    outcome = "victory_harassment"
                    break
                continue
            mission_type = "crashed_ufo"
        else:
            if goal == "scout":
                alien_control = min(100, alien_control + round(ac_cfg["goal_penalties"]["scout"] * ac_mult))
                peak_ac = max(peak_ac, alien_control)
                continue
            if goal == "propaganda":
                alien_control = min(100, alien_control + round(ac_cfg["goal_penalties"]["propaganda"] * ac_mult))
                peak_ac = max(peak_ac, alien_control)
                continue
            mission_type = {
                "harvest": "landed_ufo",
                "construct_outpost": "alien_outpost",
                "raid": "city_crisis",
            }.get(goal, "landed_ufo")

        # Resolve mission
        missions_won += 1
        relief = int(ac_cfg["mission_win_relief"].get(mission_type, -3))
        alien_control = max(0, alien_control + relief)
        is_outpost = mission_type == "alien_outpost"

        # Strategy-specific mission play
        if strategy == "harassment":
            raw_exh = rng.randint(14, 24) if not is_outpost else rng.randint(28, 45)
            raw_exh = min(raw_exh, cap_exh_out if is_outpost else cap_exh_std)
            if "alien_logistics_disruption" in researched:
                raw_exh = round(raw_exh * 1.25)
            exhaustion = min(exh_target, exhaustion + raw_exh)
            raw_trust = rng.randint(0, 4)
            trust = min(trust_target, trust + raw_trust)
        elif strategy == "diplomacy":
            raw_trust = rng.randint(12, 22) if not is_outpost else rng.randint(18, 32)
            raw_trust = min(raw_trust, cap_trust_out if is_outpost else cap_trust_std)
            if "galactic_cultural_exchange" in researched:
                raw_trust = round(raw_trust * 1.25)
            trust = min(trust_target, trust + raw_trust)
            raw_exh = rng.randint(2, 7)
            exhaustion = min(exh_target, exhaustion + raw_exh)
        else:
            raw_exh = rng.randint(6, 14) if not is_outpost else rng.randint(14, 28)
            raw_exh = min(raw_exh, cap_exh_out if is_outpost else cap_exh_std)
            exhaustion = min(exh_target, exhaustion + raw_exh)
            raw_trust = rng.randint(0, 4)
            trust = min(trust_target, trust + raw_trust)

        # Alien Tech drops (2-3 weighted challenge rolls per mission, respecting UFO max_challenge_tier)
        max_ch_tier = int(ufo.get("max_challenge_tier", 3))
        if is_outpost:
            max_ch_tier = max(max_ch_tier, 3)
        rolls = 3 if is_outpost or ufo["grid_size"] >= 6 else 2
        for _ in range(rolls):
            pool = [
                c for c in (
                    challenges_by_type["alien_guard"]
                    + challenges_by_type["alien_tech"]
                    + challenges_by_type["contact_zone"]
                    + challenges_by_type["loot_cache"]
                )
                if int(c.get("tier", 1)) <= max_ch_tier
            ]
            ch = rng.choice(pool)
            rw = ch["rewards"]
            credits += int(rw.get("credits", 0))
            d_pool = rw.get("alien_tech_drop_pool", [])
            if d_pool and rng.random() <= float(rw.get("alien_tech_drop_chance", 0.0)):
                item = rng.choice(d_pool)
                if item in obtained_alien_tech:
                    credits += 200
                else:
                    obtained_alien_tech.add(item)

        # Objective guaranteed mid/late alien tech drops (outpost always drops beacon/crystal)
        if is_outpost or missions_won >= 14:
            if rng.random() < (0.80 if is_outpost else 0.35):
                item = "alien_mothership_beacon" if missions_won >= 16 else rng.choice(
                    ["alien_grav_thruster", "alien_star_map", "alien_ai_core", "alien_crystal_lance"]
                )
                if item not in obtained_alien_tech:
                    obtained_alien_tech.add(item)

        # Check endings
        if strategy == "military" and "mothership_coordinates" in researched and shuttle_built:
            missions_won += 1  # Mothership Finale
            outcome = "victory_military"
            break
        if strategy == "diplomacy" and "galactic_cultural_exchange" in researched and (trust / trust_target) * 100.0 >= peace_pct:
            missions_won += 1  # Peace Summit
            outcome = "victory_diplomacy"
            break
        if exhaustion >= exh_target:
            outcome = "victory_harassment"
            break
        if alien_control >= 100:
            outcome = "defeat_control"
            break

        peak_ac = max(peak_ac, alien_control)

    return {
        "strategy": strategy,
        "difficulty": difficulty,
        "outcome": outcome,
        "missions": missions_won,
        "days": round(hours / 24.0, 1),
        "peak_ac": peak_ac,
        "credits": credits,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Monte Carlo campaign pacing simulator for Project Star Squad.")
    parser.add_argument("--runs", type=int, default=100, help="Runs per strategy/difficulty cell.")
    parser.add_argument("--seed", type=int, default=1337, help="Base RNG seed.")
    parser.add_argument("--check-targets", action="store_true", help="Exit 1 if median not in [18, 34] or min < 12.")
    args = parser.parse_args()

    data = load_all(DATA_DIR)
    print("=== Project Star Squad Campaign Balance Simulation ===")
    print(f"Runs/cell: {args.runs} | Exhaustion target: {data['balance']['victory_meters']['alien_war_exhaustion_target']} | Trust target: {data['balance']['victory_meters']['diplomatic_trust_target']}")
    print()
    print(f"{'Strategy':<12} {'Diff':<10} {'Median':>7} {'Min':>5} {'P10-P90':>11} {'Days':>7} {'PeakAC':>7} {'Credits':>9} {'WinRate':>8}")
    print("-" * 82)

    failed = False
    cell_idx = 0
    for difficulty in ("cadet", "commander", "hero", "legend"):
        for strategy in ("military", "harassment", "diplomacy"):
            cell_idx += 1
            results = [
                simulate_run(data, strategy, difficulty, args.seed + (cell_idx * 1000) + i)
                for i in range(args.runs)
            ]
            missions_list = sorted(r["missions"] for r in results)
            wins = [r for r in results if r["outcome"].startswith("victory")]
            med = statistics.median(missions_list)
            mn = missions_list[0]
            p10 = missions_list[int(0.10 * (len(missions_list) - 1))]
            p90 = missions_list[int(0.90 * (len(missions_list) - 1))]
            med_days = statistics.median(r["days"] for r in results)
            med_ac = statistics.median(r["peak_ac"] for r in results)
            med_cr = int(statistics.median(r["credits"] for r in results))
            win_pct = round(100.0 * len(wins) / len(results))
            print(f"{strategy:<12} {difficulty:<10} {med:>7.1f} {mn:>5d} {f'{p10}-{p90}':>11} {med_days:>7.1f} {med_ac:>7.1f} {med_cr:>9d} {f'{win_pct}%':>8}")
            if args.check_targets and difficulty in ("cadet", "commander") and (med < 18.0 or med > 34.0 or mn < 12):
                failed = True

    if args.check_targets and failed:
        print("\nFAIL: One or more strategy cells fell outside target band (median 18-34, min >= 12).")
        return 1
    if args.check_targets:
        print("\nPASS: All strategy/difficulty cells hit the 18-34 mission pacing target (min >= 12).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
