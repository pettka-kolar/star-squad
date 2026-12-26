# res://tests/test_mission_summary.gd
# Test-first unit & integration suite for Post-Mission Debrief & Stats Screen (GDD v1.1).
# Uses dynamic ResourceLoader checks so Phase 1 Red fails cleanly with zero parse errors.
extends RefCounted

const SUMMARY_SCRIPT_PATH: String = "res://scripts/mission/mission_summary.gd"
const POST_MISSION_SCENE_PATH: String = "res://scenes/mission/post_mission_screen.tscn"


func run(t: TestContext, _game_data: Node) -> bool:
	# 0. Phase 1 Red existence gates (dynamic load keeps this suite parse-safe before implementation)
	var has_summary_script: bool = ResourceLoader.exists(SUMMARY_SCRIPT_PATH)
	var has_screen_scene: bool = ResourceLoader.exists(POST_MISSION_SCENE_PATH)
	t.expect_true(has_summary_script, "MissionSummary script exists at %s" % SUMMARY_SCRIPT_PATH)
	t.expect_true(has_screen_scene, "PostMissionScreen scene exists at %s" % POST_MISSION_SCENE_PATH)
	if not has_summary_script:
		return true

	var summary_res: Resource = ResourceLoader.load(SUMMARY_SCRIPT_PATH)
	t.expect_true(summary_res != null and summary_res is Script, "MissionSummary loads as Script")
	if summary_res == null or not (summary_res is Script):
		return true
	var summary_script: Script = summary_res as Script

	var outcome_enum: Dictionary = _extract_outcome_enum(t, summary_script)
	if outcome_enum.is_empty():
		return true

	var victory_summary: Dictionary = _test_victory_tally_and_mvp(t, summary_script, outcome_enum)
	_test_mvp_tie_breakers_and_zero_clears(t, summary_script, outcome_enum)
	_test_retreat_invariants(t, summary_script, outcome_enum)
	_test_squad_ko_and_soldier_statuses(t, summary_script, outcome_enum)
	_test_alien_tech_binary_and_duplicate_liquidation(t, summary_script, outcome_enum)
	_test_hidden_victory_path_gating(t, summary_script, outcome_enum)

	if has_screen_scene:
		_test_post_mission_screen_smoke_and_locales(t, victory_summary)

	return true


func _extract_outcome_enum(t: TestContext, summary_script: Script) -> Dictionary:
	var raw_enum: Variant = summary_script.get("Outcome")
	t.expect_true(typeof(raw_enum) == TYPE_DICTIONARY, "MissionSummary exposes Outcome enum")
	if typeof(raw_enum) != TYPE_DICTIONARY:
		return {}
	var enum_dict: Dictionary = raw_enum as Dictionary
	t.expect_has_key(enum_dict, "VICTORY", "Outcome enum has VICTORY")
	t.expect_has_key(enum_dict, "RETREAT", "Outcome enum has RETREAT")
	t.expect_has_key(enum_dict, "SQUAD_KO", "Outcome enum has SQUAD_KO")
	if not (enum_dict.has("VICTORY") and enum_dict.has("RETREAT") and enum_dict.has("SQUAD_KO")):
		return {}
	return enum_dict


