# res://tests/test_interception_resolver.gd
# Test-first unit suite for Fighter Interception Resolver (GDD v1.1 Section 5.4).
# Uses dynamic ResourceLoader checks so Phase 1 Red fails cleanly with zero parse errors.
extends RefCounted

const RESOLVER_SCRIPT_PATH: String = "res://scripts/geoscape/interception_resolver.gd"


func run(t: TestContext, game_data: Node) -> bool:
	var has_script: bool = ResourceLoader.exists(RESOLVER_SCRIPT_PATH)
	t.expect_true(has_script, "InterceptionResolver script exists at %s" % RESOLVER_SCRIPT_PATH)
	if not has_script:
		return true

	var loaded_res: Resource = ResourceLoader.load(RESOLVER_SCRIPT_PATH)
	t.expect_true(loaded_res != null and loaded_res is Script, "InterceptionResolver loads as Script")
	if loaded_res == null or not (loaded_res is Script):
		return true

	var resolver_script: Script = loaded_res as Script
	_test_skill_previews_and_attribute_scaling(t, resolver_script, game_data)
	_test_fighter_upgrade_bonuses(t, resolver_script, game_data)
	_test_seeded_resolution_outcomes(t, resolver_script, game_data)
	return true


func _make_pilot(gunnery: int = 10, evasion: int = 10, systems: int = 10, gender: String = "f") -> Dictionary:
	return {
		"id": "vega",
		"name": "Vega",
		"gender": gender,
		"base_id": "base_hq",
		"xp": 0,
		"attributes": {
			"gunnery": gunnery,
			"evasion": evasion,
			"systems": systems,
		},
		"unlocked_skills": ["overcharge_laser", "barrel_roll_strike", "emp_lock"],
		"knocked_out_for_run": false,
	}


func _make_fighter(hp: int = 10, upgrades: Array[String] = []) -> Dictionary:
	return {
		"id": "fighter_1",
		"name": "Star Dart 1",
		"base_id": "base_hq",
		"hp": hp,
		"max_hp": 10,
		"upgrades": upgrades.duplicate(),
		"status": "ready",
	}


func _make_ufo(tier: int = 1, goal: String = "scout") -> Dictionary:
	return {
		"id": "ufo_test",
		"goal": goal,
		"tier": tier,
		"pos": Vector2(0.5, 0.3),
		"target_pos": Vector2(0.55, 0.3),
		"detected": true,
	}


func _find_preview(previews: Array, skill_id: String) -> Dictionary:
	for raw: Variant in previews:
		var p: Dictionary = raw as Dictionary
		if str(p.get("skill_id", "")) == skill_id:
			return p
	return {}


func _find_seed_for_roll_range(min_roll: int, max_roll: int) -> int:
	var rng := RandomNumberGenerator.new()
	for s: int in range(1, 5000):
		rng.seed = s
		var r: int = rng.randi_range(1, 100)
		if r >= min_roll and r <= max_roll:
			return s
	return 1


