# res://tests/test_geoscape_sim.gd
# Test-first unit & integration suite for RunState, GeoscapeSim, and Geoscape UI smoke checks (GDD v1.1).
# Uses dynamic ResourceLoader checks so Phase 1 Red fails cleanly with zero parse errors.
extends RefCounted

const RUN_STATE_PATH: String = "res://scripts/geoscape/run_state.gd"
const GEOSCAPE_SIM_PATH: String = "res://scripts/geoscape/geoscape_sim.gd"
const INTERCEPTION_RESOLVER_PATH: String = "res://scripts/geoscape/interception_resolver.gd"

const GEOSCAPE_SCENE_PATH: String = "res://scenes/geoscape/geoscape_screen.tscn"
const INTERCEPTION_MODAL_PATH: String = "res://scenes/geoscape/interception_modal.tscn"
const MISSION_SCENE_PATH: String = "res://scenes/mission/mission_screen.tscn"


func run(t: TestContext, game_data: Node) -> bool:
	var has_run_state: bool = ResourceLoader.exists(RUN_STATE_PATH)
	var has_sim: bool = ResourceLoader.exists(GEOSCAPE_SIM_PATH)
	t.expect_true(has_run_state, "RunState script exists at %s" % RUN_STATE_PATH)
	t.expect_true(has_sim, "GeoscapeSim script exists at %s" % GEOSCAPE_SIM_PATH)
	if not has_run_state or not has_sim:
		return true

	var rs_res: Resource = ResourceLoader.load(RUN_STATE_PATH)
	var sim_res: Resource = ResourceLoader.load(GEOSCAPE_SIM_PATH)
	t.expect_true(rs_res != null and rs_res is Script, "RunState loads as Script")
	t.expect_true(sim_res != null and sim_res is Script, "GeoscapeSim loads as Script")
	if rs_res == null or not (rs_res is Script) or sim_res == null or not (sim_res is Script):
		return true

	var rs_script: Script = rs_res as Script
	var sim_script: Script = sim_res as Script

	_test_starting_state_and_base_building(t, rs_script, sim_script, game_data)
	_test_radar_detection(t, rs_script, sim_script, game_data)
	_test_all_five_et_goals(t, rs_script, sim_script, game_data)
	_test_fighter_interception_and_transport_loop(t, rs_script, sim_script, game_data)
	_test_funding_scaling_and_hourly_recovery(t, rs_script, sim_script, game_data)
	_test_apply_mission_summary_integration(t, rs_script, sim_script, game_data)
	_test_crisis_forecast_and_veteran_reset(t, rs_script, sim_script, game_data)
	_test_headless_ui_smoke(t, rs_script, sim_script, game_data)
	return true


func _new_sim_and_state(rs_script: Script, sim_script: Script, game_data: Node, seed_val: int = 42) -> Dictionary:
	var state: Variant = rs_script.new()
	state.call("init_new_run", "cadet", game_data)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var sim: Variant = sim_script.new(state, game_data, rng)
	sim.set("auto_spawning_enabled", false)
	return {"state": state, "sim": sim, "rng": rng}


func _find_seed_for_roll_range(min_roll: int, max_roll: int) -> int:
	var rng := RandomNumberGenerator.new()
	for s: int in range(1, 5000):
		rng.seed = s
		var r: int = rng.randi_range(1, 100)
		if r >= min_roll and r <= max_roll:
			return s
	return 1


func _has_event_type(events: Array, ev_type: String) -> bool:
	for raw: Variant in events:
		var ev: Dictionary = raw as Dictionary
		if str(ev.get("type", "")) == ev_type:
			return true
	return false


func _find_event(events: Array, ev_type: String) -> Dictionary:
	for raw: Variant in events:
		var ev: Dictionary = raw as Dictionary
		if str(ev.get("type", "")) == ev_type:
			return ev
	return {}


