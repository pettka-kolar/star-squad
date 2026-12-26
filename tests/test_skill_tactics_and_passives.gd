# res://tests/test_skill_tactics_and_passives.gd
# Test-first QA suite for GDD v1.4 Tactical Skill System Upgrade:
#   - 4 tiers: basic (cd 0), advanced (cd 2-3), consumable (cd 0, above advanced), passive (cd 0)
#   - Prominent Counters (+15) for mission challenges & UFO interceptions
#   - All 8 soldier passives (KO disables auras!) & 3 pilot passives
#   - Class color-coding (#E63946, #3A86FF, #00D4FF, #9B5DE5) & legacy save hydration
#   - Headless UI smoke across default/en/cs & non-shifting button invariants
extends RefCounted


func run(t: TestContext, game_data: Node) -> bool:
	_test_data_schema_and_tier_hierarchy(t, game_data)
	_test_cooldowns_and_consumables(t, game_data)
	_test_prominent_counters(t, game_data)
	_test_soldier_passives_and_ko(t, game_data)
	_test_pilot_skills_passives_and_cooldowns(t, game_data)
	_test_class_colors_and_legacy_saves(t, game_data)
	_test_ui_smoke(t, game_data)
	return true


func _test_data_schema_and_tier_hierarchy(t: TestContext, game_data: Node) -> void:
	t.expect_true(bool(game_data.call("load_all_data")), "GameData.load_all_data() succeeds for v1.4")
	var skills: Dictionary = game_data.get("skills_by_id") as Dictionary
	t.expect_eq(skills.size(), 35, "35 soldier skills loaded (34 + seismic_slam)")

	t.expect_true(game_data.has_method("get_all_pilot_skills"), "GameData exposes get_all_pilot_skills()")
	var pilot_skills: Array = game_data.call("get_all_pilot_skills") as Array if game_data.has_method("get_all_pilot_skills") else []
	t.expect_eq(pilot_skills.size(), 11, "11 pilot skills loaded")

	var manufs: Dictionary = game_data.get("manufacturables_by_id") as Dictionary
	t.expect_eq(manufs.size(), 50, "50 manufacturables loaded (49 + craft_squad_transport)")

	var by_role_tier: Dictionary = {}
	var bad_tiers: int = 0
	var bad_cd: int = 0
	for raw_sid: Variant in skills:
		var sk: Dictionary = skills[raw_sid] as Dictionary
		var tier: String = str(sk.get("skill_tier", ""))
		var role_aff: String = str(sk.get("role_affinity", ""))
		var cd: int = int(sk.get("cooldown", -1))
		if not ["basic", "advanced", "consumable", "passive"].has(tier):
			bad_tiers += 1
			continue
		if tier in ["basic", "consumable", "passive"] and cd != 0:
			bad_cd += 1
		if tier == "advanced" and cd < 2:
			bad_cd += 1
		var key: String = "%s:%s" % [role_aff, tier]
		if not by_role_tier.has(key):
			by_role_tier[key] = []
		(by_role_tier[key] as Array).append(int(sk.get("skill_bonus", 0)))

	t.expect_eq(bad_tiers, 0, "All 35 soldier skills have valid skill_tier")
	t.expect_eq(bad_cd, 0, "All soldier skill cooldown rules match v1.4 invariants")

	# Strict hierarchy per role: min(consumable) > max(advanced) > max(basic)
	for role_id: String in ["assault", "sniper", "tech", "envoy"]:
		var basics: Array = by_role_tier.get(role_id + ":basic", []) as Array
		var advs: Array = by_role_tier.get(role_id + ":advanced", []) as Array
		var cons: Array = by_role_tier.get(role_id + ":consumable", []) as Array
		var passives: Array = by_role_tier.get(role_id + ":passive", []) as Array
		t.expect_true(basics.size() >= 1, "Role '%s' has basic skills" % role_id)
		t.expect_true(advs.size() >= 1, "Role '%s' has advanced skills" % role_id)
		t.expect_true(cons.size() >= 1, "Role '%s' has consumable skills" % role_id)
		t.expect_eq(passives.size(), 2, "Role '%s' has 2 passive skills" % role_id)
		if not basics.is_empty() and not advs.is_empty() and not cons.is_empty():
			var max_b: int = int(basics.max())
			var min_a: int = int(advs.min())
			var max_a: int = int(advs.max())
			var min_c: int = int(cons.min())
			t.expect_true(min_a > max_b, "Role '%s': advanced min (%d) > basic max (%d)" % [role_id, min_a, max_b])
			t.expect_true(min_c > max_a, "Role '%s': consumable min (%d) > advanced max (%d)" % [role_id, min_c, max_a])


