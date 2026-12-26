# res://tests/test_polish_round.gd
# Test-first QA suite for the 16-item polishing round (GDD v1.2).
# Covers 40-soldier recruit pool, veteran expand toggle, menu_theme music,
# Geoscape starting paused, multi-interceptor engagements, UFO types,
# crash-land > destruction ratio, Base Manager multi-qty & medbay auto-return,
# full resource cost formatting, stronger consumables, and strict storage persistence.
extends RefCounted

const NEW_RUN_SCENE_PATH: String = "res://scenes/ui/new_run_screen.tscn"
const GEOSCAPE_SCENE_PATH: String = "res://scenes/geoscape/geoscape_screen.tscn"
const MFG_SCENE_PATH: String = "res://scenes/base/manufacturing_screen.tscn"


func run(t: TestContext, game_data: Node) -> bool:
	_test_recruit_pool_40_soldiers(t, game_data)
	_test_main_menu_veteran_expand(t, game_data)
	_test_ambient_menu_music(t)
	_test_geoscape_starts_paused(t, game_data)
	_test_interceptions_overhaul(t, game_data)
	_test_base_manager_polish(t, game_data)
	_test_mission_consumables_and_persistence(t, game_data)
	return true


func _test_recruit_pool_40_soldiers(t: TestContext, game_data: Node) -> void:
	var roster := RosterManager.new(game_data)
	var pool_var: Variant = roster.get("RECRUIT_POOL")
	t.expect_true(typeof(pool_var) == TYPE_DICTIONARY, "RosterManager exposes RECRUIT_POOL Dictionary")
	if typeof(pool_var) != TYPE_DICTIONARY:
		return

	var pool: Dictionary = pool_var as Dictionary
	var seen_ids: Dictionary = {}
	var seen_names: Dictionary = {}
	var total_entries: int = 0
	var all_genders_valid: bool = true

	for role_id: String in ["assault", "sniper", "tech", "envoy"]:
		t.expect_has_key(pool, role_id, "RECRUIT_POOL has role '%s'" % role_id)
		var arr: Array = pool.get(role_id, []) as Array
		t.expect_eq(arr.size(), 10, "RECRUIT_POOL['%s'] has exactly 10 soldiers" % role_id)
		for raw_entry: Variant in arr:
			total_entries += 1
			var entry: Dictionary = raw_entry as Dictionary
			var eid: String = str(entry.get("id", ""))
			var ename: String = str(entry.get("name", ""))
			var egender: String = str(entry.get("gender", ""))
			if not eid.is_empty():
				seen_ids[eid] = true
			if not ename.is_empty():
				seen_names[ename] = true
			if egender != "m" and egender != "f":
				all_genders_valid = false

	t.expect_eq(total_entries, 40, "RECRUIT_POOL has 40 total soldiers across 4 roles")
	t.expect_eq(seen_ids.size(), 40, "All 40 recruitable soldier IDs are unique")
	t.expect_eq(seen_names.size(), 40, "All 40 recruitable soldier names are unique")
	t.expect_true(all_genders_valid, "All 40 recruitable soldiers have valid 'm'/'f' gender")

	# Recruiting 2 soldiers of the same role gives distinct named recruits
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	state.credits = 5000
	var r1: Dictionary = roster.recruit_soldier(state, "base_hq", "assault")
	var r2: Dictionary = roster.recruit_soldier(state, "base_hq", "assault")
	t.expect_true(bool(r1.get("ok", false)) and bool(r2.get("ok", false)), "Recruiting two assault soldiers succeeds")
	if bool(r1.get("ok", false)) and bool(r2.get("ok", false)):
		var s1: Dictionary = r1["soldier"] as Dictionary
		var s2: Dictionary = r2["soldier"] as Dictionary
		t.expect_ne(str(s1.get("id", "")), str(s2.get("id", "")), "Recruited soldiers have unique IDs")
		t.expect_ne(str(s1.get("name", "")), str(s2.get("name", "")), "Recruited soldiers have unique names")
		t.expect_ne(str(s1.get("name", "")), "Rex", "Recruited soldier does not duplicate starter Rex")