func _test_starting_state_and_base_building(t: TestContext, rs_script: Script, sim_script: Script, game_data: Node) -> void:
	var bundle: Dictionary = _new_sim_and_state(rs_script, sim_script, game_data)
	var state: Variant = bundle["state"]
	var sim: Variant = bundle["sim"]

	var hq: Dictionary = state.call("get_base", "base_hq") as Dictionary
	t.expect_false(hq.is_empty(), "starting base 'base_hq' exists")
	t.expect_eq(str(hq.get("continent_id", "")), "europe", "starting base located in europe")

	var hq_facs: Array = hq.get("facilities", []) as Array
	for fac: String in ["soldier_quarters", "pilot_hangar", "research_lab", "workshop", "storage", "radar_array"]:
		t.expect_true(hq_facs.has(fac), "base_hq starts with core facility '%s'" % fac)

	var soldiers: Array = state.get("soldiers") as Array
	var pilots: Array = state.get("pilots") as Array
	var fighters: Array = state.get("fighters") as Array
	var transports: Array = state.get("transports") as Array
	t.expect_eq(soldiers.size(), 3, "starts with 3 starter soldiers (Rex, Nova, Pip)")
	t.expect_eq(pilots.size(), 3, "starts with 3 starter pilots (Vega, Buzz, Kora)")
	t.expect_eq(fighters.size(), 3, "starts with 3 fighters at base_hq")
	t.expect_eq(transports.size(), 1, "starts with 1 transport at base_hq")

	var vega: Dictionary = state.call("get_pilot", "vega") as Dictionary
	var buzz: Dictionary = state.call("get_pilot", "buzz") as Dictionary
	t.expect_eq(str(vega.get("gender", "")), "f", "Vega has gender 'f'")
	t.expect_eq(str(buzz.get("gender", "")), "m", "Buzz has gender 'm'")
	t.expect_true(int((fighters[0] as Dictionary).get("hp", 0)) == 10, "starter fighter starts at 10 HP")

	# Build new base on North America -> starts strictly with soldier_quarters + storage ONLY
	var credits_before: int = int(state.get("credits"))
	var res_before: Dictionary = (state.get("resources") as Dictionary).duplicate()
	var steelite_before: int = int(res_before.get("steelite", 0))

	var build_res: Dictionary = state.call("build_new_base", "north_america", Vector2(0.21, 0.32)) as Dictionary
	t.expect_true(bool(build_res.get("ok", false)), "build_new_base succeeds on north_america")
	var new_base: Dictionary = build_res.get("base", {}) as Dictionary
	var new_base_id: String = str(new_base.get("id", ""))
	var new_facs: Array = new_base.get("facilities", []) as Array

	t.expect_eq(new_facs.size(), 2, "newly built base starts strictly with 2 facilities")
	t.expect_true(new_facs.has("soldier_quarters"), "new base has soldier_quarters")
	t.expect_true(new_facs.has("storage"), "new base has storage")
	t.expect_false(new_facs.has("radar_array"), "new base does NOT start with radar_array")
	t.expect_eq(float(state.call("get_base_radar_range", new_base)), 0.0, "new base radar_range == 0.0 without radar_array")
	t.expect_true(int(state.get("credits")) < credits_before, "building new base deducts Credits")
	t.expect_true(int((state.get("resources") as Dictionary).get("steelite", 0)) < steelite_before, "building new base deducts Steelite")

	# Construct radar_array over game hours
	var queue_res: Dictionary = state.call("start_facility_construction", new_base_id, "radar_array") as Dictionary
	t.expect_true(bool(queue_res.get("ok", false)), "start_facility_construction queues radar_array")
	var events: Array = sim.call("advance_hours", 12.5) as Array
	t.expect_true(_has_event_type(events, "facility_completed"), "advancing 12.5h emits facility_completed event")

	var updated_new_base: Dictionary = state.call("get_base", new_base_id) as Dictionary
	t.expect_true((updated_new_base.get("facilities", []) as Array).has("radar_array"), "new base now has radar_array")
	t.expect_true(float(state.call("get_base_radar_range", updated_new_base)) > 0.0, "new base now has positive radar_range")