func _test_victory_tally_and_mvp(t: TestContext, summary_script: Script, outcome_enum: Dictionary) -> Dictionary:
	var squad: Array[Dictionary] = _make_test_squad()
	var tracker: Variant = summary_script.new(
		"landed_ufo",
		"cadet",
		24,
		squad,
		{"alien_exhaustion": false, "diplomatic_trust": false}
	)

	# Non-executed attempt must be ignored (e.g. 0 charges remaining)
	tracker.call("record_attempt", squad[0], {"id": "blocked_test"}, "alien_guard", {"executed": false})

	# Attempt 1: Rex succeeds on open_terrain (consumable spent, non-zero + zero resource entry)
	tracker.call("record_attempt", squad[0], {"id": "bubbling_goo_crater"}, "open_terrain", {
		"executed": true,
		"success": true,
		"tile_cleared": true,
		"spent_charge": true,
		"xp_gained": 20,
		"credits_gained": 25,
		"resources_gained": {"xeno_shell": 1, "steelite": 0},
		"alien_tech_loot": {},
		"victory_path_deltas": {"alien_exhaustion": 0, "diplomatic_trust": 0, "alien_control": 0},
	})

	# Attempt 2: Nova fails on alien_guard (takes 3 HP damage, spends 1 consumable)
	squad[1]["hp"] = 7
	tracker.call("record_attempt", squad[1], {"id": "bubble_shield_brute"}, "alien_guard", {
		"executed": true,
		"success": false,
		"tile_cleared": false,
		"spent_charge": true,
		"damage_taken": 3,
		"remaining_hp": 7,
		"knocked_out_for_run": false,
	})

	# Attempt 3: Rex clears loot_cache
	tracker.call("record_attempt", squad[0], {"id": "trapped_supply_pod"}, "loot_cache", {
		"executed": true,
		"success": true,
		"tile_cleared": true,
		"spent_charge": false,
		"xp_gained": 35,
		"credits_gained": 80,
		"resources_gained": {"xeno_shell": 2, "volt_cells": 3},
		"alien_tech_loot": {},
		"victory_path_deltas": {"alien_exhaustion": 1, "diplomatic_trust": 0, "alien_control": 0},
	})

	# Attempt 4: Pip clears objective
	tracker.call("record_attempt", squad[2], {"id": "ufo_command_bridge"}, "objective", {
		"executed": true,
		"success": true,
		"tile_cleared": true,
		"spent_charge": false,
		"xp_gained": 60,
		"credits_gained": 120,
		"resources_gained": {"plasma_core": 1, "star_crystal": 0},
		"alien_tech_loot": {},
		"victory_path_deltas": {"alien_exhaustion": 2, "diplomatic_trust": 4, "alien_control": -8},
	})

	var summary: Dictionary = tracker.call("finalize", int(outcome_enum["VICTORY"]), squad) as Dictionary

	# Required schema keys
	var required_keys: Array[String] = [
		"outcome", "mission_type", "difficulty_tier", "total_non_start_tiles",
		"tiles_cleared", "loot_caches_cleared", "total_attempts", "successful_attempts",
		"failed_attempts", "success_rate_pct", "total_consumables_spent",
		"xp_earned", "base_credits_earned", "duplicate_tech_credits_earned",
		"total_credits_earned", "resources_earned", "alien_tech_discoveries",
		"alien_control_delta", "alien_exhaustion_delta", "diplomatic_trust_delta",
		"revealed_meters", "visible_impact_meters", "et_completed_goal",
		"soldier_stats", "mvp_soldier_id",
	]
	for key: String in required_keys:
		t.expect_has_key(summary, key, "VICTORY summary contains key '%s'" % key)

	t.expect_eq(int(summary["outcome"]), int(outcome_enum["VICTORY"]), "VICTORY outcome stored")
	t.expect_eq(str(summary["mission_type"]), "landed_ufo", "mission_type preserved")
	t.expect_eq(str(summary["difficulty_tier"]), "cadet", "difficulty_tier preserved")
	t.expect_eq(int(summary["total_non_start_tiles"]), 24, "total_non_start_tiles preserved")
	t.expect_eq(int(summary["tiles_cleared"]), 3, "VICTORY counts 3 cleared tiles")
	t.expect_eq(int(summary["loot_caches_cleared"]), 1, "VICTORY counts 1 loot_cache cleared")
	t.expect_eq(int(summary["total_attempts"]), 4, "VICTORY counts 4 executed attempts (ignores non-executed)")
	t.expect_eq(int(summary["successful_attempts"]), 3, "VICTORY counts 3 successful attempts")
	t.expect_eq(int(summary["failed_attempts"]), 1, "VICTORY counts 1 failed attempt")
	t.expect_eq(int(summary["success_rate_pct"]), 75, "VICTORY success_rate_pct is 75% (3/4)")
	t.expect_eq(int(summary["total_consumables_spent"]), 2, "VICTORY counts 2 consumables spent")
	t.expect_eq(int(summary["xp_earned"]), 115, "VICTORY sums xp_earned = 20 + 35 + 60 = 115")
	t.expect_eq(int(summary["base_credits_earned"]), 225, "VICTORY base_credits_earned = 25 + 80 + 120 = 225")
	t.expect_eq(int(summary["duplicate_tech_credits_earned"]), 0, "VICTORY duplicate_tech_credits_earned = 0")
	t.expect_eq(int(summary["total_credits_earned"]), 225, "VICTORY total_credits_earned = 225")
	t.expect_false(bool(summary["et_completed_goal"]), "VICTORY sets et_completed_goal == false")

	# Non-zero resources only
	var res_earned: Dictionary = summary.get("resources_earned", {}) as Dictionary
	t.expect_eq(int(res_earned.get("xeno_shell", 0)), 3, "resources_earned sums xeno_shell (1 + 2 = 3)")
	t.expect_eq(int(res_earned.get("volt_cells", 0)), 3, "resources_earned records volt_cells = 3")
	t.expect_eq(int(res_earned.get("plasma_core", 0)), 1, "resources_earned records plasma_core = 1")
	t.expect_false(res_earned.has("steelite"), "resources_earned excludes zero-count steelite")
	t.expect_false(res_earned.has("star_crystal"), "resources_earned excludes zero-count star_crystal")

	# MVP selection: Rex has 2 clears vs Pip 1, Nova 0
	t.expect_eq(str(summary["mvp_soldier_id"]), "rex", "MVP selects Rex (highest clears = 2)")

	# Per-soldier stat fields
	var rex_stat: Dictionary = _find_soldier_stat(summary["soldier_stats"], "rex")
	t.expect_eq(int(rex_stat.get("attempts", -1)), 2, "Rex attempts == 2")
	t.expect_eq(int(rex_stat.get("clears", -1)), 2, "Rex clears == 2")
	t.expect_eq(int(rex_stat.get("fails", -1)), 0, "Rex fails == 0")
	t.expect_eq(int(rex_stat.get("success_rate_pct", -1)), 100, "Rex success_rate_pct == 100")
	t.expect_eq(int(rex_stat.get("damage_taken", -1)), 0, "Rex damage_taken == 0")
	t.expect_eq(int(rex_stat.get("consumables_used", -1)), 1, "Rex consumables_used == 1")
	t.expect_eq(int(rex_stat.get("xp_earned", -1)), 55, "Rex xp_earned == 55")
	t.expect_eq(str(rex_stat.get("gender", "")), "m", "Rex gender preserved")
	t.expect_eq(str(rex_stat.get("status", "")), "ready", "Rex at full HP is 'ready'")

	var nova_stat: Dictionary = _find_soldier_stat(summary["soldier_stats"], "nova")
	t.expect_eq(int(nova_stat.get("damage_taken", -1)), 3, "Nova damage_taken == 3")
	t.expect_eq(int(nova_stat.get("fails", -1)), 1, "Nova fails == 1")
	t.expect_eq(int(nova_stat.get("success_rate_pct", -1)), 0, "Nova success_rate_pct == 0")
	t.expect_eq(str(nova_stat.get("status", "")), "wounded", "Nova at 7/10 HP is 'wounded'")

	return summary