func _test_main_menu_veteran_expand(t: TestContext, _game_data: Node) -> void:
	var packed: PackedScene = ResourceLoader.load(NEW_RUN_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "new_run_screen.tscn loads")
	if packed == null:
		return

	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var screen: Control = packed.instantiate() as Control
	tree.root.add_child(screen)

	var soldiers: Array[Dictionary] = []
	for i: int in range(8):
		soldiers.append({
			"id": "vet_s_%d" % i,
			"name": "Hero %d" % i,
			"gender": "f" if i % 2 == 0 else "m",
			"role": "assault",
			"xp": i * 25,
			"attributes": {"brawn": 8, "aim": 6, "reflex": 6, "tech": 5, "tactics": 5, "charm": 5},
			"unlocked_skills": ["power_breach"],
		})
	var pilots: Array[Dictionary] = []
	for j: int in range(5):
		pilots.append({
			"id": "vet_p_%d" % j,
			"name": "Pilot %d" % j,
			"gender": "m" if j % 2 == 0 else "f",
			"xp": j * 20,
			"attributes": {"gunnery": 8, "evasion": 8, "systems": 7},
			"unlocked_skills": ["overcharge_laser"],
		})

	var profile: Dictionary = {
		"preferred_locale": "en",
		"runs_started": 3,
		"runs_won": 1,
		"runs_lost": 1,
		"completed_difficulties": ["cadet"],
		"discovered_endings": ["military"],
		"persistent_soldiers": soldiers,
		"persistent_pilots": pilots,
	}
	screen.call("setup_screen", profile, {"exists": false})

	t.expect_true(screen.has_method("get_visible_veteran_counts"), "NewRunScreen exposes get_visible_veteran_counts()")
	t.expect_true(screen.has_method("toggle_roster_expanded"), "NewRunScreen exposes toggle_roster_expanded()")
	if screen.has_method("get_visible_veteran_counts") and screen.has_method("toggle_roster_expanded"):
		var collapsed: Dictionary = screen.call("get_visible_veteran_counts") as Dictionary
		t.expect_eq(int(collapsed.get("soldiers", -1)), 5, "Collapsed veteran view shows top 5 soldiers")
		t.expect_eq(int(collapsed.get("pilots", -1)), 3, "Collapsed veteran view shows top 3 pilots")
		t.expect_true(bool(collapsed.get("has_toggle", false)), "Expand button is visible when roster exceeds 5/3")

		screen.call("toggle_roster_expanded")
		var expanded: Dictionary = screen.call("get_visible_veteran_counts") as Dictionary
		t.expect_eq(int(expanded.get("soldiers", -1)), 8, "Expanded veteran view shows all 8 soldiers")
		t.expect_eq(int(expanded.get("pilots", -1)), 5, "Expanded veteran view shows all 5 pilots")

		screen.call("toggle_roster_expanded")
		var recollapsed: Dictionary = screen.call("get_visible_veteran_counts") as Dictionary
		t.expect_eq(int(recollapsed.get("soldiers", -1)), 5, "Re-collapsed veteran view returns to 5 soldiers")
		t.expect_eq(int(recollapsed.get("pilots", -1)), 3, "Re-collapsed veteran view returns to 3 pilots")

	tree.root.remove_child(screen)
	screen.free()


func _test_ambient_menu_music(t: TestContext) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var am: Node = tree.root.get_node_or_null("AudioManager")
	t.expect_true(am != null, "AudioManager autoload exists")
	t.expect_true(FileAccess.file_exists("res://assets/audio/music/menu_theme.wav"), "Ambient menu_theme.wav exists")
	if am != null:
		var tracks: Array = am.get("MUSIC_TRACKS") as Array
		t.expect_true(tracks.has("menu_theme"), "AudioManager.MUSIC_TRACKS includes 'menu_theme'")
		am.call("clear_play_history")
		t.expect_true(bool(am.call("play_music", "menu_theme")), "AudioManager.play_music('menu_theme') returns true")