func _test_radar_detection(t: TestContext, rs_script: Script, sim_script: Script, game_data: Node) -> void:
	var bundle: Dictionary = _new_sim_and_state(rs_script, sim_script, game_data)
	var state: Variant = bundle["state"]
	var sim: Variant = bundle["sim"]

	# 1. UFO far outside HQ radar stays undetected
	var far_ufo: Dictionary = sim.call("spawn_ufo", "scout", 1, Vector2(0.15, 0.70), Vector2(0.20, 0.70)) as Dictionary
	t.expect_false(bool(far_ufo.get("detected", true)), "far UFO outside HQ radar starts undetected")
	var far_events: Array = sim.call("advance_hours", 1.0) as Array
	var far_check: Dictionary = state.call("get_ufo", str(far_ufo["id"])) as Dictionary
	t.expect_false(bool(far_check.get("detected", true)), "far UFO remains undetected after 1.0h")
	t.expect_false(_has_event_type(far_events, "ufo_detected"), "no ufo_detected emitted for out-of-range UFO")

	# 2. UFO starting outside HQ radar flying toward HQ triggers ufo_detected + auto_pause
	var in_ufo: Dictionary = sim.call("spawn_ufo", "harvest", 1, Vector2(0.20, 0.28), Vector2(0.52, 0.28)) as Dictionary
	t.expect_false(bool(in_ufo.get("detected", true)), "incoming UFO starts undetected outside radar radius")

	var detected_ev: Dictionary = {}
	for _step: int in range(30):
		var evs: Array = sim.call("advance_hours", 0.5) as Array
		if _has_event_type(evs, "ufo_detected"):
			detected_ev = _find_event(evs, "ufo_detected")
			break

	var in_check: Dictionary = state.call("get_ufo", str(in_ufo["id"])) as Dictionary
	t.expect_true(bool(in_check.get("detected", false)), "incoming UFO flips detected == true inside HQ radar")
	t.expect_false(detected_ev.is_empty(), "ufo_detected event emitted on first radar contact")
	t.expect_true(bool(detected_ev.get("auto_pause", false)), "ufo_detected event requests auto_pause")


func _test_all_five_et_goals(t: TestContext, rs_script: Script, sim_script: Script, game_data: Node) -> void:
	# scout (+2 on cadet: round(2 * 0.85) = 2)
	var b1: Dictionary = _new_sim_and_state(rs_script, sim_script, game_data)
	b1["sim"].call("spawn_ufo", "scout", 1, Vector2(0.50, 0.30), Vector2(0.52, 0.30))
	b1["sim"].call("refresh_radar_detections")
	b1["sim"].call("advance_hours", 2.0)
	t.expect_eq(int(b1["state"].get("alien_control")), 3, "unstopped scout raises alien_control by +3 on cadet")
	t.expect_eq((b1["state"].get("ufos") as Array).size(), 0, "scout UFO removed after executing goal")

	# propaganda (+6 on cadet: round(7 * 0.85) = 6)
	var b2: Dictionary = _new_sim_and_state(rs_script, sim_script, game_data)
	b2["sim"].call("spawn_ufo", "propaganda", 1, Vector2(0.50, 0.30), Vector2(0.52, 0.30))
	b2["sim"].call("refresh_radar_detections")
	b2["sim"].call("advance_hours", 2.0)
	t.expect_eq(int(b2["state"].get("alien_control")), 6, "unstopped propaganda raises alien_control by +6 on cadet")
	t.expect_eq((b2["state"].get("ufos") as Array).size(), 0, "propaganda UFO removed after executing goal")

	# harvest -> landed_ufo
	var b3: Dictionary = _new_sim_and_state(rs_script, sim_script, game_data)
	b3["sim"].call("spawn_ufo", "harvest", 1, Vector2(0.50, 0.30), Vector2(0.52, 0.30))
	b3["sim"].call("refresh_radar_detections")
	b3["sim"].call("advance_hours", 2.0)
	var sites3: Array = b3["state"].get("mission_sites") as Array
	t.expect_eq(sites3.size(), 1, "harvest spawns 1 mission site")
	if sites3.size() == 1:
		t.expect_eq(str((sites3[0] as Dictionary).get("mission_type", "")), "landed_ufo", "harvest spawns landed_ufo mission site")

	# construct_outpost -> alien_outpost
	var b4: Dictionary = _new_sim_and_state(rs_script, sim_script, game_data)
	b4["sim"].call("spawn_ufo", "construct_outpost", 2, Vector2(0.50, 0.30), Vector2(0.52, 0.30))
	b4["sim"].call("refresh_radar_detections")
	b4["sim"].call("advance_hours", 2.0)
	var sites4: Array = b4["state"].get("mission_sites") as Array
	t.expect_eq(sites4.size(), 1, "construct_outpost spawns 1 mission site")
	if sites4.size() == 1:
		t.expect_eq(str((sites4[0] as Dictionary).get("mission_type", "")), "alien_outpost", "construct_outpost spawns alien_outpost site")

	# raid -> city_crisis; expiring unengaged adds +6 alien_control on cadet
	var b5: Dictionary = _new_sim_and_state(rs_script, sim_script, game_data)
	b5["sim"].call("spawn_ufo", "raid", 2, Vector2(0.50, 0.30), Vector2(0.52, 0.30))
	b5["sim"].call("refresh_radar_detections")
	b5["sim"].call("advance_hours", 2.0)
	var sites5: Array = b5["state"].get("mission_sites") as Array
	t.expect_eq(sites5.size(), 1, "raid spawns 1 mission site")
	if sites5.size() == 1:
		t.expect_eq(str((sites5[0] as Dictionary).get("mission_type", "")), "city_crisis", "raid spawns city_crisis mission site")
	b5["sim"].call("advance_hours", 26.0)
	t.expect_eq((b5["state"].get("mission_sites") as Array).size(), 0, "expired city_crisis site is removed")
	t.expect_eq(int(b5["state"].get("alien_control")), 9, "ignoring city_crisis until expiration adds +9 alien_control on cadet")