func _test_cooldowns_and_consumables(t: TestContext, game_data: Node) -> void:
	var win_rng := _find_rng_for_roll(1, 10)
	var resolver := ChallengeResolver.new(game_data, win_rng)
	var brute: Dictionary = game_data.call("get_challenge", "bubble_shield_brute") as Dictionary
	var basic_sk: Dictionary = game_data.call("get_skill", "power_breach") as Dictionary
	var adv_sk: Dictionary = game_data.call("get_skill", "thunder_charge") as Dictionary
	var cons_sk: Dictionary = game_data.call("get_skill", "plasma_grenade") as Dictionary

	t.expect_false(adv_sk.is_empty(), "New advanced skill thunder_charge exists")
	if adv_sk.is_empty():
		return

	var rex: Dictionary = _make_soldier(
		"rex", "assault",
		{"brawn": 12, "aim": 8, "reflex": 10, "tech": 6, "tactics": 6, "charm": 4},
		["power_breach", "thunder_charge", "plasma_grenade"],
		[],
		{"plasma_grenade": 3}
	)
	var squad: Array = [rex]
	var ms: Dictionary = {}

	# Basic & consumable usable with 0 cooldown
	var r_b1: Dictionary = resolver.resolve_attempt(rex, basic_sk, brute, 0, "cadet", [], squad, ms)
	t.expect_true(bool(r_b1.get("executed", false)), "Basic skill executes cleanly")
	var ev_b2: Dictionary = resolver.evaluate_skill_for_challenge(rex, basic_sk, brute, 0, "cadet", squad, ms)
	t.expect_eq(int(ev_b2.get("cooldown_remaining", -1)), 0, "Basic skill has 0 cooldown after use")
	t.expect_true(bool(ev_b2.get("can_use", false)), "Basic skill usable on consecutive tiles")

	var r_c1: Dictionary = resolver.resolve_attempt(rex, cons_sk, brute, 0, "cadet", [], squad, ms)
	t.expect_true(bool(r_c1.get("executed", false)), "Consumable executes cleanly")
	var ev_c2: Dictionary = resolver.evaluate_skill_for_challenge(rex, cons_sk, brute, 0, "cadet", squad, ms)
	t.expect_eq(int(ev_c2.get("cooldown_remaining", -1)), 0, "Consumable has 0 cooldown after use")
	t.expect_eq(int(ev_c2.get("charges_remaining", -1)), 2, "Consumable decrements 3 -> 2 charges")
	t.expect_true(bool(ev_c2.get("can_use", false)), "Consumable remains usable consecutively")

	# Advanced skill enters cooldown (2) and blocks immediate reuse
	var r_a1: Dictionary = resolver.resolve_attempt(rex, adv_sk, brute, 0, "cadet", [], squad, ms)
	t.expect_true(bool(r_a1.get("executed", false)), "Advanced skill thunder_charge executes cleanly")
	var ev_a_cd: Dictionary = resolver.evaluate_skill_for_challenge(rex, adv_sk, brute, 0, "cadet", squad, ms)
	t.expect_eq(int(ev_a_cd.get("cooldown_remaining", -1)), 2, "thunder_charge enters cooldown=2 (does not self-tick)")
	t.expect_false(bool(ev_a_cd.get("can_use", true)), "thunder_charge blocked while on cooldown")
	t.expect_eq(str(ev_a_cd.get("unavailable_reason_code", "")), "on_cooldown", "reason code is 'on_cooldown'")

	# 1st subsequent cleared tile ticks 2 -> 1
	resolver.resolve_attempt(rex, basic_sk, brute, 0, "cadet", [], squad, ms)
	var ev_a_1: Dictionary = resolver.evaluate_skill_for_challenge(rex, adv_sk, brute, 0, "cadet", squad, ms)
	t.expect_eq(int(ev_a_1.get("cooldown_remaining", -1)), 1, "1st subsequent clear ticks cooldown 2 -> 1")
	t.expect_false(bool(ev_a_1.get("can_use", true)), "thunder_charge still blocked at cd=1")

	# 2nd subsequent cleared tile ticks 1 -> 0 -> ready!
	resolver.resolve_attempt(rex, basic_sk, brute, 0, "cadet", [], squad, ms)
	var ev_a_0: Dictionary = resolver.evaluate_skill_for_challenge(rex, adv_sk, brute, 0, "cadet", squad, ms)
	t.expect_eq(int(ev_a_0.get("cooldown_remaining", -1)), 0, "2nd subsequent clear ticks cooldown 1 -> 0")
	t.expect_true(bool(ev_a_0.get("can_use", false)), "thunder_charge unlocks when cooldown hits 0")

	# Sort order check: Consumable -> Advanced -> Basic
	var sorted_previews: Array[Dictionary] = resolver.evaluate_soldier_skills(rex, brute, 0, "cadet", squad, ms)
	if sorted_previews.size() == 3:
		t.expect_eq(str(sorted_previews[0].get("skill_tier", "")), "consumable", "Preview 0 is consumable")
		t.expect_eq(str(sorted_previews[1].get("skill_tier", "")), "advanced", "Preview 1 is advanced")
		t.expect_eq(str(sorted_previews[2].get("skill_tier", "")), "basic", "Preview 2 is basic")