func _test_geoscape_starts_paused(t: TestContext, game_data: Node) -> void:
	var packed: PackedScene = ResourceLoader.load(GEOSCAPE_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "geoscape_screen.tscn loads")
	if packed == null:
		return

	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var geo: Control = packed.instantiate() as Control
	tree.root.add_child(geo)

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var rng := RandomNumberGenerator.new()
	rng.seed = 9001
	var sim := GeoscapeSim.new(state, game_data, rng)
	geo.call("setup_geoscape", state, sim)
	t.expect_eq(int(geo.call("get_speed")), int(GeoscapeSim.Speed.PAUSED), "GeoscapeScreen starts PAUSED")

	tree.root.remove_child(geo)
	geo.free()


func _test_interceptions_overhaul(t: TestContext, game_data: Node) -> void:
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var sim := GeoscapeSim.new(state, game_data, rng)
	sim.auto_spawning_enabled = false

	# 1. Default HQ fleet: 3 fighters & 3 pilots
	t.expect_eq(state.fighters.size(), 3, "HQ starts with 3 default interceptors")
	t.expect_eq(state.pilots.size(), 3, "HQ starts with 3 default pilots")

	# 2. UFO Types: 5 distinct types defined
	var sim_script: GDScript = sim.get_script() as GDScript
	var ufo_types_var: Variant = sim_script.get_script_constant_map().get("UFO_TYPES", null)
	t.expect_true(typeof(ufo_types_var) == TYPE_DICTIONARY, "GeoscapeSim exposes UFO_TYPES Dictionary")
	if typeof(ufo_types_var) == TYPE_DICTIONARY:
		var ufo_types: Dictionary = ufo_types_var as Dictionary
		for expected_type: String in [
			"scout_saucer",
			"harvester_barge",
			"comms_cruiser",
			"raider_corvette",
			"dreadnought_carrier",
		]:
			t.expect_has_key(ufo_types, expected_type, "UFO_TYPES contains '%s'" % expected_type)

	# 3. Multi-interceptor dispatch against the same detected UFO
	var hq_pos: Vector2 = (state.get_base("base_hq")["pos"]) as Vector2
	var ufo: Dictionary = sim.spawn_ufo("harvest", 2, hq_pos + Vector2(0.05, 0.0), hq_pos + Vector2(0.28, 0.0))
	sim.refresh_radar_detections()
	t.expect_true(not str(ufo.get("ufo_type", "")).is_empty(), "Spawned UFO carries non-empty ufo_type")
	var ufo_id: String = str(ufo["id"])

	# 4. Shootdown (crash_land_chance) more likely than destruction across all pilot skills
	var ir := InterceptionResolver.new(game_data, rng)
	var previews: Array[Dictionary] = ir.evaluate_pilot_skills(state.pilots[0], state.fighters[0], ufo, "cadet")
	for p: Dictionary in previews:
		var succ: int = int(p.get("success_chance", 0))
		var crash: int = int(p.get("crash_land_chance", 0))
		var destroy: int = succ - crash
		t.expect_true(
			crash > destroy,
			"Skill '%s' has crash_land (%d) > destroy (%d)" % [str(p.get("skill_id", "")), crash, destroy]
		)

	if state.fighters.size() < 2 or state.pilots.size() < 2:
		t.expect_true(false, "Need >= 2 fighters and pilots for multi-interceptor test")
		return

	var d1: Dictionary = sim.dispatch_fighter(str(state.fighters[0]["id"]), str(state.pilots[0]["id"]), ufo_id)
	var d2: Dictionary = sim.dispatch_fighter(str(state.fighters[1]["id"]), str(state.pilots[1]["id"]), ufo_id)
	t.expect_true(bool(d1.get("ok", false)), "First fighter dispatches to UFO")
	t.expect_true(bool(d2.get("ok", false)), "Second fighter dispatches to the SAME UFO")

	for _i: int in range(20):
		sim.advance_hours(0.5)
		if str(state.fighters[0]["status"]) == "engaged" and str(state.fighters[1]["status"]) == "engaged":
			break
	t.expect_eq(str(state.fighters[0]["status"]), "engaged", "Fighter 1 reaches engaged status")
	t.expect_eq(str(state.fighters[1]["status"]), "engaged", "Fighter 2 reaches engaged status")

	# 5. Failed interception keeps surviving fighter engaged; individual return leaves other engaged
	var fail_rng := _find_rng_for_roll_in_range(95, 100)
	var fail_sim := GeoscapeSim.new(state, game_data, fail_rng)
	var fail_res: Dictionary = fail_sim.resolve_fighter_interception(
		str(state.fighters[0]["id"]),
		ufo_id,
		"barrel_roll_strike"
	)
	if str(fail_res.get("outcome_type", "")) == "failed" and not bool(fail_res.get("craft_destroyed", false)):
		t.expect_eq(str(state.fighters[0]["status"]), "engaged", "Surviving fighter remains engaged after failed pass")
		t.expect_true(bool(state.get_ufo(ufo_id).get("engaged", false)), "UFO remains engaged while fighters hold contact")

	t.expect_true(sim.has_method("return_fighter_to_base"), "GeoscapeSim exposes return_fighter_to_base()")
	if sim.has_method("return_fighter_to_base"):
		sim.call("return_fighter_to_base", str(state.fighters[0]["id"]))
		t.expect_eq(str(state.fighters[0]["status"]), "returning", "Returned fighter heads back to base")
		t.expect_eq(str(state.fighters[1]["status"]), "engaged", "Other engaged fighter stays on UFO")

	# 6. Destroying/crashing UFO returns all remaining engaged fighters to base
	var win_rng := _find_rng_for_roll_in_range(1, 10)
	var win_sim := GeoscapeSim.new(state, game_data, win_rng)
	var win_res: Dictionary = win_sim.resolve_fighter_interception(
		str(state.fighters[1]["id"]),
		ufo_id,
		"overcharge_laser"
	)
	t.expect_true(bool(win_res.get("ufo_removed", false)), "Winning pass removes UFO")
	t.expect_eq(str(state.fighters[1]["status"]), "returning", "Winning fighter returns to base")