func _test_fighter_interception_and_transport_loop(t: TestContext, rs_script: Script, sim_script: Script, game_data: Node) -> void:
	var crit_seed: int = _find_seed_for_roll_range(1, 20)
	var bundle: Dictionary = _new_sim_and_state(rs_script, sim_script, game_data, crit_seed)
	var state: Variant = bundle["state"]
	var sim: Variant = bundle["sim"]

	# Spawn detected UFO inside HQ radar
	var ufo: Dictionary = sim.call("spawn_ufo", "harvest", 1, Vector2(0.56, 0.28), Vector2(0.65, 0.28)) as Dictionary
	var ufo_id: String = str(ufo["id"])
	sim.call("refresh_radar_detections")
	t.expect_true(bool((state.call("get_ufo", ufo_id) as Dictionary).get("detected", false)), "UFO inside HQ radar is detected")

	var dispatch_f: Dictionary = sim.call("dispatch_fighter", "fighter_1", "vega", ufo_id) as Dictionary
	t.expect_true(bool(dispatch_f.get("ok", false)), "dispatch_fighter succeeds for Vega + fighter_1")

	var intercept_ev: Dictionary = {}
	for _i: int in range(30):
		var evs: Array = sim.call("advance_hours", 0.5) as Array
		if _has_event_type(evs, "interception_ready"):
			intercept_ev = _find_event(evs, "interception_ready")
			break
	t.expect_false(intercept_ev.is_empty(), "fighter contact emits interception_ready")
	t.expect_true(bool(intercept_ev.get("auto_pause", false)), "interception_ready requests auto_pause")

	# Resolve with critical-hit RNG seed -> crash_landed spawns crashed_ufo site
	var res: Dictionary = sim.call("resolve_fighter_interception", "fighter_1", ufo_id, "overcharge_laser") as Dictionary
	t.expect_true(bool(res.get("critical", false)), "seeded interception triggers critical crash_landed outcome")
	t.expect_eq((state.get("ufos") as Array).size(), 0, "crash-landed UFO removed from active sky UFOs")

	var sites: Array = state.get("mission_sites") as Array
	t.expect_eq(sites.size(), 1, "crash-landed UFO spawns 1 mission site")
	var site_id: String = ""
	if sites.size() == 1:
		var site: Dictionary = sites[0] as Dictionary
		site_id = str(site.get("id", ""))
		t.expect_eq(str(site.get("mission_type", "")), "crashed_ufo", "spawned mission site type is crashed_ufo")

	var vega: Dictionary = state.call("get_pilot", "vega") as Dictionary
	t.expect_true(int(vega.get("xp", 0)) > 0, "Vega gains XP from successful interception")

	# Dispatch transport to crashed_ufo site
	var dispatch_t: Dictionary = sim.call("dispatch_transport", "transport_1", site_id, ["rex", "nova", "pip"]) as Dictionary
	t.expect_true(bool(dispatch_t.get("ok", false)), "dispatch_transport succeeds with 3 active soldiers")

	var mission_ev: Dictionary = {}
	for _j: int in range(30):
		var evs: Array = sim.call("advance_hours", 0.5) as Array
		if _has_event_type(evs, "mission_ready"):
			mission_ev = _find_event(evs, "mission_ready")
			break
	t.expect_false(mission_ev.is_empty(), "transport arrival emits mission_ready")
	t.expect_true(bool(mission_ev.get("auto_pause", false)), "mission_ready requests auto_pause")


