# res://tests/test_challenge_resolver.gd
# Deterministic unit & integration tests for ChallengeResolver (GDD v1.1).
extends RefCounted


func run(t: TestContext, game_data: Node) -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261222
	var resolver := ChallengeResolver.new(game_data, rng)

	var crater: Dictionary = game_data.call("get_challenge", "bubbling_goo_crater") as Dictionary
	var turret: Dictionary = game_data.call("get_challenge", "zapper_sentry_turret") as Dictionary
	var brute: Dictionary = game_data.call("get_challenge", "bubble_shield_brute") as Dictionary
	var botanist: Dictionary = game_data.call("get_challenge", "curious_alien_botanist") as Dictionary
	var mothership: Dictionary = game_data.call("get_challenge", "mothership_overmind_core") as Dictionary
	var outpost_core: Dictionary = game_data.call("get_challenge", "alien_outpost_reactor") as Dictionary

	var power_breach: Dictionary = game_data.call("get_skill", "power_breach") as Dictionary
	var blitz_rush: Dictionary = game_data.call("get_skill", "blitz_rush") as Dictionary
	var breach_charge: Dictionary = game_data.call("get_skill", "breach_charge") as Dictionary
	var plasma_grenade: Dictionary = game_data.call("get_skill", "plasma_grenade") as Dictionary
	var pinpoint_shot: Dictionary = game_data.call("get_skill", "pinpoint_shot") as Dictionary
	var quick_hack: Dictionary = game_data.call("get_skill", "quick_hack") as Dictionary
	var friendly_wave: Dictionary = game_data.call("get_skill", "friendly_wave") as Dictionary

	# 1. Attribute scaling modes: primary_only, average_pair, highest_of_pair
	var test_soldier: Dictionary = _make_soldier(
		{"brawn": 10, "aim": 8, "reflex": 6, "tech": 14, "tactics": 5, "charm": 4},
		["power_breach", "blitz_rush", "breach_charge", "plasma_grenade"],
		"",
		"",
		{"breach_charge": 3, "plasma_grenade": 3}
	)

	var eval_primary: Dictionary = resolver.evaluate_skill_for_challenge(test_soldier, power_breach, crater, 0, "cadet")
	t.expect_eq(float(eval_primary["breakdown"]["attribute_value"]), 10.0, "primary_only uses primary attribute (brawn=10)")

	var eval_avg: Dictionary = resolver.evaluate_skill_for_challenge(test_soldier, blitz_rush, brute, 0, "cadet")
	t.expect_eq(float(eval_avg["breakdown"]["attribute_value"]), 8.0, "average_pair averages brawn=10 and reflex=6 to 8.0")

	var eval_high: Dictionary = resolver.evaluate_skill_for_challenge(test_soldier, breach_charge, crater, 0, "cadet")
	t.expect_eq(float(eval_high["breakdown"]["attribute_value"]), 14.0, "highest_of_pair picks max(brawn=10, tech=14) = 14.0")

	# 2. Probability clamping (10..98) and color bands
	var weak_soldier: Dictionary = _make_soldier(
		{"brawn": 1, "aim": 1, "reflex": 1, "tech": 1, "tactics": 1, "charm": 1},
		["friendly_wave"],
		"",
		"",
		{}
	)
	var eval_floor: Dictionary = resolver.evaluate_skill_for_challenge(weak_soldier, friendly_wave, mothership, 0, "legend")
	t.expect_eq(int(eval_floor["chance"]), 10, "extreme low chance clamps to MIN_CHANCE (10)")
	t.expect_eq(str(eval_floor["color_band"]), "red", "10% chance maps to red color band")

	var max_soldier: Dictionary = _make_soldier(
		{"brawn": 24, "aim": 24, "reflex": 24, "tech": 24, "tactics": 24, "charm": 24},
		["plasma_grenade"],
		"star_plasma_rifle",
		"xeno_vest",
		{"plasma_grenade": 3}
	)
	var eval_ceil: Dictionary = resolver.evaluate_skill_for_challenge(max_soldier, plasma_grenade, crater, 1, "cadet")
	t.expect_eq(int(eval_ceil["chance"]), 98, "extreme high chance clamps to MAX_CHANCE (98)")
	t.expect_eq(str(eval_ceil["color_band"]), "green", "98% chance maps to green color band")

	t.expect_eq(ChallengeResolver.get_chance_color_band(80), "green", "band boundary 80 is green")
	t.expect_eq(ChallengeResolver.get_chance_color_band(79), "yellow", "band boundary 79 is yellow")
	t.expect_eq(ChallengeResolver.get_chance_color_band(50), "yellow", "band boundary 50 is yellow")
	t.expect_eq(ChallengeResolver.get_chance_color_band(49), "red", "band boundary 49 is red")

	# 3. Weapon tag bonus (+6 for matching tags, 0 for non-matching)
	var armed_soldier: Dictionary = _make_soldier(
		{"brawn": 6, "aim": 6, "reflex": 6, "tech": 6, "tactics": 6, "charm": 6},
		["pinpoint_shot", "quick_hack"],
		"volt_carbine",
		"",
		{}
	)
	var eval_gun_match: Dictionary = resolver.evaluate_skill_for_challenge(armed_soldier, pinpoint_shot, turret, 0, "cadet")
	var eval_gun_nomatch: Dictionary = resolver.evaluate_skill_for_challenge(armed_soldier, quick_hack, turret, 0, "cadet")
	t.expect_eq(int(eval_gun_match["breakdown"]["gear_bonus"]), 6, "volt_carbine grants +6 gear_bonus on pinpoint_shot")
	t.expect_eq(int(eval_gun_nomatch["breakdown"]["gear_bonus"]), 0, "volt_carbine grants 0 gear_bonus on non-combat quick_hack")

	# 4. Great Match bonus & Poor Match off-approach penalty (-20)
	t.expect_true(bool(eval_primary["is_great_match"]), "power_breach is a Great Match on bubbling_goo_crater")
	t.expect_eq(int(eval_primary["breakdown"]["great_match_bonus"]), 15, "Great Match adds +15 bonus")

	var eval_poor: Dictionary = resolver.evaluate_skill_for_challenge(test_soldier, friendly_wave, crater, 0, "cadet")
	t.expect_true(bool(eval_poor["is_bad_match"]), "friendly_wave on bubbling_goo_crater flags Poor Match")
	t.expect_eq(
		int(eval_poor["breakdown"]["effective_difficulty"]),
		int(crater["base_difficulty"]) + ChallengeResolver.OFF_APPROACH_PENALTY,
		"Poor Match adds +20 off-approach difficulty penalty"
	)

	# 5. Difficulty tier scaling (cadet -> commander -> hero -> legend) & +10% Analyzed retry bonus
	var mid_soldier: Dictionary = _make_soldier(
		{"brawn": 6, "aim": 6, "reflex": 6, "tech": 6, "tactics": 6, "charm": 6},
		["power_breach"],
		"",
		"",
		{}
	)
	var c_cadet: int = int(resolver.evaluate_skill_for_challenge(mid_soldier, power_breach, brute, 0, "cadet")["chance"])
	var c_cmdr: int = int(resolver.evaluate_skill_for_challenge(mid_soldier, power_breach, brute, 0, "commander")["chance"])
	var c_hero: int = int(resolver.evaluate_skill_for_challenge(mid_soldier, power_breach, brute, 0, "hero")["chance"])
	var c_legend: int = int(resolver.evaluate_skill_for_challenge(mid_soldier, power_breach, brute, 0, "legend")["chance"])
	t.expect_eq(c_cadet - c_cmdr, 10, "commander difficulty lowers chance by 10% vs cadet")
	t.expect_eq(c_cmdr - c_hero, 10, "hero difficulty lowers chance by 10% vs commander")
	t.expect_eq(c_hero - c_legend, 10, "legend difficulty lowers chance by 10% vs hero")

	var eval_retry: Dictionary = resolver.evaluate_skill_for_challenge(mid_soldier, power_breach, brute, 1, "commander")
	t.expect_eq(int(eval_retry["breakdown"]["analyzed_bonus"]), 10, "failed tile grants +10 analyzed_bonus")
	t.expect_eq(int(eval_retry["chance"]), c_cmdr + 10, "retry analyzed_bonus increases chance by +10%")

	# 6. Failure resolution: static tile, armor DR (min 1), KO at 0 HP, and consumable charge depletion
	var fail_rng := _find_rng_for_roll_in_range(50, 99)
	var fail_resolver := ChallengeResolver.new(game_data, fail_rng)
	var armored_fail_soldier: Dictionary = _make_soldier(
		{"brawn": 1, "aim": 1, "reflex": 1, "tech": 1, "tactics": 1, "charm": 1},
		["plasma_grenade"],
		"",
		"xeno_vest",
		{"plasma_grenade": 3},
		5
	)
	# bubble_shield_brute has fail_hp_damage = 4; xeno_vest DR = 1 -> damage_taken = 3 (5 -> 2 HP)
	var fail1: Dictionary = fail_resolver.resolve_attempt(armored_fail_soldier, plasma_grenade, brute, 0, "legend", [])
	t.expect_true(bool(fail1.get("executed", false)), "failed attempt #1 executed")
	t.expect_false(bool(fail1.get("success", true)), "failed attempt #1 failed as expected")
	t.expect_false(bool(fail1.get("tile_cleared", true)), "failed tile remains uncleared")
	t.expect_eq(int(fail1.get("damage_taken", 0)), 3, "xeno_vest reduces 4 fail_hp_damage to 3")
	t.expect_eq(int(armored_fail_soldier["hp"]), 2, "soldier HP drops from 5 to 2")
	t.expect_false(bool(fail1.get("knocked_out_for_run", true)), "soldier at 2 HP is not KO")
	t.expect_eq(int(fail1.get("new_tile_failed_attempts", 0)), 1, "tile_failed_attempts increments to 1")
	t.expect_eq(int(fail1.get("next_attempt_analyzed_bonus", 0)), 10, "next attempt analyzed bonus is +10%")
	t.expect_eq(int(armored_fail_soldier["mission_charges"]["plasma_grenade"]), 2, "consumable charges decrement 3 -> 2")

	# Minimum 1 HP damage floor even when fail_hp_damage (1) <= armor DR (1)
	var tiny_fail_challenge: Dictionary = brute.duplicate(true)
	tiny_fail_challenge["fail_hp_damage"] = 1
	var min_dmg_rng := _find_rng_for_roll_in_range(60, 99)
	var min_dmg_resolver := ChallengeResolver.new(game_data, min_dmg_rng)
	var fail_min: Dictionary = min_dmg_resolver.resolve_attempt(armored_fail_soldier, plasma_grenade, tiny_fail_challenge, 1, "legend", [])
	t.expect_eq(int(fail_min.get("damage_taken", 0)), 1, "armor DR never reduces fail damage below minimum 1 HP")
	t.expect_eq(int(armored_fail_soldier["hp"]), 1, "soldier HP drops from 2 to 1")
	t.expect_eq(int(armored_fail_soldier["mission_charges"]["plasma_grenade"]), 1, "consumable charges decrement 2 -> 1")

	# 3rd charge brings HP to 0 (KO) and charges to 0 (unavailable on 4th attempt)
	var ko_rng := _find_rng_for_roll_in_range(60, 99)
	var ko_resolver := ChallengeResolver.new(game_data, ko_rng)
	var fail_ko: Dictionary = ko_resolver.resolve_attempt(armored_fail_soldier, plasma_grenade, brute, 2, "legend", [])
	t.expect_eq(int(armored_fail_soldier["hp"]), 0, "soldier HP clamps at 0")
	t.expect_true(bool(fail_ko.get("knocked_out_for_run", false)), "soldier at 0 HP flags knocked_out_for_run == true")
	t.expect_eq(int(armored_fail_soldier["mission_charges"]["plasma_grenade"]), 0, "consumable charges decrement 1 -> 0")

	var depleted_preview: Dictionary = ko_resolver.evaluate_skill_for_challenge(armored_fail_soldier, plasma_grenade, brute, 3, "cadet")
	t.expect_false(bool(depleted_preview.get("can_use", true)), "0 charges sets can_use == false")
	var blocked_attempt: Dictionary = ko_resolver.resolve_attempt(armored_fail_soldier, plasma_grenade, brute, 3, "cadet", [])
	t.expect_false(bool(blocked_attempt.get("executed", true)), "attempt with 0 charges is blocked (executed == false)")

	# 7. Success resolution: tile clears, victory path deltas sum approach + skill, duplicate Alien Tech -> Credits
	var win_rng := _find_rng_for_roll_in_range(1, 20)
	var win_resolver := ChallengeResolver.new(game_data, win_rng)
	var envoy: Dictionary = _make_soldier(
		{"brawn": 6, "aim": 6, "reflex": 6, "tech": 8, "tactics": 10, "charm": 16},
		["friendly_wave"],
		"",
		"",
		{}
	)
	var win_dip: Dictionary = win_resolver.resolve_attempt(envoy, friendly_wave, botanist, 0, "cadet", [])
	t.expect_true(bool(win_dip.get("success", false)), "high-odds diplomatic check succeeds deterministically")
	t.expect_true(bool(win_dip.get("tile_cleared", false)), "successful attempt clears tile")
	# botanist friendly_chat (+6 trust) + friendly_wave (+3 trust) = +9 diplomatic_trust
	t.expect_eq(
		int(win_dip["victory_path_deltas"]["diplomatic_trust"]),
		9,
		"victory_path_deltas sums approach (+6) and skill (+3) diplomatic_trust = 9"
	)

	# Outpost core has alien_tech_drop_chance == 1.0, pool = ["alien_mothership_beacon", "alien_crystal_lance"], base credits = 350
	var dup_rng := _find_rng_for_roll_in_range(1, 15)
	var dup_resolver := ChallengeResolver.new(game_data, dup_rng)
	var veteran: Dictionary = _make_soldier(
		{"brawn": 20, "aim": 20, "reflex": 18, "tech": 20, "tactics": 18, "charm": 18},
		["quick_hack"],
		"",
		"",
		{}
	)
	var owned_tech: Array[String] = ["alien_mothership_beacon", "alien_crystal_lance"]
	var win_dup: Dictionary = dup_resolver.resolve_attempt(veteran, quick_hack, outpost_core, 0, "cadet", owned_tech)
	t.expect_true(bool(win_dup.get("success", false)), "veteran outpost core hack succeeds")
	var tech_loot: Dictionary = win_dup.get("alien_tech_loot", {}) as Dictionary
	t.expect_true(bool(tech_loot.get("is_duplicate", false)), "guaranteed drop from owned pool flags is_duplicate == true")
	var dup_bonus: int = int(tech_loot.get("credits_awarded", 0))
	t.expect_true(dup_bonus > 0, "duplicate Alien Tech awards positive bonus credits")
	t.expect_eq(
		int(win_dup.get("credits_gained", 0)),
		350 + dup_bonus,
		"credits_gained includes base reward (350) + duplicate Alien Tech liquidation credits"
	)

	return true


func _make_soldier(
	attrs: Dictionary,
	skills: Array,
	weapon_id: String,
	armor_id: String,
	charges: Dictionary,
	hp: int = 10
) -> Dictionary:
	return {
		"id": "test_unit",
		"name": "Tester",
		"role": "assault",
		"hp": hp,
		"max_hp": hp,
		"attributes": attrs,
		"equipped_skills": skills,
		"weapon_id": weapon_id,
		"armor_id": armor_id,
		"mission_charges": charges.duplicate(true),
	}


func _find_rng_for_roll_in_range(min_roll: int, max_roll: int) -> RandomNumberGenerator:
	for seed_val: int in range(1, 5000):
		var probe := RandomNumberGenerator.new()
		probe.seed = seed_val
		var first_roll: int = probe.randi_range(1, 100)
		if first_roll >= min_roll and first_roll <= max_roll:
			var chosen := RandomNumberGenerator.new()
			chosen.seed = seed_val
			return chosen
	var fallback := RandomNumberGenerator.new()
	fallback.seed = 1
	return fallback