func _test_mvp_tie_breakers_and_zero_clears(t: TestContext, summary_script: Script, outcome_enum: Dictionary) -> void:
	# 1. Tie on clears -> highest xp_earned wins
	var squad_xp: Array[Dictionary] = _make_test_squad()
	var tr_xp: Variant = summary_script.new("crashed_ufo", "cadet", 15, squad_xp)
	tr_xp.call("record_attempt", squad_xp[0], {"id": "c1"}, "open_terrain", {
		"executed": true, "success": true, "tile_cleared": true, "spent_charge": false,
		"xp_gained": 25, "credits_gained": 10, "resources_gained": {}, "alien_tech_loot": {}, "victory_path_deltas": {},
	})
	tr_xp.call("record_attempt", squad_xp[1], {"id": "c2"}, "alien_guard", {
		"executed": true, "success": true, "tile_cleared": true, "spent_charge": false,
		"xp_gained": 45, "credits_gained": 10, "resources_gained": {}, "alien_tech_loot": {}, "victory_path_deltas": {},
	})
	var sum_xp: Dictionary = tr_xp.call("finalize", int(outcome_enum["VICTORY"]), squad_xp) as Dictionary
	t.expect_eq(str(sum_xp["mvp_soldier_id"]), "nova", "MVP tie-breaker #1 selects higher xp_earned (Nova 45 > Rex 25)")

	# 2. Tie on clears AND xp_earned -> lowest damage_taken wins
	var squad_dmg: Array[Dictionary] = _make_test_squad()
	var tr_dmg: Variant = summary_script.new("crashed_ufo", "cadet", 15, squad_dmg)
	squad_dmg[0]["hp"] = 10
	tr_dmg.call("record_attempt", squad_dmg[0], {"id": "c1"}, "alien_guard", {
		"executed": true, "success": false, "tile_cleared": false, "spent_charge": false,
		"damage_taken": 4, "remaining_hp": 10, "knocked_out_for_run": false,
	})
	tr_dmg.call("record_attempt", squad_dmg[0], {"id": "c1"}, "alien_guard", {
		"executed": true, "success": true, "tile_cleared": true, "spent_charge": false,
		"xp_gained": 30, "credits_gained": 10, "resources_gained": {}, "alien_tech_loot": {}, "victory_path_deltas": {},
	})
	squad_dmg[1]["hp"] = 9
	tr_dmg.call("record_attempt", squad_dmg[1], {"id": "c2"}, "alien_guard", {
		"executed": true, "success": false, "tile_cleared": false, "spent_charge": false,
		"damage_taken": 1, "remaining_hp": 9, "knocked_out_for_run": false,
	})
	tr_dmg.call("record_attempt", squad_dmg[1], {"id": "c2"}, "alien_guard", {
		"executed": true, "success": true, "tile_cleared": true, "spent_charge": false,
		"xp_gained": 30, "credits_gained": 10, "resources_gained": {}, "alien_tech_loot": {}, "victory_path_deltas": {},
	})
	var sum_dmg: Dictionary = tr_dmg.call("finalize", int(outcome_enum["VICTORY"]), squad_dmg) as Dictionary
	t.expect_eq(str(sum_dmg["mvp_soldier_id"]), "nova", "MVP tie-breaker #2 selects lowest damage_taken (Nova 1 < Rex 4)")

	# 3. Zero clears -> mvp_soldier_id == ""
	var squad_zero: Array[Dictionary] = _make_test_squad()
	var tr_zero: Variant = summary_script.new("landed_ufo", "cadet", 24, squad_zero)
	squad_zero[0]["hp"] = 12
	tr_zero.call("record_attempt", squad_zero[0], {"id": "c1"}, "alien_guard", {
		"executed": true, "success": false, "tile_cleared": false, "spent_charge": false,
		"damage_taken": 2, "remaining_hp": 12, "knocked_out_for_run": false,
	})
	var sum_zero: Dictionary = tr_zero.call("finalize", int(outcome_enum["RETREAT"]), squad_zero) as Dictionary
	t.expect_eq(int(sum_zero["tiles_cleared"]), 0, "zero-clear mission has tiles_cleared == 0")
	t.expect_eq(str(sum_zero["mvp_soldier_id"]), "", "zero-clear mission returns empty mvp_soldier_id")


