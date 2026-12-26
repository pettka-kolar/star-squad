---
name: qa-cycle
description: Run a full test-first QA iteration for a new feature or bug fix in Project Star Squad: author test cases first, verify red failure, implement/fix, and verify all 4 automated QA gates pass.
---

# `/qa-cycle` — Test-First QA Iteration Workflow

Follow these 6 steps in strict order for every gameplay feature, balance/data update, or bug fix in **Project Star Squad**.

## Step 1: Draft Test Plan Against GDD v1.1
- Read `docs/GDD.md` and the affected scripts/JSON files.
- List the exact test cases to add or update:
  - Happy-path behavior
  - Edge cases and boundary clamps
  - Affected GDD v1.1 invariants (e.g., player-paced turns, adjacent-only visibility, static failed tiles `+10%` Analyzed, challenge-only skills, 3-charge consumable cap, duplicate Alien Tech liquidation, >= 2 branching map paths)

## Step 2: Write `tests/test_*.gd` Tests First
- Create or update test suites in `tests/test_*.gd` (discovered automatically by `tests/test_runner.gd`).
- Implement `func run(t: TestContext, game_data: Node) -> bool:` returning `true`.
- Use `TestContext` methods (`expect_true`, `expect_false`, `expect_eq`, `expect_ne`, `expect_in_range`, `expect_has_key`)—never bare `assert()`.
- Seed every `RandomNumberGenerator` for deterministic outcomes and free any temporary `Node` instances before returning.

## Step 3: Verify Red Failure
- Run:
  ```bash
  python tools/run_tests.py
  ```
- Confirm exit code `1` and verify the new assertions fail for the exact expected reason (missing behavior or reproduced bug) before changing production code.
- If exit code is `2` (Godot 4 binary missing), supply `--godot <path>` or set `GODOT_BIN` before proceeding.

## Step 4: Implement Feature or Bug Fix
- Edit the minimal required production scripts, scenes, or JSON data files without violating GDD v1.1 invariants or weakening any existing assertions.

## Step 5: Verify All Automated QA Gates Pass (Green)
- Run the full suite (do NOT use `--skip-smoke`):
  ```bash
  python tools/run_tests.py
  ```
- Confirm exit code `0` across all gates:
  1. Data & Schema Validation (`tools/validate_data.py --strict`)
  1b. Localization Validation (`tools/validate_localization.py --strict`)
  2. Godot Import Refresh (`--headless --import`)
  3. GDScript Unit, Integration & E2E Gameplay Tests (`QA_SUMMARY: passed=<N> failed=0 suites=<S>`, including `tests/test_gameplay_e2e.gd` exercising live UI button signals: Start -> Deploy -> Leave Mission -> Return to Base)
  4. Main Scene Smoke Test (`res://scenes/main.tscn --quit-after 30`)
- Inspect `.qa_logs/` if any gate fails or reports `SCRIPT ERROR`, `Parse Error:`, `ERROR:`, `Object is locked`, or orphan node leaks, fix the root cause, and re-run until green.

## Step 6: Emit Concise QA Summary
Report:
- Test cases added/updated
- Production files changed
- Exact results for all 4 gates + verbatim `QA_SUMMARY` output
- Remaining manual visual/playtest checks to perform in the Godot editor (headless tests cover logic, schemas, and scene stability—not visual polish)