func _test_prominent_counters(t: TestContext, game_data: Node) -> void:
	var resolver := ChallengeResolver.new(game_data)
	var drone: Dictionary = game_data.call("get_challenge", "zippy_ambush_drone") as Dictionary
	var pinpoint: Dictionary = game_data.call("get_skill", "pinpoint_shot") as Dictionary
	var power_breach: Dictionary = game_data.call("get_skill", "power_breach") as Dictionary
	var soldier: Dictionary = _make_soldier(
		"s1", "sniper",
		{"brawn": 8, "aim": 8, "reflex": 8, "tech": 8, "tactics": 8, "charm": 8},
		["pinpoint_shot", "power_breach"],
		[],
		{}
	)

	var ev_counter: Dictionary = resolver.evaluate_skill_for_challenge(soldier, pinpoint, drone, 0, "cadet", [soldier], {})
	var ev_non: Dictionary = resolver.evaluate_skill_for_challenge(soldier, power_breach, drone, 0, "cadet", [soldier], {})
	t.expect_true(bool(ev_counter.get("is_prominent_counter", false)), "pinpoint_shot triggers Prominent Counter vs zippy_ambush_drone")
	t.expect_eq(int(ev_counter.get("prominent_bonus", 0)), 15, "Prominent Counter grants +15 bonus")
	t.expect_false(bool(ev_non.get("is_prominent_counter", true)), "power_breach is NOT a Prominent Counter vs zippy_ambush_drone")
	t.expect_true(int(ev_counter["chance"]) > int(ev_non["chance"]), "Prominent Counter yields higher odds than non-counter basic skill")