func _test_funding_scaling_and_hourly_recovery(t: TestContext, rs_script: Script, sim_script: Script, game_data: Node) -> void:
	var bundle: Dictionary = _new_sim_and_state(rs_script, sim_script, game_data)
	var state: Variant = bundle["state"]
	var sim: Variant = bundle["sim"]

	var net_low: int = int(sim.call("calculate_projected_funding_net"))
	state.set("alien_control", 60)
	var net_high: int = int(sim.call("calculate_projected_funding_net"))
	t.expect_true(net_high < net_low, "projected funding net drops as alien_control rises (60 vs 0)")

	state.set("alien_control", 0)
	var credits_start: int = int(state.get("credits"))
	var evs: Array = sim.call("advance_hours", 168.0) as Array
	t.expect_true(_has_event_type(evs, "funding_received"), "168.0h cycle triggers funding_received")
	t.expect_eq(int(state.get("credits")), credits_start + net_low, "funding cycle pays projected net credits")

	# Soldier Medbay vs non-Medbay recovery comparison
	var b_no_med: Dictionary = _new_sim_and_state(rs_script, sim_script, game_data)
	var b_med: Dictionary = _new_sim_and_state(rs_script, sim_script, game_data)
	var rex_a: Dictionary = b_no_med["state"].call("get_soldier", "rex") as Dictionary
	rex_a["hp"] = 5
	rex_a["max_hp"] = 10
	var rex_b: Dictionary = b_med["state"].call("get_soldier", "rex") as Dictionary
	rex_b["hp"] = 5
	rex_b["max_hp"] = 10
	var hq_b: Dictionary = b_med["state"].call("get_base", "base_hq") as Dictionary
	(hq_b["facilities"] as Array).append("medbay")

	b_no_med["sim"].call("advance_hours", 6.0)
	b_med["sim"].call("advance_hours", 6.0)
	t.expect_true(
		int((b_med["state"].call("get_soldier", "rex") as Dictionary)["hp"]) > int((b_no_med["state"].call("get_soldier", "rex") as Dictionary)["hp"]),
		"wounded soldier recovers faster with Medbay than without Medbay"
	)

	# Fighter repair over game hours
	var fighter: Dictionary = state.call("get_fighter", "fighter_1") as Dictionary
	fighter["hp"] = 6
	fighter["status"] = "ready"
	sim.call("advance_hours", 4.0)
	t.expect_true(int(fighter["hp"]) > 6, "damaged fighter repairs HP over 4.0h at base")


