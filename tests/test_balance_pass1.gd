# res://tests/test_balance_pass1.gd
# Test-first QA suite for Pass 1 Balance & Credits-Only Starter Gear Tier:
#   - 8 starter_unlocked Credits-only weapons, armors & consumables (2 new starter skills)
#   - Consumable double-dip fix (CONSUMABLE_CHANCE_BONUS == 6)
#   - Soft diminishing returns above attribute 14
#   - Itemized staff/facility/soldier upkeep & passive cycle Alien Control pressure
#   - Weighted late-game UFO escalation & updated 25-30 mission targets (680 / 580)
#   - star_plasma_rifle +15 gear_bonus upgrade
extends RefCounted

const STARTER_ITEM_IDS: Array[String] = [
	"starter_slug_blaster",
	"starter_scout_carbine",
	"starter_field_multitool",
	"starter_comms_megaphone",
	"starter_padded_vest",
	"starter_utility_rig",
	"starter_concussion_grenade",
	"starter_smoke_decoy",
]

const NON_CREDIT_RESOURCES: Array[String] = [
	"steelite",
	"titan_alloy",
	"volt_cells",
	"xeno_shell",
	"star_crystal",
	"plasma_core",
]


func run(t: TestContext, game_data: Node) -> bool:
	_test_credits_only_starter_gear(t, game_data)
	_test_consumable_and_attribute_scaling(t, game_data)
	_test_economy_upkeep_and_invasion_pressure(t, game_data)
	_test_weighted_ufo_escalation(t, game_data)
	return true


func _test_credits_only_starter_gear(t: TestContext, game_data: Node) -> void:
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)

	t.expect_true(state.researched_tech_ids.is_empty(), "Fresh run starts with 0 researched techs")
	var unlocked: Array[Dictionary] = ops.get_unlocked_manufacturables(state)
	var unlocked_by_id: Dictionary = {}
	for item: Dictionary in unlocked:
		unlocked_by_id[str(item.get("id", ""))] = item

	for mid: String in STARTER_ITEM_IDS:
		t.expect_has_key(unlocked_by_id, mid, "Starter item '%s' is unlocked at Hour 0" % mid)
		if not unlocked_by_id.has(mid):
			continue
		var mdef: Dictionary = unlocked_by_id[mid] as Dictionary
		var cost: Dictionary = mdef.get("cost", {}) as Dictionary
		t.expect_true(int(cost.get("credits", 0)) > 0, "Starter item '%s' costs Credits > 0" % mid)
		for rid: String in NON_CREDIT_RESOURCES:
			t.expect_eq(int(cost.get(rid, 0)), 0, "Starter item '%s' requires 0 '%s'" % [mid, rid])
		var icon_tex: Texture2D = AssetLibrary.get_manufacturable_icon(mid, mdef)
		t.expect_true(icon_tex != null, "Starter item '%s' resolves a non-null icon" % mid)

	# Verify specific stats
	if unlocked_by_id.has("starter_slug_blaster"):
		t.expect_eq(int((unlocked_by_id["starter_slug_blaster"]["stats"] as Dictionary).get("gear_bonus", 0)), 4, "starter_slug_blaster gear_bonus == 4")
	if unlocked_by_id.has("starter_padded_vest"):
		t.expect_eq(int((unlocked_by_id["starter_padded_vest"]["stats"] as Dictionary).get("max_hp_bonus", 0)), 2, "starter_padded_vest max_hp_bonus == 2")
	if unlocked_by_id.has("starter_utility_rig"):
		var ust: Dictionary = unlocked_by_id["starter_utility_rig"]["stats"] as Dictionary
		t.expect_eq(int(ust.get("max_hp_bonus", 0)), 1, "starter_utility_rig max_hp_bonus == 1")
		t.expect_eq(int(ust.get("gear_bonus", 0)), 3, "starter_utility_rig gear_bonus == 3")

	# Verify starter skill icons exist via fallback
	for sid: String in ["concussion_grenade", "holo_decoy"]:
		var s_tex: Texture2D = AssetLibrary.get_skill_icon(sid)
		t.expect_true(s_tex != null, "Starter skill '%s' resolves non-null icon" % sid)

	# Verify manufacturing starter_concussion_grenade costs Credits only and delivers 3 charges to storage
	state.credits = 200
	var st_before: int = int(state.resources.get("steelite", 0))
	var vc_before: int = int(state.resources.get("volt_cells", 0))
	var res: Dictionary = ops.start_manufacturing(state, "starter_concussion_grenade", 1, 2)
	t.expect_true(bool(res.get("ok", false)), "start_manufacturing('starter_concussion_grenade') succeeds")
	t.expect_eq(state.credits, 125, "starter_concussion_grenade deducts 75 Credits only")
	t.expect_eq(int(state.resources.get("steelite", 0)), st_before, "starter_concussion_grenade deducts 0 steelite")
	t.expect_eq(int(state.resources.get("volt_cells", 0)), vc_before, "starter_concussion_grenade deducts 0 volt_cells")

	# Before completion, storage == 0 -> status must be out_of_stock (NOT locked_needs_research)
	state.storage.erase("starter_concussion_grenade")
	var rex: Dictionary = state.get_soldier("rex")
	var status_empty: Dictionary = roster.get_equipped_skill_status(state, rex, "concussion_grenade")
	t.expect_eq(str(status_empty.get("status", "")), "out_of_stock", "starter consumable with 0 stock reports out_of_stock, not locked_needs_research")

	ops.tick_manufacturing(state, 2.5) # 2 techs * 2.5h = 5.0 >= 4.0h
	t.expect_eq(int(state.storage.get("starter_concussion_grenade", 0)), 3, "starter_concussion_grenade delivers batch of 3 to storage")
	var status_ready: Dictionary = roster.get_equipped_skill_status(state, rex, "concussion_grenade")
	t.expect_eq(str(status_ready.get("status", "")), "ready", "starter consumable with 3 stock reports ready")

	# Tier 3 crystal rifle buff
	var spr: Dictionary = game_data.call("get_manufacturable", "star_plasma_rifle") as Dictionary
	t.expect_eq(int((spr.get("stats", {}) as Dictionary).get("gear_bonus", 0)), 15, "star_plasma_rifle gear_bonus buffed to +15")


