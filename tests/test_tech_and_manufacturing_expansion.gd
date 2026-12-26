# res://tests/test_tech_and_manufacturing_expansion.gd
# Test-first QA suite for expanded Tech Tree (20), Manufacturables (34),
# Earth-Material Synthesis, combined Weapon+Armor bonuses, Fighter Plasma Torpedo,
# new global effects, and ManufacturingScreen UI smoke test across all 3 locales.
extends RefCounted

const MFG_SCENE_PATH: String = "res://scenes/base/manufacturing_screen.tscn"


func run(t: TestContext, game_data: Node) -> bool:
	_test_earth_material_synthesis(t, game_data)
	_test_expanded_weapons_and_armors(t, game_data)
	_test_new_global_effects(t, game_data)
	_test_base_manager_ui_expansion_smoke(t, game_data)
	return true


func _new_state(game_data: Node) -> RunState:
	var state := RunState.new()
	state.init_new_run("cadet", game_data)
	return state


func _has_manuf_id(list: Array, manuf_id: String) -> bool:
	for raw: Variant in list:
		if str((raw as Dictionary).get("id", "")) == manuf_id:
			return true
	return false


func _test_earth_material_synthesis(t: TestContext, game_data: Node) -> void:
	var state: RunState = _new_state(game_data)
	var ops := BaseOpsManager.new(game_data)

	t.expect_true(state.researched_tech_ids.is_empty(), "Fresh run starts with zero researched techs")
	var starter_list: Array = ops.get_unlocked_manufacturables(state)
	t.expect_true(_has_manuf_id(starter_list, "synth_steelite"), "synth_steelite is starter_unlocked at hour 0")
	t.expect_true(_has_manuf_id(starter_list, "synth_volt_cells"), "synth_volt_cells is starter_unlocked at hour 0")
	t.expect_false(_has_manuf_id(starter_list, "synth_titan_alloy"), "synth_titan_alloy is locked before advanced_terran_metallurgy")

	state.researched_tech_ids.append("advanced_terran_metallurgy")
	var unlocked_after: Array = ops.get_unlocked_manufacturables(state)
	t.expect_true(_has_manuf_id(unlocked_after, "synth_titan_alloy"), "synth_titan_alloy unlocks with advanced_terran_metallurgy")

	# Start synth_steelite: costs 80 Credits only, work_hours 6, yields +4 steelite directly into resources
	state.credits = 200
	var steelite_before: int = int(state.resources.get("steelite", 0))
	var volt_before: int = int(state.resources.get("volt_cells", 0))
	var start_res: Dictionary = ops.start_manufacturing(state, "synth_steelite", 1, 2)
	t.expect_true(bool(start_res.get("ok", false)), "start_manufacturing('synth_steelite') succeeds")
	t.expect_eq(state.credits, 120, "synth_steelite deducts 80 Credits only")
	t.expect_eq(int(state.resources.get("steelite", 0)), steelite_before, "synth_steelite deducts 0 steelite")
	t.expect_eq(int(state.resources.get("volt_cells", 0)), volt_before, "synth_steelite deducts 0 volt_cells")

	# 2 techs * 3.0 hrs = 6.0 work_hours -> completes batch
	var evs: Array[Dictionary] = ops.tick_manufacturing(state, 3.0)
	t.expect_eq(int(state.resources.get("steelite", 0)), steelite_before + 4, "synth_steelite delivers +4 directly into state.resources['steelite']")
	t.expect_eq(int(state.storage.get("synth_steelite", 0)), 0, "synth_steelite does NOT enter state.storage")
	var got_mat_event: bool = false
	for ev: Dictionary in evs:
		if str(ev.get("type", "")) == "manufacturing_completed" and str(ev.get("delivered_resource", "")) == "steelite" and int(ev.get("quantity", 0)) == 4:
			got_mat_event = true
	t.expect_true(got_mat_event, "manufacturing_completed event reports delivered_resource='steelite' and quantity=4")

	# Verify zero alien materials are manufacturable
	var manufs: Dictionary = game_data.get("manufacturables_by_id") as Dictionary
	var forbidden: Array[String] = ["xeno_shell", "star_crystal", "plasma_core"]
	var alien_mat_found: bool = false
	for raw_id: Variant in manufs:
		var m: Dictionary = manufs[raw_id] as Dictionary
		if str(m.get("category", "")) == "material":
			var yr: String = str((m.get("stats", {}) as Dictionary).get("yields_resource", ""))
			if forbidden.has(yr):
				alien_mat_found = true
	t.expect_false(alien_mat_found, "No category='material' manufacturable yields alien materials")