func _test_apply_mission_summary_integration(t: TestContext, rs_script: Script, sim_script: Script, game_data: Node) -> void:
	var bundle: Dictionary = _new_sim_and_state(rs_script, sim_script, game_data)
	var state: Variant = bundle["state"]
	var sim: Variant = bundle["sim"]

	# Spawn landed_ufo site (acknowledge initial radar contact so advance_hours runs full 2.0h)
	sim.call("spawn_ufo", "harvest", 1, Vector2(0.50, 0.30), Vector2(0.52, 0.30))
	sim.call("refresh_radar_detections")
	sim.call("advance_hours", 2.0)
	var site_id: String = str(((state.get("mission_sites") as Array)[0] as Dictionary)["id"])

	var transport: Dictionary = state.call("get_transport", "transport_1") as Dictionary
	transport["status"] = "in_flight"
	transport["target_site_id"] = site_id

	var credits_before: int = int(state.get("credits"))
	var rex_xp_before: int = int((state.call("get_soldier", "rex") as Dictionary).get("xp", 0))
	var summary_win: Dictionary = {
		"outcome": MissionSummary.Outcome.VICTORY,
		"total_credits_earned": 250,
		"resources_earned": {"xeno_shell": 3, "plasma_core": 2},
		"alien_tech_discoveries": [
			{"item_id": "alien_ray_blaster", "name": "Alien Ray-Blaster", "is_duplicate": false, "credits_awarded": 0},
		],
		"alien_control_delta": -4,
		"alien_exhaustion_delta": 32,
		"diplomatic_trust_delta": 5,
		"soldier_stats": [
			{"id": "rex", "hp": 11, "max_hp": 14, "xp_earned": 60},
			{"id": "nova", "hp": 0, "max_hp": 10, "xp_earned": 20},
		],
	}
	# Pre-seed exhaustion near 30% reveal threshold (204 of 680 raw) before capped +19 mission win
	state.alien_war_exhaustion = 190
	var evs: Array = sim.call("apply_mission_summary", summary_win, site_id) as Array

	t.expect_eq(int(state.get("credits")), credits_before + 250, "apply_mission_summary adds total_credits_earned")
	t.expect_true(int((state.get("resources") as Dictionary).get("xeno_shell", 0)) >= 3, "apply_mission_summary adds xeno_shell")
	t.expect_true((state.get("obtained_alien_tech_ids") as Array).has("alien_ray_blaster"), "apply_mission_summary unlocks binary Alien Tech")
	t.expect_eq(int((state.call("get_soldier", "rex") as Dictionary).get("xp", 0)), rex_xp_before + 60, "apply_mission_summary adds soldier XP")
	t.expect_eq(int((state.call("get_soldier", "rex") as Dictionary).get("hp", -1)), 11, "apply_mission_summary syncs wounded HP")
	t.expect_true(bool((state.call("get_soldier", "nova") as Dictionary).get("knocked_out_for_run", false)), "apply_mission_summary flags 0 HP soldier as knocked_out_for_run")
	t.expect_eq((state.get("mission_sites") as Array).size(), 0, "apply_mission_summary removes mission site")
	t.expect_eq(str(transport.get("status", "")), "ready", "apply_mission_summary returns transport to ready")
	t.expect_true(bool((state.get("revealed_meters") as Dictionary).get("alien_exhaustion", false)), "alien_war_exhaustion >= 30 auto-reveals exhaustion meter")
	t.expect_true(_has_event_type(evs, "exhaustion_revealed"), "emits exhaustion_revealed hint event")

	# Retreat penalty
	sim.call("spawn_ufo", "harvest", 1, Vector2(0.50, 0.30), Vector2(0.52, 0.30))
	sim.call("refresh_radar_detections")
	sim.call("advance_hours", 2.0)
	var site2_id: String = str(((state.get("mission_sites") as Array)[0] as Dictionary)["id"])
	var ac_before_retreat: int = int(state.get("alien_control"))
	sim.call("apply_mission_summary", {
		"outcome": MissionSummary.Outcome.RETREAT,
		"total_credits_earned": 0,
		"resources_earned": {},
		"alien_tech_discoveries": [],
		"alien_control_delta": 0,
		"alien_exhaustion_delta": 0,
		"diplomatic_trust_delta": 0,
		"soldier_stats": [],
	}, site2_id)
	t.expect_true(int(state.get("alien_control")) > ac_before_retreat, "RETREAT applies unopposed ET alien_control penalty")
	t.expect_eq((state.get("mission_sites") as Array).size(), 0, "RETREAT removes mission site")