func _test_consumable_and_attribute_scaling(t: TestContext, game_data: Node) -> void:
	t.expect_eq(ChallengeResolver.CONSUMABLE_CHANCE_BONUS, 6, "ChallengeResolver.CONSUMABLE_CHANCE_BONUS == 6")
	t.expect_eq(int(game_data.call("get_balance_value", "tactics.consumable_chance_bonus", 0)), 6, "balance.json tactics.consumable_chance_bonus == 6")

	var rng := RandomNumberGenerator.new()
	rng.seed = 9001
	var resolver := ChallengeResolver.new(game_data, rng)
	var brute: Dictionary = game_data.call("get_challenge", "bubble_shield_brute") as Dictionary
	var grenade: Dictionary = game_data.call("get_skill", "plasma_grenade") as Dictionary
	var breach: Dictionary = game_data.call("get_skill", "power_breach") as Dictionary

	var s_cons: Dictionary = _make_soldier(10, ["plasma_grenade"], {"plasma_grenade": 3})
	var ev_cons: Dictionary = resolver.evaluate_skill_for_challenge(s_cons, grenade, brute, 0, "cadet")
	t.expect_eq(int((ev_cons.get("breakdown", {}) as Dictionary).get("consumable_bonus", -1)), 6, "plasma_grenade consumable_bonus == 6")

	# Soft diminishing returns above attribute 14: 1..14 -> *3, 15..20 -> *2, 21..24 -> *1
	var cases: Array = [
		[10, 30],
		[14, 42],
		[20, 54],
		[24, 58],
	]
	for pair_v: Variant in cases:
		var pair: Array = pair_v as Array
		var attr_val: int = int(pair[0])
		var expected_bonus: int = int(pair[1])
		var s: Dictionary = _make_soldier(attr_val, ["power_breach"], {})
		var ev: Dictionary = resolver.evaluate_skill_for_challenge(s, breach, brute, 0, "cadet")
		t.expect_eq(int((ev.get("breakdown", {}) as Dictionary).get("attribute_bonus", -1)), expected_bonus, "attr %d -> attribute_bonus %d" % [attr_val, expected_bonus])