func _test_retreat_invariants(t: TestContext, summary_script: Script, outcome_enum: Dictionary) -> void:
	# Case A: Retreat after 0 attempts -> 0 XP, 0% accuracy, et_completed_goal == true
	var squad_empty: Array[Dictionary] = _make_test_squad()
	var tr_empty: Variant = summary_script.new("city_crisis", "commander", 24, squad_empty)
	var sum_empty: Dictionary = tr_empty.call("finalize", int(outcome_enum["RETREAT"]), squad_empty) as Dictionary
	t.expect_eq(int(sum_empty["outcome"]), int(outcome_enum["RETREAT"]), "0-attempt retreat stores Outcome.RETREAT")
	t.expect_true(bool(sum_empty["et_completed_goal"]), "0-attempt retreat flags et_completed_goal == true")
	t.expect_eq(int(sum_empty["total_attempts"]), 0, "0-attempt retreat has total_attempts == 0")
	t.expect_eq(int(sum_empty["success_rate_pct"]), 0, "0-attempt retreat reports 0% success_rate_pct (no div-by-zero)")
	t.expect_eq(int(sum_empty["xp_earned"]), 0, "0-attempt retreat awards 0 XP")
	t.expect_eq(str(sum_empty["mvp_soldier_id"]), "", "0-attempt retreat has empty mvp_soldier_id")

	# Case B: Retreat after clearing 1 tile and failing 1 tile -> keeps XP strictly from cleared tile
	var squad_partial: Array[Dictionary] = _make_test_squad()
	var tr_partial: Variant = summary_script.new("landed_ufo", "cadet", 24, squad_partial)
	tr_partial.call("record_attempt", squad_partial[0], {"id": "tile_a"}, "open_terrain", {
		"executed": true, "success": true, "tile_cleared": true, "spent_charge": false,
		"xp_gained": 25, "credits_gained": 30, "resources_gained": {"steelite": 1},
		"alien_tech_loot": {}, "victory_path_deltas": {},
	})
	squad_partial[0]["hp"] = 11
	tr_partial.call("record_attempt", squad_partial[0], {"id": "tile_b"}, "alien_guard", {
		"executed": true, "success": false, "tile_cleared": false, "spent_charge": false,
		"damage_taken": 3, "remaining_hp": 11, "knocked_out_for_run": false,
	})
	var sum_partial: Dictionary = tr_partial.call("finalize", int(outcome_enum["RETREAT"]), squad_partial) as Dictionary
	t.expect_eq(int(sum_partial["outcome"]), int(outcome_enum["RETREAT"]), "partial retreat stores Outcome.RETREAT")
	t.expect_true(bool(sum_partial["et_completed_goal"]), "partial retreat flags et_completed_goal == true")
	t.expect_eq(int(sum_partial["tiles_cleared"]), 1, "partial retreat keeps tiles_cleared == 1")
	t.expect_eq(int(sum_partial["xp_earned"]), 25, "partial retreat keeps XP strictly from already-cleared tile (25)")
	t.expect_eq(int(sum_partial["success_rate_pct"]), 50, "partial retreat success_rate_pct == 50% (1/2)")