func _test_base_manager_polish(t: TestContext, game_data: Node) -> void:
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)
	var sim := GeoscapeSim.new(state, game_data)
	sim.auto_spawning_enabled = false

	# 1. Multi-item workshop manufacturing deducts qty * cost
	state.researched_tech_ids.append("plasma_containment")
	state.credits = 5000
	state.resources["steelite"] = 50
	state.resources["volt_cells"] = 50
	state.resources["titan_alloy"] = 50
	state.resources["xeno_shell"] = 50
	state.resources["plasma_core"] = 50
	var cr_before: int = state.credits
	var m_res: Dictionary = ops.start_manufacturing(state, "plasma_grenade_pack", 3, 2)
	t.expect_true(bool(m_res.get("ok", false)), "Multi-qty (3) workshop order succeeds")
	if bool(m_res.get("ok", false)):
		var item: Dictionary = game_data.call("get_manufacturable", "plasma_grenade_pack") as Dictionary
		var cost: Dictionary = item.get("cost", {}) as Dictionary
		var expected_cr: int = int(cost.get("credits", 0)) * 3
		t.expect_eq(cr_before - state.credits, expected_cr, "Multi-qty order deducts 3x Credits upfront")
		t.expect_eq(int(state.manufacturing_queue[0]["remaining_qty"]), 3, "Queued order tracks remaining_qty = 3")

	# 2. Soldier healed in medbay automatically returns to pre_medbay_assignment
	var hq: Dictionary = state.get_base("base_hq")
	var facs: Array = hq["facilities"] as Array
	if not facs.has("medbay"):
		facs.append("medbay")
	if not facs.has("training_gym"):
		facs.append("training_gym")

	var rex: Dictionary = state.get_soldier("rex")
	rex["hp"] = int(rex["max_hp"]) - 2
	roster.set_soldier_assignment(state, rex, "training_gym")
	roster.set_soldier_assignment(state, rex, "medbay")
	t.expect_eq(str(rex["assignment"]), "medbay", "Wounded Rex enters medbay")

	var nova: Dictionary = state.get_soldier("nova")
	nova["hp"] = int(nova["max_hp"]) - 2
	roster.set_soldier_assignment(state, nova, "duty")
	roster.set_soldier_assignment(state, nova, "medbay")

	var healed_evs: Array[Dictionary] = sim.advance_hours(3.0)
	t.expect_eq(int(rex["hp"]), int(rex["max_hp"]), "Rex heals to full HP in medbay")
	t.expect_eq(str(rex["assignment"]), "training_gym", "Healed Rex returns to training_gym automatically")
	t.expect_eq(str(nova["assignment"]), "duty", "Healed Nova returns to duty automatically")
	var found_healed_ev: bool = false
	for ev: Dictionary in healed_evs:
		if str(ev.get("type", "")) == "soldier_healed":
			found_healed_ev = true
			break
	t.expect_true(found_healed_ev, "GeoscapeSim emits soldier_healed event when medbay finishes")

	# 3. ManufacturingScreen.format_cost_line shows ALL non-zero resources
	var packed: PackedScene = ResourceLoader.load(MFG_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "manufacturing_screen.tscn loads")
	if packed != null:
		var tree: SceneTree = Engine.get_main_loop() as SceneTree
		var mfg: Control = packed.instantiate() as Control
		tree.root.add_child(mfg)
		t.expect_true(mfg.has_method("format_cost_line"), "ManufacturingScreen exposes format_cost_line()")
		if mfg.has_method("format_cost_line"):
			var cost_line: String = str(mfg.call("format_cost_line", {
				"credits": 100,
				"steelite": 3,
				"volt_cells": 2,
				"star_crystal": 1,
			}, 12, 2))
			t.expect_true(cost_line.contains("200"), "format_cost_line scales Credits by qty (200)")
			t.expect_true(cost_line.contains("6"), "format_cost_line includes scaled steelite (6)")
			t.expect_true(cost_line.contains("4"), "format_cost_line includes scaled volt_cells (4)")
			t.expect_true(cost_line.contains("2"), "format_cost_line includes scaled star_crystal (2)")
			t.expect_true(cost_line.contains("12"), "format_cost_line includes hours (12)")
		tree.root.remove_child(mfg)
		mfg.free()