func _test_expanded_weapons_and_armors(t: TestContext, game_data: Node) -> void:
	var state: RunState = _new_state(game_data)
	var roster := RosterManager.new(game_data)
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var resolver := ChallengeResolver.new(game_data, rng)

	# 1. Combined weapon + armor tag bonus: holo_envoy_staff (+12) + ambassador_dress_armor (+8) = +20
	var envoy: Dictionary = {
		"id": "test_envoy",
		"name": "Luna",
		"gender": "f",
		"role": "envoy",
		"hp": 10,
		"max_hp": 10,
		"attributes": {"brawn": 4, "aim": 4, "reflex": 5, "tech": 6, "tactics": 8, "charm": 9},
		"equipped_skills": ["friendly_wave", "power_breach"],
		"weapon_id": "holo_envoy_staff",
		"armor_id": "ambassador_dress_armor",
		"mission_charges": {},
	}
	var ch_bot: Dictionary = game_data.call("get_challenge", "curious_alien_botanist") as Dictionary
	var sk_wave: Dictionary = game_data.call("get_skill", "friendly_wave") as Dictionary
	var sk_breach: Dictionary = game_data.call("get_skill", "power_breach") as Dictionary
	var eval_match: Dictionary = resolver.evaluate_skill_for_challenge(envoy, sk_wave, ch_bot, 0, "cadet")
	var eval_miss: Dictionary = resolver.evaluate_skill_for_challenge(envoy, sk_breach, ch_bot, 0, "cadet")
	t.expect_eq(int((eval_match.get("breakdown", {}) as Dictionary).get("gear_bonus", -1)), 20, "holo_envoy_staff (+12) + ambassador_dress_armor (+8) sum to +20 gear_bonus on friendly_wave")
	t.expect_eq(int((eval_miss.get("breakdown", {}) as Dictionary).get("gear_bonus", -1)), 0, "non-matching tags receive 0 gear_bonus on power_breach")

	# 2. xeno_carapace_juggernaut: +8 max_hp and -2 fail damage reduction (clamped to min 1)
	# (Rex starts with xeno_vest +4 max_hp, so unequip first to verify exact +8 bonus)
	var rex: Dictionary = state.get_soldier("rex")
	roster.equip_soldier_armor(state, rex, "")
	var rex_max_unarmored: int = int(rex["max_hp"])
	state.storage["xeno_carapace_juggernaut"] = 1
	var eq_res: Dictionary = roster.equip_soldier_armor(state, rex, "xeno_carapace_juggernaut")
	t.expect_true(bool(eq_res.get("ok", false)), "equip_soldier_armor succeeds for xeno_carapace_juggernaut")
	t.expect_eq(int(rex["max_hp"]), rex_max_unarmored + 8, "xeno_carapace_juggernaut grants +8 max_hp")

	# Force a guaranteed fail roll using a fresh resolver whose RNG rolls > 98
	var fail_rng := RandomNumberGenerator.new()
	var fail_seed: int = 1
	for s: int in range(1, 5000):
		fail_rng.seed = s
		if fail_rng.randi_range(1, 100) == 100:
			fail_seed = s
			break
	fail_rng.seed = fail_seed
	var fail_resolver := ChallengeResolver.new(game_data, fail_rng)

	var rex_copy: Dictionary = rex.duplicate(true)
	rex_copy["hp"] = 12
	var ch3: Dictionary = {"id": "mock3", "base_difficulty": 50, "fail_hp_damage": 3, "approaches": []}
	var out3: Dictionary = fail_resolver.resolve_attempt(rex_copy, sk_breach, ch3, 0, "cadet")
	t.expect_false(bool(out3.get("success", true)), "Forced roll 100 fails mock3")
	t.expect_eq(int(out3.get("damage_taken", -1)), 1, "xeno_carapace_juggernaut reduces 3 fail dmg to 1")

	fail_rng.seed = fail_seed
	var rex_copy2: Dictionary = rex.duplicate(true)
	rex_copy2["hp"] = 12
	var ch2: Dictionary = {"id": "mock2", "base_difficulty": 50, "fail_hp_damage": 2, "approaches": []}
	var out2: Dictionary = fail_resolver.resolve_attempt(rex_copy2, sk_breach, ch2, 0, "cadet")
	t.expect_eq(int(out2.get("damage_taken", -1)), 1, "xeno_carapace_juggernaut still clamps 2 - 2 fail dmg to min 1")

	# 3. fighter_plasma_torpedo boosts gunnery (+16) and crash_land_chance (+10)
	var ir_rng := RandomNumberGenerator.new()
	ir_rng.seed = 77
	var ir := InterceptionResolver.new(game_data, ir_rng)
	var pilot: Dictionary = {"attributes": {"gunnery": 8, "evasion": 8, "systems": 8}, "knocked_out_for_run": false}
	var ufo: Dictionary = {"tier": 2, "ufo_type": "harvester_barge"}
	var f_plain: Dictionary = {"hp": 10, "max_hp": 10, "status": "ready", "upgrades": []}
	var f_torp: Dictionary = {"hp": 10, "max_hp": 10, "status": "ready", "upgrades": ["fighter_plasma_torpedo"]}
	var skill_def: Dictionary = InterceptionResolver.PILOT_SKILL_DEFS[0] # overcharge_laser (gunnery)
	var ev_plain: Dictionary = ir.evaluate_interception_skill(pilot, f_plain, ufo, skill_def, "cadet")
	var ev_torp: Dictionary = ir.evaluate_interception_skill(pilot, f_torp, ufo, skill_def, "cadet")
	t.expect_eq(
		int(ev_torp["success_chance"]) - int(ev_plain["success_chance"]),
		16,
		"fighter_plasma_torpedo adds +16 to overcharge_laser success_chance"
	)
	t.expect_true(
		int(ev_torp["crash_land_chance"]) > int(ev_plain["crash_land_chance"]),
		"fighter_plasma_torpedo raises crash_land_chance"
	)