func _test_squad_ko_and_soldier_statuses(t: TestContext, summary_script: Script, outcome_enum: Dictionary) -> void:
	# Verify all three status thresholds: ready (hp == max_hp), wounded (0 < hp < max_hp), knocked_out (hp == 0)
	var mixed_squad: Array[Dictionary] = _make_test_squad()
	mixed_squad[0]["hp"] = 14 # ready (14/14)
	mixed_squad[1]["hp"] = 4  # wounded (4/10)
	mixed_squad[2]["hp"] = 0  # knocked_out (0/10)

	var tr_mixed: Variant = summary_script.new("landed_ufo", "hero", 24, mixed_squad)
	var sum_mixed: Dictionary = tr_mixed.call("finalize", int(outcome_enum["RETREAT"]), mixed_squad) as Dictionary
	var stat_rex: Dictionary = _find_soldier_stat(sum_mixed["soldier_stats"], "rex")
	var stat_nova: Dictionary = _find_soldier_stat(sum_mixed["soldier_stats"], "nova")
	var stat_pip: Dictionary = _find_soldier_stat(sum_mixed["soldier_stats"], "pip")

	t.expect_eq(str(stat_rex.get("status", "")), "ready", "hp == max_hp yields status 'ready'")
	t.expect_eq(str(stat_nova.get("status", "")), "wounded", "0 < hp < max_hp yields status 'wounded'")
	t.expect_eq(str(stat_pip.get("status", "")), "knocked_out", "hp == 0 yields status 'knocked_out'")

	# Full Squad KO
	var ko_squad: Array[Dictionary] = _make_test_squad()
	for s: Dictionary in ko_squad:
		s["hp"] = 0
	var tr_ko: Variant = summary_script.new("alien_outpost", "legend", 35, ko_squad)
	var sum_ko: Dictionary = tr_ko.call("finalize", int(outcome_enum["SQUAD_KO"]), ko_squad) as Dictionary
	t.expect_eq(int(sum_ko["outcome"]), int(outcome_enum["SQUAD_KO"]), "SQUAD_KO stores Outcome.SQUAD_KO")
	t.expect_true(bool(sum_ko["et_completed_goal"]), "SQUAD_KO sets et_completed_goal == true")
	for raw_stat: Variant in sum_ko["soldier_stats"]:
		var st: Dictionary = raw_stat as Dictionary
		t.expect_eq(str(st.get("status", "")), "knocked_out", "SQUAD_KO marks %s as 'knocked_out'" % str(st.get("id", "")))