func _test_soldier_passives_and_ko(t: TestContext, game_data: Node) -> void:
	var resolver := ChallengeResolver.new(game_data)
	var brute: Dictionary = game_data.call("get_challenge", "bubble_shield_brute") as Dictionary
	var turret: Dictionary = game_data.call("get_challenge", "zapper_sentry_turret") as Dictionary
	var botanist: Dictionary = game_data.call("get_challenge", "curious_alien_botanist") as Dictionary
	var core: Dictionary = game_data.call("get_challenge", "ufo_command_bridge") as Dictionary

	var power_breach: Dictionary = game_data.call("get_skill", "power_breach") as Dictionary
	var friendly_wave: Dictionary = game_data.call("get_skill", "friendly_wave") as Dictionary
	var quick_hack: Dictionary = game_data.call("get_skill", "quick_hack") as Dictionary

	# 1. inspiring_comms (+5 all allies) & overwatch_spotter (+6 on combat/agility) + KO disables
	var rex: Dictionary = _make_soldier("rex", "assault", {"brawn": 6, "aim": 6, "reflex": 6, "tech": 6, "tactics": 6, "charm": 6}, ["power_breach"], ["vanguard_cover", "breach_momentum"])
	var nova: Dictionary = _make_soldier("nova", "sniper", {"brawn": 6, "aim": 6, "reflex": 6, "tech": 6, "tactics": 6, "charm": 6}, ["pinpoint_shot"], ["overwatch_spotter", "weakpoint_callouts"])
	var pip: Dictionary = _make_soldier("pip", "envoy", {"brawn": 6, "aim": 6, "reflex": 6, "tech": 6, "tactics": 6, "charm": 6}, ["friendly_wave", "quick_hack"], ["inspiring_comms", "calm_under_fire"])
	var squad: Array = [rex, nova, pip]

	var ev_with_allies: Dictionary = resolver.evaluate_skill_for_challenge(rex, power_breach, brute, 0, "commander", squad, {})
	t.expect_eq(int(ev_with_allies.get("passive_chance_bonus", 0)), 11, "Rex gets +5 inspiring_comms + +6 overwatch_spotter = +11")
	t.expect_true((ev_with_allies.get("passive_sources", []) as Array).size() >= 2, "passive_sources names contributing allies")

	# KO pip -> inspiring_comms stops applying immediately
	pip["hp"] = 0
	var ev_pip_ko: Dictionary = resolver.evaluate_skill_for_challenge(rex, power_breach, brute, 0, "commander", squad, {})
	t.expect_eq(int(ev_pip_ko.get("passive_chance_bonus", 0)), 6, "KO'd Pip stops granting inspiring_comms (+6 remains from Nova)")
	pip["hp"] = 10

	# 2. vanguard_cover (-1 fail HP dmg on other soldiers, min 1)
	var fail_rng := _find_rng_for_roll(90, 100)
	var fail_res := ChallengeResolver.new(game_data, fail_rng)
	var f_out: Dictionary = fail_res.resolve_attempt(pip, quick_hack, brute, 0, "legend", [], squad, {})
	# brute fail_hp_damage = 4, vanguard_cover = -1 -> 3
	t.expect_eq(int(f_out.get("damage_taken", 0)), 3, "vanguard_cover reduces Pip's fail dmg from 4 to 3")

	# 3. weakpoint_callouts (Analyzed retry +10 -> +15)
	var ev_retry: Dictionary = resolver.evaluate_skill_for_challenge(rex, power_breach, brute, 1, "commander", squad, {})
	t.expect_eq(int((ev_retry.get("breakdown", {}) as Dictionary).get("analyzed_bonus", 0)), 15, "weakpoint_callouts upgrades Analyzed retry +10 -> +15")

	# 4. breach_momentum (+8 to next ally attempt after Rex clears)
	var win_rng := _find_rng_for_roll(1, 10)
	var win_res := ChallengeResolver.new(game_data, win_rng)
	var ms_mom: Dictionary = {}
	win_res.resolve_attempt(rex, power_breach, turret, 0, "cadet", [], squad, ms_mom)
	t.expect_eq(int(ms_mom.get("momentum_bonus", 0)), 8, "Rex clear with breach_momentum sets momentum_bonus = 8")
	var ev_mom: Dictionary = resolver.evaluate_skill_for_challenge(pip, quick_hack, turret, 0, "cadet", squad, ms_mom)
	t.expect_true(int(ev_mom.get("passive_chance_bonus", 0)) >= 8, "Next ally sees +8 momentum bonus in passive_chance_bonus")
	# Consumed after ally attempts
	win_res.resolve_attempt(pip, quick_hack, turret, 0, "cadet", [], squad, ms_mom)
	t.expect_eq(int(ms_mom.get("momentum_bonus", -1)), 0, "momentum_bonus consumed after next ally attempt")

	# 5. field_capacitors (first ally fail -2 once + extra CD tick on clear)
	var tech_sup: Dictionary = _make_soldier("tech_s", "tech", {"brawn": 6, "aim": 6, "reflex": 6, "tech": 8, "tactics": 8, "charm": 6}, ["quick_hack"], ["tactical_uplink", "field_capacitors"])
	var squad2: Array = [rex, tech_sup]
	var ms_fc: Dictionary = {}
	var fail_fc1: Dictionary = fail_res.resolve_attempt(rex, power_breach, brute, 0, "legend", [], squad2, ms_fc)
	t.expect_eq(int(fail_fc1.get("damage_taken", 0)), 2, "field_capacitors reduces first ally fail dmg 4 -> 2")
	var fail_fc2: Dictionary = fail_res.resolve_attempt(rex, power_breach, brute, 1, "legend", [], squad2, ms_fc)
	t.expect_eq(int(fail_fc2.get("damage_taken", 0)), 4, "field_capacitors first-fail reduction triggers only once per mission")

	# Extra cooldown tick on clear
	var adv_sk: Dictionary = game_data.call("get_skill", "thunder_charge") as Dictionary
	win_res.resolve_attempt(rex, adv_sk, turret, 0, "cadet", [], squad2, ms_fc)
	# tech_sup clears -> rex cd ticks 1 (base) + 1 (field_capacitors) = 2 -> 0!
	win_res.resolve_attempt(tech_sup, quick_hack, turret, 0, "cadet", [], squad2, ms_fc)
	var ev_after_fc: Dictionary = resolver.evaluate_skill_for_challenge(rex, adv_sk, turret, 0, "cadet", squad2, ms_fc)
	t.expect_eq(int(ev_after_fc.get("cooldown_remaining", -1)), 0, "field_capacitors accelerates ally cooldown 2 -> 0 on clear")

	# 6. tactical_uplink (+6 on tech approach or objective) & calm_under_fire (-1 on diplomacy/contact_zone/objective)
	var ev_uplink: Dictionary = resolver.evaluate_skill_for_challenge(rex, quick_hack, core, 0, "commander", [rex, tech_sup], {})
	t.expect_eq(int(ev_uplink.get("passive_chance_bonus", 0)), 6, "tactical_uplink grants +6 to allies on objective hex")
	rex["hp"] = 10
	var calm_rng := _find_rng_for_roll(99, 100)
	var calm_res := ChallengeResolver.new(game_data, calm_rng)
	var fail_calm: Dictionary = calm_res.resolve_attempt(rex, friendly_wave, botanist, 0, "legend", [], [rex, pip], {})
	t.expect_eq(int(fail_calm.get("damage_taken", 0)), 1, "calm_under_fire reduces botanist fail dmg 2 -> 1 (clamped min 1)")