func _test_economy_upkeep_and_invasion_pressure(t: TestContext, game_data: Node) -> void:
	t.expect_eq(int(game_data.call("get_balance_value", "victory_meters.alien_war_exhaustion_target", 0)), 680, "exhaustion target raised to 680")
	t.expect_eq(int(game_data.call("get_balance_value", "victory_meters.diplomatic_trust_target", 0)), 580, "trust target raised to 580")
	t.expect_eq(int(game_data.call("get_balance_value", "victory_meters.mission_exhaustion_cap_standard", 0)), 19, "standard exhaustion cap lowered to 19")
	t.expect_eq(int(game_data.call("get_balance_value", "victory_meters.mission_trust_cap_standard", 0)), 19, "standard trust cap lowered to 19")
	t.expect_true(int(game_data.call("get_balance_value", "economy.staff_upkeep", 0)) > 0, "staff_upkeep > 0")
	t.expect_true(int(game_data.call("get_balance_value", "economy.facility_upkeep", 0)) > 0, "facility_upkeep > 0")
	t.expect_true(int(game_data.call("get_balance_value", "economy.soldier_upkeep", 0)) > 0, "soldier_upkeep > 0")
	t.expect_true(int(game_data.call("get_balance_value", "alien_control.goal_penalties.passive_cycle_pressure_per_tier", 0)) >= 2, "passive_cycle_pressure_per_tier >= 2")

	# All 4 difficulties start solvent (net > 0 at 0% AC)
	for diff: String in ["cadet", "commander", "hero", "legend"]:
		var st_d: RunState = RunState.create_new_run({}, diff, game_data)
		var sim_d := GeoscapeSim.new(st_d, game_data)
		var br_d: Dictionary = sim_d.calculate_projected_funding_breakdown()
		t.expect_true(int(br_d.get("net", -1)) > 0, "Difficulty '%s' starts with positive weekly net (%d)" % [diff, int(br_d.get("net", 0))])
		t.expect_has_key(br_d, "staff_upkeep", "Breakdown exposes staff_upkeep")
		t.expect_has_key(br_d, "facility_upkeep", "Breakdown exposes facility_upkeep")
		t.expect_has_key(br_d, "soldier_upkeep", "Breakdown exposes soldier_upkeep")

	# Adding staff, facility, or 4th soldier strictly increases upkeep
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var sim := GeoscapeSim.new(state, game_data)
	sim.auto_spawning_enabled = false
	var base_upkeep: int = int(sim.calculate_projected_funding_breakdown().get("upkeep", 0))
	state.scientists += 1
	var after_staff: int = int(sim.calculate_projected_funding_breakdown().get("upkeep", 0))
	t.expect_true(after_staff > base_upkeep, "Hiring scientist increases weekly upkeep")
	(state.get_base("base_hq")["facilities"] as Array).append("medbay")
	var after_fac: int = int(sim.calculate_projected_funding_breakdown().get("upkeep", 0))
	t.expect_true(after_fac > after_staff, "Building extra facility increases weekly upkeep")
	state.credits = 500
	state.recruit_rookie_soldier("base_hq")
	var after_soldier: int = int(sim.calculate_projected_funding_breakdown().get("upkeep", 0))
	t.expect_true(after_soldier > after_fac, "Recruiting 4th soldier increases weekly upkeep")

	# Passive cycle AC pressure: 0 on Day 3 (Scouts only, before Harvester unlock on Day 6), > 0 once Day >= 15 (Raiders unlocked)
	var st_p0: RunState = RunState.create_new_run({}, "commander", game_data)
	var sim_p0 := GeoscapeSim.new(st_p0, game_data)
	sim_p0.auto_spawning_enabled = false
	st_p0.game_hours = 24.0 * 3.0 # Day 3 -> Scouts only (tier index 0)
	st_p0.funding_cycle_hours = 167.0
	st_p0.alien_control = 0
	sim_p0.advance_hours(2.0)
	t.expect_eq(st_p0.alien_control, 0, "Day 3 cycle (Scouts only) adds 0 passive AC pressure")

	var st_p2: RunState = RunState.create_new_run({}, "commander", game_data)
	var sim_p2 := GeoscapeSim.new(st_p2, game_data)
	sim_p2.auto_spawning_enabled = false
	st_p2.game_hours = 24.0 * 16.0 # Day 16 -> Raiders unlocked (tier index 2)
	st_p2.funding_cycle_hours = 167.0
	st_p2.alien_control = 0
	sim_p2.advance_hours(2.0)
	t.expect_true(st_p2.alien_control > 0, "Day 16 cycle (Raiders unlocked) adds positive passive AC pressure (got %d)" % st_p2.alien_control)


func _test_weighted_ufo_escalation(t: TestContext, game_data: Node) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var state: RunState = RunState.create_new_run({}, "commander", game_data)
	state.game_hours = 24.0 * 25.0 # Day 25 -> all 4 UFO classes unlocked
	state.run_stats["missions_won"] = 18
	var sim := GeoscapeSim.new(state, game_data, rng)
	sim.auto_spawning_enabled = false

	var scouts: int = 0
	var heavy: int = 0
	for _i: int in range(120):
		var u: Dictionary = sim.spawn_ufo("", 1)
		var cid: String = str(u.get("ufo_class_id", ""))
		if cid == "ufo_scout":
			scouts += 1
		elif cid == "ufo_raider" or cid == "ufo_battleship":
			heavy += 1
	t.expect_true(heavy > scouts * 2, "Day 25 weighted spawns strongly favor Raiders/Battleships (%d) over Scouts (%d)" % [heavy, scouts])


func _make_soldier(attr_val: int, skills: Array, charges: Dictionary) -> Dictionary:
	return {
		"id": "bal_s",
		"name": "Tester",
		"gender": "m",
		"hp": 12,
		"max_hp": 12,
		"attributes": {
			"brawn": attr_val,
			"aim": attr_val,
			"reflex": attr_val,
			"tech": attr_val,
			"tactics": attr_val,
			"charm": attr_val,
		},
		"equipped_skills": skills,
		"weapon_id": "",
		"armor_id": "",
		"mission_charges": charges.duplicate(true),
	}