func _test_alien_tech_binary_and_duplicate_liquidation(t: TestContext, summary_script: Script, outcome_enum: Dictionary) -> void:
	var squad: Array[Dictionary] = _make_test_squad()
	var tracker: Variant = summary_script.new("landed_ufo", "cadet", 24, squad)

	# Tile 1: New binary Alien Tech unlock (credits_awarded == 0, base credits = 100 -> credits_gained = 100)
	tracker.call("record_attempt", squad[0], {"id": "loot_1"}, "loot_cache", {
		"executed": true,
		"success": true,
		"tile_cleared": true,
		"spent_charge": false,
		"xp_gained": 30,
		"credits_gained": 100,
		"resources_gained": {},
		"alien_tech_loot": {
			"item_id": "alien_ray_blaster",
			"name": "Alien Ray-Blaster",
			"is_duplicate": false,
			"credits_awarded": 0,
		},
		"victory_path_deltas": {},
	})

	# Tile 2: Duplicate Alien Tech auto-liquidated (base credits = 150 + duplicate 200 -> credits_gained = 350)
	tracker.call("record_attempt", squad[1], {"id": "loot_2"}, "loot_cache", {
		"executed": true,
		"success": true,
		"tile_cleared": true,
		"spent_charge": false,
		"xp_gained": 40,
		"credits_gained": 350,
		"resources_gained": {},
		"alien_tech_loot": {
			"item_id": "alien_ray_blaster",
			"name": "Alien Ray-Blaster",
			"is_duplicate": true,
			"credits_awarded": 200,
		},
		"victory_path_deltas": {},
	})

	var summary: Dictionary = tracker.call("finalize", int(outcome_enum["VICTORY"]), squad) as Dictionary
	t.expect_eq(int(summary["base_credits_earned"]), 250, "base_credits_earned excludes duplicate tech liquidation (100 + 150 = 250)")
	t.expect_eq(int(summary["duplicate_tech_credits_earned"]), 200, "duplicate_tech_credits_earned == 200")
	t.expect_eq(
		int(summary["total_credits_earned"]),
		int(summary["base_credits_earned"]) + int(summary["duplicate_tech_credits_earned"]),
		"total_credits_earned == base_credits_earned + duplicate_tech_credits_earned (450)"
	)
	t.expect_eq(int(summary["total_credits_earned"]), 450, "total_credits_earned == 450")

	var discoveries: Array = summary.get("alien_tech_discoveries", []) as Array
	t.expect_eq(discoveries.size(), 2, "alien_tech_discoveries records both new unlock and duplicate liquidation")
	if discoveries.size() >= 2:
		var first: Dictionary = discoveries[0] as Dictionary
		var second: Dictionary = discoveries[1] as Dictionary
		t.expect_eq(str(first.get("item_id", "")), "alien_ray_blaster", "discovery #1 item_id matches")
		t.expect_false(bool(first.get("is_duplicate", true)), "discovery #1 is new binary unlock (is_duplicate == false)")
		t.expect_eq(int(first.get("credits_awarded", -1)), 0, "discovery #1 awards 0 liquidation credits")

		t.expect_eq(str(second.get("item_id", "")), "alien_ray_blaster", "discovery #2 item_id matches")
		t.expect_true(bool(second.get("is_duplicate", false)), "discovery #2 flags duplicate (is_duplicate == true)")
		t.expect_eq(int(second.get("credits_awarded", 0)), 200, "discovery #2 awards 200 liquidation credits")