func _test_pilot_skills_passives_and_cooldowns(t: TestContext, game_data: Node) -> void:
	var rng := _find_rng_for_roll(1, 15)
	var ir := InterceptionResolver.new(game_data, rng)
	var ufo_harv: Dictionary = {"id": "u1", "ufo_class_id": "ufo_harvester", "tier": 2}
	var fighter: Dictionary = {"id": "f1", "hull_id": "sky_dart_mk1", "hp": 10, "max_hp": 10, "upgrades": [], "status": "ready"}
	var pilot: Dictionary = {
		"id": "vega",
		"name": "Vega",
		"gender": "f",
		"xp": 500,
		"attributes": {"gunnery": 10, "evasion": 9, "systems": 8},
		"unlocked_skills": ["pilot_laser_burst", "pilot_overcharge_barrage", "pilot_seeker_salvo", "pilot_wingman_sync"],
		"equipped_skills": ["pilot_laser_burst", "pilot_overcharge_barrage", "pilot_seeker_salvo"],
		"equipped_passives": ["pilot_wingman_sync", "pilot_defensive_flying", "pilot_precision_salvager"],
		"sortie_charges": {"pilot_seeker_salvo": 3},
		"interception_cooldowns": {},
		"knocked_out_for_run": false,
	}

	var prev_solo: Array[Dictionary] = ir.evaluate_pilot_skills(pilot, fighter, ufo_harv, "cadet", [], 0)
	var prev_wing: Array[Dictionary] = ir.evaluate_pilot_skills(pilot, fighter, ufo_harv, "cadet", [], 1)
	t.expect_eq(str(prev_solo[0].get("skill_tier", "")), "consumable", "Pilot preview sorted consumable first")
	t.expect_eq(str(prev_solo[1].get("skill_tier", "")), "advanced", "Pilot preview sorted advanced second")
	t.expect_eq(str(prev_solo[2].get("skill_tier", "")), "basic", "Pilot preview sorted basic third")

	# Wingman sync (+12 when wingman_count > 0)
	t.expect_eq(
		int(prev_wing[2]["success_chance"]) - int(prev_solo[2]["success_chance"]),
		12,
		"pilot_wingman_sync adds +12% when wingman_count > 0"
	)

	# Prominent Counter against ufo_harvester (emp_disable / precision_strike)
	var ufo_raider: Dictionary = {"id": "u2", "ufo_class_id": "ufo_raider", "tier": 3}
	var prev_raider: Array[Dictionary] = ir.evaluate_pilot_skills(pilot, fighter, ufo_raider, "cadet", [], 0)
	t.expect_true(bool(prev_raider[0].get("is_prominent_counter", false)), "pilot_seeker_salvo is Prominent Counter vs ufo_raider")

	# Defensive flying reduces fail damage by 1 (min 1)
	var p_no_def: Dictionary = pilot.duplicate(true)
	p_no_def["equipped_passives"] = []
	var prev_no_def: Array[Dictionary] = ir.evaluate_pilot_skills(p_no_def, fighter, ufo_harv, "cadet", [], 0)
	t.expect_eq(
		int(prev_solo[2]["fail_damage_preview"]),
		maxi(1, int(prev_no_def[2]["fail_damage_preview"]) - 1),
		"pilot_defensive_flying reduces fail damage by 1"
	)

	# Seeker salvo spends charge with 0 cooldown
	var r_salvo: Dictionary = ir.resolve_interception(pilot, fighter, ufo_raider, "pilot_seeker_salvo", "cadet", [], 0)
	t.expect_true(bool(r_salvo.get("executed", false)), "pilot_seeker_salvo executes cleanly")
	t.expect_eq(int((pilot["sortie_charges"] as Dictionary).get("pilot_seeker_salvo", -1)), 2, "pilot_seeker_salvo decrements charge 3 -> 2")
	t.expect_eq(int((pilot["interception_cooldowns"] as Dictionary).get("pilot_seeker_salvo", 0)), 0, "Consumable ordnance has 0 cooldown")

	# Overcharge barrage enters cooldown=2 and ticks down on subsequent pass
	var r_adv: Dictionary = ir.resolve_interception(pilot, fighter, ufo_raider, "pilot_overcharge_barrage", "cadet", [], 0)
	t.expect_true(bool(r_adv.get("executed", false)), "pilot_overcharge_barrage executes cleanly")
	t.expect_eq(int((pilot["interception_cooldowns"] as Dictionary).get("pilot_overcharge_barrage", 0)), 2, "pilot_overcharge_barrage enters cooldown=2")
	ir.resolve_interception(pilot, fighter, ufo_raider, "pilot_laser_burst", "cadet", [], 0)
	t.expect_eq(int((pilot["interception_cooldowns"] as Dictionary).get("pilot_overcharge_barrage", 0)), 1, "Subsequent pass ticks pilot cooldown 2 -> 1")