func _test_crisis_forecast_and_veteran_reset(t: TestContext, rs_script: Script, sim_script: Script, game_data: Node) -> void:
	var bundle: Dictionary = _new_sim_and_state(rs_script, sim_script, game_data)
	var state: Variant = bundle["state"]
	var sim: Variant = bundle["sim"]

	var f_none: Dictionary = sim.call("evaluate_crisis_forecast") as Dictionary
	t.expect_eq(str(f_none.get("level", "")), "none", "fresh run has Crisis Forecast level 'none'")

	state.set("alien_control", 72)
	var f_yellow: Dictionary = sim.call("evaluate_crisis_forecast") as Dictionary
	t.expect_eq(str(f_yellow.get("level", "")), "yellow", "alien_control=72 triggers Crisis Forecast 'yellow'")

	state.set("alien_control", 88)
	for f: Dictionary in state.get("fighters") as Array:
		f["hp"] = 0
		f["status"] = "destroyed"
	var f_red: Dictionary = sim.call("evaluate_crisis_forecast") as Dictionary
	t.expect_eq(str(f_red.get("level", "")), "red", "alien_control=88 with 0 fighters triggers Crisis Forecast 'red'")
	t.expect_true(bool(f_red.get("show_veteran_restart", false)), "red emergency exposes veteran restart option")

	# Upgrade & KO Rex + Vega, build 2nd base, unlock Alien Tech, then restart with veterans
	var rex: Dictionary = state.call("get_soldier", "rex") as Dictionary
	rex["xp"] = 180
	(rex["attributes"] as Dictionary)["brawn"] = 14
	rex["hp"] = 0
	rex["knocked_out_for_run"] = true
	if not (rex["unlocked_skills"] as Array).has("breach_charge"):
		(rex["unlocked_skills"] as Array).append("breach_charge")

	var vega: Dictionary = state.call("get_pilot", "vega") as Dictionary
	vega["xp"] = 95
	(vega["attributes"] as Dictionary)["gunnery"] = 13
	vega["hp"] = 0
	vega["knocked_out_for_run"] = true

	state.call("build_new_base", "north_america", Vector2(0.21, 0.32))
	(state.get("obtained_alien_tech_ids") as Array).append("alien_ray_blaster")

	state.call("start_new_run_with_veterans", "commander", game_data)

	t.expect_eq(str(state.get("difficulty_tier")), "commander", "veteran reset updates difficulty_tier to commander")
	t.expect_eq((state.get("bases") as Array).size(), 1, "veteran reset resets bases to 1")
	t.expect_true((state.get("obtained_alien_tech_ids") as Array).is_empty(), "veteran reset clears obtained_alien_tech_ids")
	t.expect_eq(int(state.get("alien_control")), 0, "veteran reset resets alien_control to 0")

	var rex_new: Dictionary = state.call("get_soldier", "rex") as Dictionary
	t.expect_eq(int(rex_new.get("xp", 0)), 180, "Rex keeps veteran XP across runs")
	t.expect_eq(int((rex_new.get("attributes", {}) as Dictionary).get("brawn", 0)), 14, "Rex keeps boosted brawn across runs")
	t.expect_true((rex_new.get("unlocked_skills", []) as Array).has("breach_charge"), "Rex keeps unlocked skills across runs")
	t.expect_false(bool(rex_new.get("knocked_out_for_run", true)), "Rex returns healthy next run (not KO)")
	t.expect_eq(int(rex_new.get("hp", 0)), int(rex_new.get("max_hp", -1)), "Rex returns at full HP next run")

	var vega_new: Dictionary = state.call("get_pilot", "vega") as Dictionary
	t.expect_eq(int(vega_new.get("xp", 0)), 95, "Vega keeps veteran XP across runs")
	t.expect_eq(int((vega_new.get("attributes", {}) as Dictionary).get("gunnery", 0)), 13, "Vega keeps boosted gunnery across runs")
	t.expect_false(bool(vega_new.get("knocked_out_for_run", true)), "Vega returns healthy next run (not KO)")