func _test_hidden_victory_path_gating(t: TestContext, summary_script: Script, outcome_enum: Dictionary) -> void:
	var squad: Array[Dictionary] = _make_test_squad()
	var tracker: Variant = summary_script.new(
		"landed_ufo",
		"cadet",
		24,
		squad,
		{"alien_exhaustion": false, "diplomatic_trust": false}
	)
	tracker.call("record_attempt", squad[2], {"id": "contact_1"}, "contact_zone", {
		"executed": true,
		"success": true,
		"tile_cleared": true,
		"spent_charge": false,
		"xp_gained": 30,
		"credits_gained": 40,
		"resources_gained": {},
		"alien_tech_loot": {},
		"victory_path_deltas": {
			"alien_control": -5,
			"alien_exhaustion": 3,
			"diplomatic_trust": 7,
		},
	})

	# 1. Both hidden meters unrevealed -> ONLY alien_control visible, though raw deltas are tracked internally
	var sum_hidden: Dictionary = tracker.call("finalize", int(outcome_enum["VICTORY"]), squad) as Dictionary
	t.expect_eq(int(sum_hidden["alien_control_delta"]), -5, "alien_control_delta == -5")
	t.expect_eq(int(sum_hidden["alien_exhaustion_delta"]), 3, "alien_exhaustion_delta tracked internally (3)")
	t.expect_eq(int(sum_hidden["diplomatic_trust_delta"]), 7, "diplomatic_trust_delta tracked internally (7)")

	var vis_hidden: Array = sum_hidden.get("visible_impact_meters", []) as Array
	t.expect_eq(vis_hidden.size(), 1, "unrevealed hidden paths expose ONLY 1 visible_impact_meter")
	if vis_hidden.size() == 1:
		var m0: Dictionary = vis_hidden[0] as Dictionary
		t.expect_eq(str(m0.get("id", "")), "alien_control", "only visible meter is alien_control")
		t.expect_eq(int(m0.get("delta", 0)), -5, "visible alien_control delta is -5")

	# 2. Reveal diplomatic_trust only via set_revealed_meters
	tracker.call("set_revealed_meters", {"alien_exhaustion": false, "diplomatic_trust": true})
	var sum_dip: Dictionary = tracker.call("finalize", int(outcome_enum["VICTORY"]), squad) as Dictionary
	var ids_dip: Array[String] = _extract_meter_ids(sum_dip.get("visible_impact_meters", []) as Array)
	t.expect_true(ids_dip.has("alien_control"), "alien_control remains visible")
	t.expect_true(ids_dip.has("diplomatic_trust"), "diplomatic_trust exposed when revealed")
	t.expect_false(ids_dip.has("alien_exhaustion"), "alien_exhaustion stays hidden when unrevealed")

	# 3. Reveal both hidden meters
	tracker.call("set_revealed_meters", {"alien_exhaustion": true, "diplomatic_trust": true})
	var sum_all: Dictionary = tracker.call("finalize", int(outcome_enum["VICTORY"]), squad) as Dictionary
	var ids_all: Array[String] = _extract_meter_ids(sum_all.get("visible_impact_meters", []) as Array)
	t.expect_eq(ids_all.size(), 3, "all 3 impact meters visible when both hidden paths revealed")
	t.expect_true(ids_all.has("alien_control"), "visible meters include alien_control")
	t.expect_true(ids_all.has("alien_exhaustion"), "visible meters include alien_exhaustion")
	t.expect_true(ids_all.has("diplomatic_trust"), "visible meters include diplomatic_trust")