func _test_class_colors_and_legacy_saves(t: TestContext, game_data: Node) -> void:
	var expected: Dictionary = {
		"assault": Color.html("#E63946"),
		"sniper": Color.html("#3A86FF"),
		"tech": Color.html("#00D4FF"),
		"envoy": Color.html("#9B5DE5"),
	}
	for rid: String in expected:
		var got: Color = AssetLibrary.get_role_color(rid)
		t.expect_true(got.is_equal_approx(expected[rid]), "AssetLibrary.get_role_color('%s') matches palette" % rid)

	# Legacy save hydration
	var legacy_save: Dictionary = {
		"difficulty_tier": "cadet",
		"soldiers": [
			{"id": "rex", "name": "Rex", "role": "assault", "hp": 10, "max_hp": 10, "attributes": {"brawn": 10}, "unlocked_skills": ["power_breach"], "equipped_skills": ["power_breach"]},
		],
		"pilots": [
			{"id": "vega", "name": "Vega", "gender": "f", "xp": 50, "attributes": {"gunnery": 10, "evasion": 9, "systems": 7}, "unlocked_skills": ["overcharge_laser", "barrel_roll_strike", "emp_lock"]},
		],
	}
	var rs: RunState = RunState.from_save_dict(legacy_save, {}, game_data)
	t.expect_true(rs.soldiers[0].has("equipped_passives"), "Legacy soldier hydrates equipped_passives")
	t.expect_true(rs.pilots[0].has("equipped_skills"), "Legacy pilot hydrates equipped_skills")
	t.expect_true(rs.pilots[0].has("equipped_passives"), "Legacy pilot hydrates equipped_passives")
	t.expect_true((rs.pilots[0]["equipped_skills"] as Array).has("pilot_laser_burst"), "Legacy overcharge_laser maps to pilot_laser_burst")