func _test_headless_ui_smoke(t: TestContext, rs_script: Script, sim_script: Script, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null and loc.has_method("get_locale") else "en"

	var bundle: Dictionary = _new_sim_and_state(rs_script, sim_script, game_data)
	var state: Variant = bundle["state"]
	var sim: Variant = bundle["sim"]

	# 1. GeoscapeScreen smoke check
	if ResourceLoader.exists(GEOSCAPE_SCENE_PATH):
		var gs_scene: PackedScene = ResourceLoader.load(GEOSCAPE_SCENE_PATH) as PackedScene
		var gs: Node = gs_scene.instantiate()
		tree.root.add_child(gs)
		if gs.has_method("setup_geoscape"):
			gs.call("setup_geoscape", state, sim)
		if loc != null:
			loc.call("set_locale", "default")
			var t_def: String = str(gs.call("get_hud_title_text")) if gs.has_method("get_hud_title_text") else ""
			loc.call("set_locale", "en")
			var t_en: String = str(gs.call("get_hud_title_text")) if gs.has_method("get_hud_title_text") else ""
			loc.call("set_locale", "cs")
			var t_cs: String = str(gs.call("get_hud_title_text")) if gs.has_method("get_hud_title_text") else ""
			t.expect_true(not t_def.is_empty(), "GeoscapeScreen title non-empty in 'default'")
			t.expect_true(not t_en.is_empty(), "GeoscapeScreen title non-empty in 'en'")
			t.expect_true(not t_cs.is_empty(), "GeoscapeScreen title non-empty in 'cs'")
			t.expect_ne(t_cs, t_en, "GeoscapeScreen title localizes between 'en' and 'cs'")
		tree.root.remove_child(gs)
		gs.free()

	# 2. InterceptionModal smoke check
	if ResourceLoader.exists(INTERCEPTION_MODAL_PATH) and ResourceLoader.exists(INTERCEPTION_RESOLVER_PATH):
		var im_scene: PackedScene = ResourceLoader.load(INTERCEPTION_MODAL_PATH) as PackedScene
		var im: Node = im_scene.instantiate()
		tree.root.add_child(im)
		var ufo: Dictionary = sim.call("spawn_ufo", "scout", 1, Vector2(0.5, 0.3), Vector2(0.55, 0.3)) as Dictionary
		var fighter: Dictionary = state.call("get_fighter", "fighter_1") as Dictionary
		var pilot: Dictionary = state.call("get_pilot", "vega") as Dictionary
		if im.has_method("open_interception"):
			im.call("open_interception", sim, fighter, pilot, ufo)
		if loc != null:
			loc.call("set_locale", "en")
			var h_en: String = str(im.call("get_header_title_text")) if im.has_method("get_header_title_text") else ""
			loc.call("set_locale", "cs")
			var h_cs: String = str(im.call("get_header_title_text")) if im.has_method("get_header_title_text") else ""
			t.expect_true(not h_en.is_empty(), "InterceptionModal header non-empty in 'en'")
			t.expect_true(not h_cs.is_empty(), "InterceptionModal header non-empty in 'cs'")
			t.expect_ne(h_cs, h_en, "InterceptionModal header localizes between 'en' and 'cs'")
		tree.root.remove_child(im)
		im.free()

	# 3. MissionScreen smoke check
	if ResourceLoader.exists(MISSION_SCENE_PATH):
		var ms_scene: PackedScene = ResourceLoader.load(MISSION_SCENE_PATH) as PackedScene
		var ms: Node = ms_scene.instantiate()
		tree.root.add_child(ms)
		var squad: Array[Dictionary] = state.call("prepare_mission_squad", ["rex", "nova", "pip"], game_data) as Array[Dictionary]
		var site: Dictionary = {"id": "smoke_site", "mission_type": "landed_ufo", "difficulty_tier": "cadet", "max_tier": 2}
		if ms.has_method("start_mission"):
			ms.call("start_mission", state, site, squad)
		if loc != null:
			loc.call("set_locale", "en")
			var m_en: String = str(ms.call("get_mission_title_text")) if ms.has_method("get_mission_title_text") else ""
			loc.call("set_locale", "cs")
			var m_cs: String = str(ms.call("get_mission_title_text")) if ms.has_method("get_mission_title_text") else ""
			t.expect_true(not m_en.is_empty(), "MissionScreen title non-empty in 'en'")
			t.expect_true(not m_cs.is_empty(), "MissionScreen title non-empty in 'cs'")
			t.expect_ne(m_cs, m_en, "MissionScreen title localizes between 'en' and 'cs'")
		tree.root.remove_child(ms)
		ms.free()

	if loc != null and loc.has_method("set_locale"):
		loc.call("set_locale", prev_loc)