func _test_new_global_effects(t: TestContext, game_data: Node) -> void:
	# 1. workshop_speed_plus_15_pct
	var s_base: RunState = _new_state(game_data)
	var s_fast: RunState = _new_state(game_data)
	var ops := BaseOpsManager.new(game_data)
	s_base.researched_tech_ids.append("terran_field_gadgets")
	s_fast.researched_tech_ids.append("terran_field_gadgets")
	s_fast.active_global_effects.append("workshop_speed_plus_15_pct")
	ops.start_manufacturing(s_base, "flash_dash_pack", 1, 1) # work_hours = 10
	ops.start_manufacturing(s_fast, "flash_dash_pack", 1, 1) # work_hours = 10
	var ev_b: Array[Dictionary] = ops.tick_manufacturing(s_base, 9.0)
	var ev_f: Array[Dictionary] = ops.tick_manufacturing(s_fast, 9.0)
	t.expect_eq(ev_b.size(), 0, "Baseline 1 tech * 9h < 10h does not finish")
	t.expect_eq(ev_f.size(), 1, "workshop_speed_plus_15_pct finishes 10h order in 9h (10.35h)")

	# 2. medbay_heal_rate_plus_25_pct (medbay assigned: 1.5 -> 1.875/hr; over 4h: 6 vs 7 HP)
	var r_base: RunState = _new_state(game_data)
	var r_med: RunState = _new_state(game_data)
	r_med.active_global_effects.append("medbay_heal_rate_plus_25_pct")
	var rng1 := RandomNumberGenerator.new()
	rng1.seed = 10
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 10
	var sim_b := GeoscapeSim.new(r_base, game_data, rng1)
	var sim_m := GeoscapeSim.new(r_med, game_data, rng2)
	sim_b.auto_spawning_enabled = false
	sim_m.auto_spawning_enabled = false
	(r_base.get_base("base_hq")["facilities"] as Array).append("medbay")
	(r_med.get_base("base_hq")["facilities"] as Array).append("medbay")
	var sb: Dictionary = r_base.get_soldier("rex")
	var sm: Dictionary = r_med.get_soldier("rex")
	sb["hp"] = 1
	sb["max_hp"] = 12
	sb["assignment"] = "medbay"
	sm["hp"] = 1
	sm["max_hp"] = 12
	sm["assignment"] = "medbay"
	sim_b.advance_hours(4.0)
	sim_m.advance_hours(4.0)
	t.expect_true(int(sm["hp"]) > int(sb["hp"]), "medbay_heal_rate_plus_25_pct heals more HP over 4h (%d vs %d)" % [int(sm["hp"]), int(sb["hp"])])

	# 3. fighter_repair_rate_plus_30_pct (0.5 -> 0.65/hr; over 10h: +5 vs +6 HP)
	var fb: Dictionary = r_base.get_fighter("fighter_1")
	var fm: Dictionary = r_med.get_fighter("fighter_1")
	r_med.active_global_effects.append("fighter_repair_rate_plus_30_pct")
	fb["hp"] = 2
	fb["max_hp"] = 10
	fm["hp"] = 2
	fm["max_hp"] = 10
	sim_b.advance_hours(10.0)
	sim_m.advance_hours(10.0)
	t.expect_true(int(fm["hp"]) > int(fb["hp"]), "fighter_repair_rate_plus_30_pct repairs more HP over 10h (%d vs %d)" % [int(fm["hp"]), int(fb["hp"])])

	# 4. interception_evasion_plus_10_pct
	var ir := InterceptionResolver.new(game_data, rng1)
	var pilot: Dictionary = {"attributes": {"gunnery": 8, "evasion": 8, "systems": 8}, "knocked_out_for_run": false}
	var fighter: Dictionary = {"hp": 10, "max_hp": 10, "status": "ready", "upgrades": []}
	var ufo: Dictionary = {"tier": 2, "ufo_type": "harvester_barge"}
	var skill_def: Dictionary = InterceptionResolver.PILOT_SKILL_DEFS[1] # barrel_roll_strike
	var ev0: Dictionary = ir.evaluate_interception_skill(pilot, fighter, ufo, skill_def, "cadet", [])
	var ev10: Dictionary = ir.evaluate_interception_skill(pilot, fighter, ufo, skill_def, "cadet", ["interception_evasion_plus_10_pct"])
	t.expect_eq(
		int(ev10["success_chance"]) - int(ev0["success_chance"]),
		10,
		"interception_evasion_plus_10_pct adds +10 to interception success_chance"
	)


func _test_base_manager_ui_expansion_smoke(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "en"

	var state: RunState = _new_state(game_data)
	state.researched_tech_ids.append("ballistic_precision_optics")
	state.researched_tech_ids.append("advanced_terran_metallurgy")
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)

	var packed: PackedScene = ResourceLoader.load(MFG_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "ManufacturingScreen loads cleanly")
	if packed == null:
		return
	var screen: Control = packed.instantiate() as Control
	tree.root.add_child(screen)
	screen.call("setup_screen", state, ops, roster, "base_hq")

	for locale_code: String in ["default", "en", "cs"]:
		if loc != null:
			loc.call("set_locale", locale_code)
		t.expect_true(screen.has_method("get_workshop_section_titles"), "ManufacturingScreen exposes get_workshop_section_titles() in '%s'" % locale_code)
		if screen.has_method("get_workshop_section_titles"):
			var titles: Array = screen.call("get_workshop_section_titles") as Array
			t.expect_true(titles.size() >= 1, "Workshop renders Earth Materials section header in '%s'" % locale_code)

	if loc != null:
		loc.call("set_locale", prev_loc)
	tree.root.remove_child(screen)
	screen.free()