func _test_ui_smoke(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "default"

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)
	var sim := GeoscapeSim.new(state, game_data)
	var ufo: Dictionary = sim.spawn_ufo("harvest", 1, Vector2(0.50, 0.28), Vector2(0.52, 0.28))
	sim.refresh_radar_detections()

	for loc_code: String in ["default", "en", "cs"]:
		if loc != null:
			loc.call("set_locale", loc_code)
		for path: String in [
			"res://scenes/base/soldiers_screen.tscn",
			"res://scenes/base/interceptors_screen.tscn",
			"res://scenes/base/encyclopedia_screen.tscn",
		]:
			var packed: PackedScene = ResourceLoader.load(path) as PackedScene
			if packed == null:
				continue
			var sc: Control = packed.instantiate() as Control
			tree.root.add_child(sc)
			sc.call("setup_screen", state, ops, roster, "base_hq")
			if path.ends_with("encyclopedia_screen.tscn"):
				sc.call("select_category", "skills")
			t.expect_true(sc.visible, "%s renders cleanly in '%s'" % [path.get_file(), loc_code])
			tree.root.remove_child(sc)
			sc.free()

		var ms_packed: PackedScene = ResourceLoader.load("res://scenes/mission/mission_screen.tscn") as PackedScene
		if ms_packed != null:
			var ms_node: Control = ms_packed.instantiate() as Control
			tree.root.add_child(ms_node)
			var squad: Array[Dictionary] = state.prepare_mission_squad(["rex", "nova", "pip"], game_data)
			ms_node.call("start_mission", state, {"id": "s1", "mission_type": "landed_ufo", "max_tier": 2}, squad)
			t.expect_true(ms_node.visible, "MissionScreen renders cleanly in '%s'" % loc_code)
			tree.root.remove_child(ms_node)
			ms_node.free()

		var im_packed: PackedScene = ResourceLoader.load("res://scenes/geoscape/interception_modal.tscn") as PackedScene
		if im_packed != null:
			var im_node: Control = im_packed.instantiate() as Control
			tree.root.add_child(im_node)
			im_node.call("open_interception", sim, state.fighters[0], state.pilots[0], ufo)
			t.expect_true(im_node.visible, "InterceptionModal renders cleanly in '%s'" % loc_code)
			tree.root.remove_child(im_node)
			im_node.free()

	if loc != null:
		loc.call("set_locale", prev_loc)


func _make_soldier(
	id: String,
	role: String,
	attrs: Dictionary,
	active_skills: Array,
	passives: Array = [],
	charges: Dictionary = {},
	hp: int = 10
) -> Dictionary:
	return {
		"id": id,
		"name": id.capitalize(),
		"gender": "m",
		"role": role,
		"hp": hp,
		"max_hp": hp,
		"attributes": attrs,
		"unlocked_skills": active_skills.duplicate() + passives.duplicate(),
		"equipped_skills": active_skills.duplicate(),
		"equipped_passives": passives.duplicate(),
		"weapon_id": "",
		"armor_id": "",
		"mission_charges": charges.duplicate(true),
	}


func _find_rng_for_roll(min_roll: int, max_roll: int) -> RandomNumberGenerator:
	for seed_val: int in range(1, 5000):
		var probe := RandomNumberGenerator.new()
		probe.seed = seed_val
		var r: int = probe.randi_range(1, 100)
		if r >= min_roll and r <= max_roll:
			var chosen := RandomNumberGenerator.new()
			chosen.seed = seed_val
			return chosen
	var fb := RandomNumberGenerator.new()
	fb.seed = 1
	return fb