func _test_skill_previews_and_attribute_scaling(t: TestContext, resolver_script: Script, game_data: Node) -> void:
	var resolver: Variant = resolver_script.new(game_data)
	var pilot: Dictionary = _make_pilot(10, 10, 10)
	var fighter: Dictionary = _make_fighter(10, [])
	var ufo: Dictionary = _make_ufo(1, "harvest")

	var previews: Array = resolver.call("evaluate_pilot_skills", pilot, fighter, ufo, "cadet") as Array
	t.expect_eq(previews.size(), 3, "evaluate_pilot_skills returns 3 built-in pilot interception skills")

	var laser: Dictionary = _find_preview(previews, "overcharge_laser")
	var barrel: Dictionary = _find_preview(previews, "barrel_roll_strike")
	var emp: Dictionary = _find_preview(previews, "emp_lock")

	t.expect_false(laser.is_empty(), "preview includes overcharge_laser")
	t.expect_false(barrel.is_empty(), "preview includes barrel_roll_strike")
	t.expect_false(emp.is_empty(), "preview includes emp_lock")

	for p: Dictionary in [laser, barrel, emp]:
		var sid: String = str(p.get("skill_id", ""))
		t.expect_in_range(float(p.get("success_chance", -1)), 10.0, 98.0, "%s success_chance clamped to [10, 98]" % sid)
		t.expect_in_range(
			float(p.get("crash_land_chance", -1)),
			5.0,
			float(p.get("success_chance", 10)),
			"%s crash_land_chance within [5, success_chance]" % sid
		)
		t.expect_has_key(p, "color_band", "%s includes color_band" % sid)
		t.expect_has_key(p, "fail_damage_preview", "%s includes fail_damage_preview" % sid)
		t.expect_has_key(p, "breakdown", "%s includes transparent breakdown" % sid)

	t.expect_true(
		int(laser.get("crash_land_chance", 0)) > int(barrel.get("crash_land_chance", 0)),
		"overcharge_laser gives higher crash_land_chance than barrel_roll_strike at equal attributes"
	)
	t.expect_true(
		int(barrel.get("fail_damage_preview", 99)) == maxi(1, int(laser.get("fail_damage_preview", 0)) - 1),
		"barrel_roll_strike reduces fail_damage_preview by 1 (min 1) vs overcharge_laser"
	)
	t.expect_true(
		int(emp.get("exhaustion_on_win", 0)) > int(laser.get("exhaustion_on_win", 0)),
		"emp_lock grants higher exhaustion_on_win than overcharge_laser"
	)

	# Attribute scaling check
	var ace_gunner: Dictionary = _make_pilot(18, 6, 6)
	var ace_evader: Dictionary = _make_pilot(6, 18, 6)
	var ace_sys: Dictionary = _make_pilot(6, 6, 18)

	var p_gun_hi: Dictionary = _find_preview(resolver.call("evaluate_pilot_skills", ace_gunner, fighter, ufo, "cadet") as Array, "overcharge_laser")
	var p_gun_lo: Dictionary = _find_preview(resolver.call("evaluate_pilot_skills", ace_evader, fighter, ufo, "cadet") as Array, "overcharge_laser")
	t.expect_true(int(p_gun_hi["success_chance"]) > int(p_gun_lo["success_chance"]), "overcharge_laser scales with gunnery")

	var p_eva_hi: Dictionary = _find_preview(resolver.call("evaluate_pilot_skills", ace_evader, fighter, ufo, "cadet") as Array, "barrel_roll_strike")
	var p_eva_lo: Dictionary = _find_preview(resolver.call("evaluate_pilot_skills", ace_gunner, fighter, ufo, "cadet") as Array, "barrel_roll_strike")
	t.expect_true(int(p_eva_hi["success_chance"]) > int(p_eva_lo["success_chance"]), "barrel_roll_strike scales with evasion")

	var p_sys_hi: Dictionary = _find_preview(resolver.call("evaluate_pilot_skills", ace_sys, fighter, ufo, "cadet") as Array, "emp_lock")
	var p_sys_lo: Dictionary = _find_preview(resolver.call("evaluate_pilot_skills", ace_gunner, fighter, ufo, "cadet") as Array, "emp_lock")
	t.expect_true(int(p_sys_hi["success_chance"]) > int(p_sys_lo["success_chance"]), "emp_lock scales with systems")