func _test_post_mission_screen_smoke_and_locales(t: TestContext, summary: Dictionary) -> void:
	var scene_res: Resource = ResourceLoader.load(POST_MISSION_SCENE_PATH)
	t.expect_true(scene_res != null and scene_res is PackedScene, "PostMissionScreen loads as PackedScene")
	if scene_res == null or not (scene_res is PackedScene):
		return

	var screen_node: Node = (scene_res as PackedScene).instantiate()
	t.expect_true(screen_node != null and screen_node is Control, "PostMissionScreen instantiates as Control")
	if screen_node == null:
		return

	t.expect_true(screen_node.has_signal("new_mission_requested"), "PostMissionScreen defines signal 'new_mission_requested'")
	t.expect_true(screen_node.has_signal("continue_requested"), "PostMissionScreen defines signal 'continue_requested'")
	t.expect_true(screen_node.has_method("display_summary"), "PostMissionScreen defines method 'display_summary'")
	t.expect_true(screen_node.has_method("get_header_title_text"), "PostMissionScreen defines method 'get_header_title_text'")

	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var loc: Node = tree.root.get_node_or_null("Loc") if tree != null else null
	var original_locale: String = str(loc.call("get_locale")) if loc != null and loc.has_method("get_locale") else "en"

	if tree != null:
		tree.root.add_child(screen_node)

	screen_node.call("display_summary", summary)

	if loc != null and loc.has_method("set_locale"):
		loc.call("set_locale", "default")
		var default_title: String = str(screen_node.call("get_header_title_text")).strip_edges()
		t.expect_ne(default_title, "", "PostMissionScreen header title non-empty in 'default' locale")

		loc.call("set_locale", "en")
		var en_title: String = str(screen_node.call("get_header_title_text")).strip_edges()
		t.expect_ne(en_title, "", "PostMissionScreen header title non-empty in 'en' locale")

		loc.call("set_locale", "cs")
		var cs_title: String = str(screen_node.call("get_header_title_text")).strip_edges()
		t.expect_ne(cs_title, "", "PostMissionScreen header title non-empty in 'cs' locale")
		t.expect_ne(cs_title, en_title, "PostMissionScreen header title localizes between 'en' and 'cs'")

		loc.call("set_locale", original_locale)
	else:
		t.record_failure("Loc autoload present for PostMissionScreen locale test", "root/Loc was null")

	# Synchronous detach + free to guarantee zero orphan-node leaks
	if screen_node.get_parent() != null:
		screen_node.get_parent().remove_child(screen_node)
	screen_node.free()


func _make_test_squad() -> Array[Dictionary]:
	var squad: Array[Dictionary] = [
		{
			"id": "rex",
			"name": "Rex",
			"role": "assault",
			"role_key": "",
			"gender": "m",
			"hp": 14,
			"max_hp": 14,
		},
		{
			"id": "nova",
			"name": "Nova",
			"role": "sniper",
			"role_key": "",
			"gender": "f",
			"hp": 10,
			"max_hp": 10,
		},
		{
			"id": "pip",
			"name": "Pip",
			"role": "tech",
			"role_key": "term.role.tech_envoy",
			"gender": "m",
			"hp": 10,
			"max_hp": 10,
		},
	]
	return squad


func _find_soldier_stat(stats: Variant, soldier_id: String) -> Dictionary:
	if typeof(stats) != TYPE_ARRAY:
		return {}
	for raw_item: Variant in stats as Array:
		var item: Dictionary = raw_item as Dictionary
		if str(item.get("id", "")) == soldier_id:
			return item
	return {}


func _extract_meter_ids(meters: Array) -> Array[String]:
	var ids: Array[String] = []
	for raw_m: Variant in meters:
		var m: Dictionary = raw_m as Dictionary
		ids.append(str(m.get("id", "")))
	return ids