func _test_mission_consumables_and_persistence(t: TestContext, game_data: Node) -> void:
	# 1. Consumable skill grants +15 consumable_bonus
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var resolver := ChallengeResolver.new(game_data, rng)
	var brute: Dictionary = game_data.call("get_challenge", "bubble_shield_brute") as Dictionary
	var grenade: Dictionary = game_data.call("get_skill", "plasma_grenade") as Dictionary
	var soldier: Dictionary = {
		"id": "test_s",
		"name": "Tester",
		"gender": "m",
		"hp": 10,
		"max_hp": 10,
		"attributes": {"brawn": 6, "aim": 6, "reflex": 6, "tech": 6, "tactics": 6, "charm": 6},
		"equipped_skills": ["plasma_grenade"],
		"weapon_id": "",
		"armor_id": "",
		"mission_charges": {"plasma_grenade": 3},
	}
	var eval_grenade: Dictionary = resolver.evaluate_skill_for_challenge(soldier, grenade, brute, 0, "cadet")
	var bd: Dictionary = eval_grenade.get("breakdown", {}) as Dictionary
	t.expect_has_key(bd, "consumable_bonus", "Breakdown exposes consumable_bonus")
	t.expect_eq(int(bd.get("consumable_bonus", 0)), 6, "Consumable skill grants +6 consumable_bonus (no +15 double-dip)")

	# 2. Strict global storage enforcement: 0 stock = 0 charges (no free refills!)
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	state.storage.clear()
	var rex: Dictionary = state.get_soldier("rex")
	rex["mission_charges"] = {}
	var squad_empty: Array[Dictionary] = state.prepare_mission_squad(["rex"], game_data)
	t.expect_eq(
		int((squad_empty[0].get("mission_charges", {}) as Dictionary).get("plasma_grenade", -1)),
		0,
		"prepare_mission_squad grants 0 charges when global storage is 0 (no free charges)"
	)

	# 3. Stock of 2 grants 2 charges and deducts 2 from storage -> 0 left
	state.storage["plasma_grenade_pack"] = 2
	var squad_two: Array[Dictionary] = state.prepare_mission_squad(["rex"], game_data)
	t.expect_eq(
		int((squad_two[0].get("mission_charges", {}) as Dictionary).get("plasma_grenade", -1)),
		2,
		"prepare_mission_squad grants 2 charges when storage has 2"
	)
	t.expect_eq(int(state.storage.get("plasma_grenade_pack", -1)), 0, "Deducts 2 charges from global storage")

	# 4. Spend 1 charge in mission -> MissionSummary persists remaining_charges (1) back to RunState
	var mission_rex: Dictionary = squad_two[0]
	var ms := MissionSummary.new("landed_ufo", "cadet", 24, squad_two, {})
	var spent_outcome: Dictionary = {
		"executed": true,
		"success": true,
		"spent_charge": true,
		"xp_gained": 20,
		"credits_gained": 10,
		"resources_gained": {},
		"victory_path_deltas": {},
	}
	(mission_rex["mission_charges"] as Dictionary)["plasma_grenade"] = 1
	ms.record_attempt(mission_rex, brute, "alien_guard", spent_outcome)
	var summary: Dictionary = ms.finalize(MissionSummary.Outcome.VICTORY, squad_two)
	var sim := GeoscapeSim.new(state, game_data, rng)
	sim.apply_mission_summary(summary, "")

	var live_rex_charges: Dictionary = state.get_soldier("rex").get("mission_charges", {}) as Dictionary
	t.expect_eq(int(live_rex_charges.get("plasma_grenade", -1)), 1, "Live soldier retains 1 unspent charge after mission")

	# 5. Next mission with 5 in storage only pulls the missing 2 (1 + 2 = 3), leaving 3 in storage
	state.storage["plasma_grenade_pack"] = 5
	var squad_next: Array[Dictionary] = state.prepare_mission_squad(["rex"], game_data)
	t.expect_eq(
		int((squad_next[0].get("mission_charges", {}) as Dictionary).get("plasma_grenade", -1)),
		3,
		"Next mission tops soldier up to max 3 charges"
	)
	t.expect_eq(int(state.storage.get("plasma_grenade_pack", -1)), 3, "Only spent delta (2) deducted from storage (5 -> 3)")


func _find_rng_for_roll_in_range(min_roll: int, max_roll: int) -> RandomNumberGenerator:
	for seed_val: int in range(1, 5000):
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_val
		var r: int = rng.randi_range(1, 100)
		if r >= min_roll and r <= max_roll:
			var out := RandomNumberGenerator.new()
			out.seed = seed_val
			return out
	var fallback := RandomNumberGenerator.new()
	fallback.seed = 1
	return fallback