func _test_fighter_upgrade_bonuses(t: TestContext, resolver_script: Script, game_data: Node) -> void:
	var resolver: Variant = resolver_script.new(game_data)
	var pilot: Dictionary = _make_pilot(8, 8, 8)
	var ufo: Dictionary = _make_ufo(2, "propaganda")

	var base_fighter: Dictionary = _make_fighter(10, [])
	var laser_fighter: Dictionary = _make_fighter(10, ["fighter_laser_pod"])
	var jammer_fighter: Dictionary = _make_fighter(10, ["fighter_jammer_pod"])

	var base_prevs: Array = resolver.call("evaluate_pilot_skills", pilot, base_fighter, ufo, "cadet") as Array
	var laser_prevs: Array = resolver.call("evaluate_pilot_skills", pilot, laser_fighter, ufo, "cadet") as Array
	var jammer_prevs: Array = resolver.call("evaluate_pilot_skills", pilot, jammer_fighter, ufo, "cadet") as Array

	var base_laser: Dictionary = _find_preview(base_prevs, "overcharge_laser")
	var upg_laser: Dictionary = _find_preview(laser_prevs, "overcharge_laser")
	t.expect_eq(
		int(upg_laser["success_chance"]) - int(base_laser["success_chance"]),
		12,
		"fighter_laser_pod boosts overcharge_laser chance by +12"
	)
	var base_emp: Dictionary = _find_preview(base_prevs, "emp_lock")
	var laser_emp: Dictionary = _find_preview(laser_prevs, "emp_lock")
	t.expect_eq(
		int(laser_emp["success_chance"]),
		int(base_emp["success_chance"]),
		"fighter_laser_pod grants +0 bonus to emp_lock"
	)

	var jam_emp: Dictionary = _find_preview(jammer_prevs, "emp_lock")
	var base_barrel: Dictionary = _find_preview(base_prevs, "barrel_roll_strike")
	var jam_barrel: Dictionary = _find_preview(jammer_prevs, "barrel_roll_strike")
	t.expect_eq(
		int(jam_emp["success_chance"]) - int(base_emp["success_chance"]),
		12,
		"fighter_jammer_pod boosts emp_lock chance by +12"
	)
	t.expect_eq(
		int(jam_barrel["success_chance"]) - int(base_barrel["success_chance"]),
		12,
		"fighter_jammer_pod boosts barrel_roll_strike chance by +12"
	)
	t.expect_eq(
		int(jam_emp["exhaustion_on_win"]) - int(base_emp["exhaustion_on_win"]),
		4,
		"fighter_jammer_pod adds +4 exhaustion_on_win"
	)


