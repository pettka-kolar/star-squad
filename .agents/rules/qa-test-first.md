---
trigger: always_on
description: Enforce test-first development and automated QA verification on every gameplay or data iteration.
---

# Test-First QA Policy (Project Star Squad)

1. **Test First (Red -> Green):** Before editing production scripts or data for any new gameplay feature, mechanic change, or bug fix, add or update concrete test cases in `tests/test_*.gd` first (or delegate Phase 1 to the `qa-engineer` subagent) and confirm they fail as expected.
2. **4-Gate Sign-Off Required:** Never mark a coding or data task complete until `python tools/run_tests.py` exits `0` across all 4 gates (JSON schemas, Godot import, headless GDScript unit/integration tests, and `main.tscn` smoke test). If the Godot binary is unavailable (exit code `2`), explicitly report the run as **unverified**—never claim tests passed.
3. **Harness Safety:** Never use bare GDScript `assert()` in `tests/`; always use `TestContext` methods and seeded `RandomNumberGenerator` instances. Free any temporary `Node` synchronously to avoid orphan-node leaks.
4. **Never Weaken Tests:** Do not relax assertions or alter game logic just to turn a failing test green; report and fix the underlying bug.
5. **Preserve GDD v1.1 Invariants:**
   - Pure player-paced missions (no enemy turns or turn timers)
   - Adjacent-only orthogonal visibility from cleared tiles
   - Static failed tiles with armor-mitigated HP loss (min 1) and `+10%` Analyzed retry bonus
   - Tactical v1.4 skill tiers (`basic` cd 0, `advanced` cd 2–3, `consumable` cd 0 above Advanced with max 3 charges/mission or sortie, `passive` challenge-affecting auras/triggers; **zero** in-mission HP healing skills)
   - Binary Alien Tech unlocks with automatic duplicate Credit conversion
   - Guaranteed >= 2 branching paths from Start to Objective