func _test_seeded_resolution_outcomes(t: TestContext, resolver_script: Script, game_data: Node) -> void:
	var ufo: Dictionary = _make_ufo(1, "harvest")

	# Determine baseline odds with a neutral resolver
	var probe_resolver: Variant = resolver_script.new(game_data)
	var probe_pilot: Dictionary = _make_pilot(10, 9, 7)
	var probe_fighter: Dictionary = _make_fighter(10, [])
	var preview: Dictionary = _find_preview(
		probe_resolver.call("evaluate_pilot_skills", probe_pilot, probe_fighter, ufo, "cadet") as Array,
		"overcharge_laser"
	)
	var succ_chance: int = int(preview["success_chance"])
	var crash_chance: int = int(preview["crash_land_chance"])

	# 1. Critical Success -> Crash-Landed UFO
	var crit_rng := RandomNumberGenerator.new()
	crit_rng.seed = _find_seed_for_roll_range(1, crash_chance)
	var crit_resolver: Variant = resolver_script.new(game_data, crit_rng)
	var crit_pilot: Dictionary = _make_pilot(10, 9, 7)
	var crit_fighter: Dictionary = _make_fighter(10, [])
	var crit_out: Dictionary = crit_resolver.call("resolve_interception", crit_pilot, crit_fighter, ufo, "overcharge_laser", "cadet") as Dictionary

	t.expect_true(bool(crit_out.get("executed", false)), "critical interception executed")
	t.expect_true(bool(crit_out.get("success", false)), "critical interception success == true")
	t.expect_true(bool(crit_out.get("critical", false)), "critical interception critical == true")
	t.expect_eq(str(crit_out.get("outcome_type", "")), "crash_landed", "critical outcome_type == 'crash_landed'")
	t.expect_true(bool(crit_out.get("ufo_removed", false)), "critical success removes flying UFO")
	t.expect_true(bool(crit_out.get("spawn_crashed_ufo", false)), "critical success spawns crashed_ufo site")
	t.expect_true(int(crit_out.get("pilot_xp_gained", 0)) > 0, "critical success awards pilot XP")
	t.expect_eq(int(crit_out.get("fighter_damage_taken", -1)), 0, "critical success deals 0 fighter damage")

	# 2. Standard Success -> Destroyed + Salvage + Exhaustion
	var std_rng := RandomNumberGenerator.new()
	std_rng.seed = _find_seed_for_roll_range(crash_chance + 1, succ_chance)
	var std_resolver: Variant = resolver_script.new(game_data, std_rng)
	var std_pilot: Dictionary = _make_pilot(10, 9, 7)
	var std_fighter: Dictionary = _make_fighter(10, [])
	var std_out: Dictionary = std_resolver.call("resolve_interception", std_pilot, std_fighter, ufo, "overcharge_laser", "cadet") as Dictionary

	t.expect_true(bool(std_out.get("executed", false)), "standard interception executed")
	t.expect_true(bool(std_out.get("success", false)), "standard interception success == true")
	t.expect_false(bool(std_out.get("critical", true)), "standard interception critical == false")
	t.expect_eq(str(std_out.get("outcome_type", "")), "destroyed", "standard outcome_type == 'destroyed'")
	t.expect_true(bool(std_out.get("ufo_removed", false)), "standard success removes flying UFO")
	t.expect_false(bool(std_out.get("spawn_crashed_ufo", true)), "standard success does not spawn crashed_ufo")
	t.expect_true(int(std_out.get("credits_gained", 0)) > 0, "standard success awards salvage credits")
	t.expect_true(int(std_out.get("exhaustion_gained", 0)) > 0, "standard success increases alien war exhaustion")
	t.expect_true(int(std_out.get("pilot_xp_gained", 0)) > 0, "standard success awards pilot XP")

	# 3. Non-lethal Failure -> Fighter HP loss
	var fail_rng := RandomNumberGenerator.new()
	fail_rng.seed = _find_seed_for_roll_range(succ_chance + 1, 100)
	var fail_resolver: Variant = resolver_script.new(game_data, fail_rng)
	var fail_pilot: Dictionary = _make_pilot(10, 9, 7)
	var fail_fighter: Dictionary = _make_fighter(10, [])
	var fail_out: Dictionary = fail_resolver.call("resolve_interception", fail_pilot, fail_fighter, ufo, "overcharge_laser", "cadet") as Dictionary

	t.expect_true(bool(fail_out.get("executed", false)), "failed interception executed")
	t.expect_false(bool(fail_out.get("success", true)), "failed interception success == false")
	t.expect_eq(str(fail_out.get("outcome_type", "")), "failed", "failure outcome_type == 'failed'")
	t.expect_true(int(fail_out.get("fighter_damage_taken", 0)) >= 1, "failed interception damages fighter (>= 1)")
	t.expect_true(int(fail_out.get("fighter_remaining_hp", 10)) < 10, "fighter_remaining_hp drops below 10")
	t.expect_false(bool(fail_out.get("craft_destroyed", true)), "non-lethal failure keeps fighter intact")
	t.expect_false(bool(fail_out.get("pilot_knocked_out_for_run", true)), "non-lethal failure keeps pilot active")

	# 4. Lethal Craft Failure (fighter.hp == 1) -> Destroyed + Pilot KO for run
	var ko_rng := RandomNumberGenerator.new()
	ko_rng.seed = _find_seed_for_roll_range(succ_chance + 1, 100)
	var ko_resolver: Variant = resolver_script.new(game_data, ko_rng)
	var ko_pilot: Dictionary = _make_pilot(10, 9, 7)
	var ko_fighter: Dictionary = _make_fighter(1, [])
	var ko_out: Dictionary = ko_resolver.call("resolve_interception", ko_pilot, ko_fighter, ufo, "overcharge_laser", "cadet") as Dictionary

	t.expect_eq(int(ko_out.get("fighter_remaining_hp", -1)), 0, "lethal failure clamps fighter HP to 0")
	t.expect_true(bool(ko_out.get("craft_destroyed", false)), "lethal failure sets craft_destroyed == true")
	t.expect_true(bool(ko_out.get("pilot_knocked_out_for_run", false)), "lethal failure sets pilot_knocked_out_for_run == true")
	t.expect_true(bool(ko_pilot.get("knocked_out_for_run", false)), "lethal failure mutates pilot.knocked_out_for_run == true")

	var blocked_out: Dictionary = ko_resolver.call("resolve_interception", ko_pilot, ko_fighter, ufo, "overcharge_laser", "cadet") as Dictionary
	t.expect_false(bool(blocked_out.get("executed", true)), "KO pilot / destroyed fighter cannot execute another interception")
