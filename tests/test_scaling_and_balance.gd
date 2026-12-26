# res://tests/test_scaling_and_balance.gd
# Test-first QA suite for GDD v1.3 Scaling & Balance Overhaul:
#   - 5 distinct Interceptor hull classes & 4 escalating UFO classes
#   - Centralized balance.json (580 Exhaustion / 500 Trust, per-mission caps, anti-2-mission rush)
#   - Multi-slot fighter upgrade pods (1 / 2 / 3) & craft-to-hangar manufacturing
#   - Legacy save hydration (hull_id, upgrade_id -> upgrades, ufo_class_id, grid_size)
#   - Headless UI smoke checks across default, en, cs
extends RefCounted


func run(t: TestContext, game_data: Node) -> bool:
	_test_data_loading(t, game_data)
	_test_no_two_mission_rush_victory(t, game_data)
	_test_caps_pct_and_harassment_victory(t, game_data)
	_test_interceptor_hulls_and_multi_slots(t, game_data)
	_test_craft_manufacturing_to_hangar(t, game_data)
	_test_ufo_class_escalation(t, game_data)
	_test_legacy_save_hydration(t, game_data)
	_test_generated_art_and_craft_icons(t, game_data)
	_test_ui_smoke(t, game_data)
	return true


func _test_data_loading(t: TestContext, game_data: Node) -> void:
	t.expect_true(bool(game_data.call("load_all_data")), "GameData.load_all_data() succeeds with interceptors & balance")
	t.expect_true(game_data.has_method("get_interceptor_hull"), "GameData exposes get_interceptor_hull()")
	t.expect_true(game_data.has_method("get_ufo_class"), "GameData exposes get_ufo_class()")
	t.expect_true(game_data.has_method("get_balance_value"), "GameData exposes get_balance_value()")
	if not game_data.has_method("get_interceptor_hull"):
		return
	var hulls: Array = game_data.call("get_all_interceptor_hulls") as Array
	var ufos: Array = game_data.call("get_all_ufo_classes") as Array
	var manufs: Dictionary = game_data.get("manufacturables_by_id") as Dictionary
	t.expect_eq(hulls.size(), 5, "5 Interceptor hull classes loaded")
	t.expect_eq(ufos.size(), 4, "4 UFO classes loaded")
	t.expect_eq(manufs.size(), 50, "50 manufacturables loaded (49 + craft_squad_transport)")
	t.expect_eq(int(game_data.call("get_balance_value", "victory_meters.alien_war_exhaustion_target", 0)), 680, "balance.json exhaustion target is 680")
	t.expect_eq(int(game_data.call("get_balance_value", "victory_meters.diplomatic_trust_target", 0)), 580, "balance.json diplomatic trust target is 580")


func _test_no_two_mission_rush_victory(t: TestContext, game_data: Node) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var sim := GeoscapeSim.new(state, game_data, rng)
	sim.auto_spawning_enabled = false

	# Clear 2 high-exhaustion landed_ufo missions + destroy 2 early UFOs
	for i: int in range(2):
		var site: Dictionary = {"id": "m_%d" % i, "mission_type": "landed_ufo", "expire_penalty": 3}
		state.mission_sites.append(site)
		sim.apply_mission_summary({
			"outcome": MissionSummary.Outcome.VICTORY,
			"total_credits_earned": 150,
			"resources_earned": {},
			"alien_tech_discoveries": [],
			"alien_control_delta": -3,
			"alien_exhaustion_delta": 55,
			"diplomatic_trust_delta": 0,
			"soldier_stats": [],
		}, "m_%d" % i)
		# Add 2 early UFO destruction exhaustion bursts
		var ufo_class: Dictionary = game_data.call("get_ufo_class", "ufo_scout") as Dictionary if game_data.has_method("get_ufo_class") else {}
		var u_exh: int = int(ufo_class.get("destroy_exhaustion", 10))
		state.alien_war_exhaustion += u_exh

	var exh_pct: int = int(state.call("get_exhaustion_pct", game_data)) if state.has_method("get_exhaustion_pct") else state.alien_war_exhaustion
	t.expect_true(exh_pct < 25, "2 missions + 2 UFOs stay well below 25%% exhaustion (got %d%%)" % exh_pct)
	t.expect_eq(state.run_status, "active", "Run remains active after 2 high-exhaustion missions")

	# Clear 2 Envoy-heavy missions
	for j: int in range(2):
		var site_d: Dictionary = {"id": "md_%d" % j, "mission_type": "landed_ufo", "expire_penalty": 3}
		state.mission_sites.append(site_d)
		sim.apply_mission_summary({
			"outcome": MissionSummary.Outcome.VICTORY,
			"total_credits_earned": 150,
			"resources_earned": {},
			"alien_tech_discoveries": [],
			"alien_control_delta": -3,
			"alien_exhaustion_delta": 0,
			"diplomatic_trust_delta": 60,
			"soldier_stats": [],
		}, "md_%d" % j)

	var trust_pct: int = int(state.call("get_diplomatic_trust_pct", game_data)) if state.has_method("get_diplomatic_trust_pct") else state.diplomatic_trust
	t.expect_true(trust_pct < 25, "2 Envoy-heavy missions stay well below 25%% diplomatic trust (got %d%%)" % trust_pct)
	t.expect_eq(state.run_status, "active", "Run remains active after 2 Envoy-heavy missions")


func _test_caps_pct_and_harassment_victory(t: TestContext, game_data: Node) -> void:
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var sim := GeoscapeSim.new(state, game_data)
	sim.auto_spawning_enabled = false

	state.mission_sites.append({"id": "cap_1", "mission_type": "landed_ufo", "expire_penalty": 3})
	sim.apply_mission_summary({
		"outcome": MissionSummary.Outcome.VICTORY,
		"alien_exhaustion_delta": 99,
		"diplomatic_trust_delta": 99,
	}, "cap_1")
	t.expect_eq(state.alien_war_exhaustion, 19, "Standard mission exhaustion capped at 19 raw")
	t.expect_eq(state.diplomatic_trust, 19, "Standard mission diplomatic trust capped at 19 raw")

	# Auto-reveal at >= 30% (204 raw of 680)
	state.alien_war_exhaustion = 190
	state.mission_sites.append({"id": "rev_1", "mission_type": "landed_ufo", "expire_penalty": 3})
	var evs: Array[Dictionary] = sim.apply_mission_summary({
		"outcome": MissionSummary.Outcome.VICTORY,
		"alien_exhaustion_delta": 19,
	}, "rev_1")
	t.expect_true(bool(state.revealed_meters.get("alien_exhaustion", false)), "Exhaustion reveals at >= 30%% (204 raw)")
	var saw_rev: bool = false
	for ev: Dictionary in evs:
		if str(ev.get("type", "")) == "exhaustion_revealed":
			saw_rev = true
	t.expect_true(saw_rev, "exhaustion_revealed event emitted at 30%% threshold")

	# Does NOT trigger Harassment Victory at 679 raw
	state.alien_war_exhaustion = 679
	sim.advance_hours(0.5)
	t.expect_eq(state.run_status, "active", "Harassment Victory does not trigger at 679/680 raw")

	# Triggers Harassment Victory at 680 raw (100%)
	state.alien_war_exhaustion = 680
	sim.advance_hours(0.5)
	t.expect_eq(state.run_status, "victory_exhaustion", "Harassment Victory triggers at 680/680 raw (100%%)")


func _test_interceptor_hulls_and_multi_slots(t: TestContext, game_data: Node) -> void:
	if not RunState.new().has_method("add_fighter_from_hull"):
		t.expect_true(false, "RunState exposes add_fighter_from_hull()")
		return
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var roster := RosterManager.new(game_data)

	var sky: Dictionary = state.fighters[0]
	var falcon: Dictionary = state.call("add_fighter_from_hull", "swift_falcon", "base_hq", game_data) as Dictionary
	var titan: Dictionary = state.call("add_fighter_from_hull", "titan_gunship", "base_hq", game_data) as Dictionary
	var phoenix: Dictionary = state.call("add_fighter_from_hull", "star_phoenix", "base_hq", game_data) as Dictionary

	t.expect_true(float(falcon.get("speed", 0.0)) > float(sky.get("speed", 0.0)), "swift_falcon faster than sky_dart_mk1")
	t.expect_true(float(sky.get("speed", 0.0)) > float(titan.get("speed", 0.0)), "sky_dart_mk1 faster than titan_gunship")
	t.expect_eq(int(titan.get("max_hp", 0)), 16, "titan_gunship has 16 max_hp")
	t.expect_eq(int(phoenix.get("max_hp", 0)), 18, "star_phoenix has 18 max_hp")

	# Pod slot enforcement: sky_dart_mk1=1, titan_gunship=2, star_phoenix=3
	state.storage["fighter_laser_pod"] = 5
	state.storage["fighter_jammer_pod"] = 5
	state.storage["fighter_plasma_torpedo"] = 5

	t.expect_true(bool(roster.install_fighter_upgrade(state, sky, "fighter_laser_pod").get("ok", false)), "sky_dart_mk1 accepts pod 1")
	var sky_2: Dictionary = roster.install_fighter_upgrade(state, sky, "fighter_jammer_pod")
	t.expect_false(bool(sky_2.get("ok", true)), "sky_dart_mk1 rejects 2nd pod (cap=1)")
	t.expect_eq(str(sky_2.get("reason_key", "")), "base.error.pod_slots_full", "returns pod_slots_full reason key")

	t.expect_true(bool(roster.install_fighter_upgrade(state, titan, "fighter_laser_pod").get("ok", false)), "titan_gunship accepts pod 1")
	t.expect_true(bool(roster.install_fighter_upgrade(state, titan, "fighter_jammer_pod").get("ok", false)), "titan_gunship accepts pod 2")
	t.expect_false(bool(roster.install_fighter_upgrade(state, titan, "fighter_plasma_torpedo").get("ok", true)), "titan_gunship rejects 3rd pod (cap=2)")

	t.expect_true(bool(roster.install_fighter_upgrade(state, phoenix, "fighter_laser_pod").get("ok", false)), "star_phoenix accepts pod 1")
	t.expect_true(bool(roster.install_fighter_upgrade(state, phoenix, "fighter_jammer_pod").get("ok", false)), "star_phoenix accepts pod 2")
	t.expect_true(bool(roster.install_fighter_upgrade(state, phoenix, "fighter_plasma_torpedo").get("ok", false)), "star_phoenix accepts pod 3")

	# Hull damage_reduction check on failed interception
	var ir := InterceptionResolver.new(game_data)
	var ufo_harv: Dictionary = {"id": "u1", "ufo_class_id": "ufo_harvester", "ufo_type": "harvester_barge", "tier": 2}
	var pilot: Dictionary = state.get_pilot("vega")
	var p_sky: Dictionary = ir.evaluate_pilot_skills(pilot, sky, ufo_harv, "cadet")[0]
	var p_titan: Dictionary = ir.evaluate_pilot_skills(pilot, titan, ufo_harv, "cadet")[0]
	t.expect_eq(int(p_titan["fail_damage_preview"]), maxi(1, int(p_sky["fail_damage_preview"]) - 1), "titan_gunship reduces fail damage by 1")


func _test_craft_manufacturing_to_hangar(t: TestContext, game_data: Node) -> void:
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var ops := BaseOpsManager.new(game_data)
	state.researched_tech_ids.append("advanced_terran_metallurgy")
	state.credits = 2000
	state.resources["titan_alloy"] = 20
	state.resources["steelite"] = 20
	state.resources["volt_cells"] = 20

	var before_cnt: int = state.fighters.size()
	var start_res: Dictionary = ops.start_manufacturing(state, "craft_titan_gunship", 1, 5)
	t.expect_true(bool(start_res.get("ok", false)), "start_manufacturing accepts craft_titan_gunship")
	var evs: Array[Dictionary] = ops.tick_manufacturing(state, 20.0)
	t.expect_eq(state.fighters.size(), before_cnt + 1, "Completed craft_titan_gunship adds new fighter to hangar")
	var saw_craft: bool = false
	for ev: Dictionary in evs:
		if str(ev.get("type", "")) == "craft_built" and str(ev.get("hull_id", "")) == "titan_gunship":
			saw_craft = true
	t.expect_true(saw_craft, "tick_manufacturing emits craft_built event for titan_gunship")
	if state.fighters.size() > before_cnt:
		var built_f: Dictionary = state.fighters[state.fighters.size() - 1]
		t.expect_eq(str(built_f.get("hull_id", "")), "titan_gunship", "New fighter has hull_id == titan_gunship")
		t.expect_eq(int(built_f.get("max_hp", 0)), 16, "New titan_gunship starts with 16 max_hp")
		t.expect_eq(int(built_f.get("hp", 0)), 16, "New titan_gunship starts at full HP")


func _test_ufo_class_escalation(t: TestContext, game_data: Node) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var sim := GeoscapeSim.new(state, game_data, rng)

	# Day 0, 0 missions -> only ufo_scout
	var early_classes: Dictionary = {}
	for _i: int in range(10):
		var u: Dictionary = sim.spawn_ufo("", 1)
		early_classes[str(u.get("ufo_class_id", ""))] = true
	t.expect_true(early_classes.has("ufo_scout") and early_classes.size() == 1, "Day 0 spawns strictly ufo_scout (got: %s)" % str(early_classes.keys()))

	# Day 25, 18 missions -> unlocks ufo_harvester, ufo_raider, ufo_battleship
	state.game_hours = 25.0 * 24.0
	state.run_stats["missions_won"] = 18
	var late_classes: Dictionary = {}
	for _j: int in range(60):
		var u2: Dictionary = sim.spawn_ufo("", 3)
		late_classes[str(u2.get("ufo_class_id", ""))] = true
	t.expect_true(late_classes.has("ufo_battleship"), "Late game unlocks ufo_battleship")
	t.expect_true(late_classes.has("ufo_raider"), "Late game unlocks ufo_raider")
	t.expect_true(late_classes.has("ufo_harvester"), "Late game unlocks ufo_harvester")


func _test_legacy_save_hydration(t: TestContext, game_data: Node) -> void:
	var legacy_save: Dictionary = {
		"difficulty_tier": "cadet",
		"game_hours": 12.0,
		"credits": 500,
		"fighters": [
			{
				"id": "fighter_old",
				"name": "Old Jet",
				"base_id": "base_hq",
				"hp": 10,
				"max_hp": 10,
				"upgrade_id": "fighter_laser_pod",
				"status": "ready",
				"pos": [0.51, 0.27],
				"target_pos": [0.51, 0.27],
			},
		],
		"ufos": [
			{
				"id": "ufo_old",
				"goal": "scout",
				"tier": 1,
				"pos": [0.40, 0.30],
				"target_pos": [0.51, 0.27],
				"continent_id": "europe",
				"detected": true,
			},
		],
	}
	var rs: RunState = RunState.from_save_dict(legacy_save, {}, game_data)
	t.expect_eq(rs.fighters.size(), 1, "Legacy save loads fighter cleanly")
	t.expect_eq(str(rs.fighters[0].get("hull_id", "")), "sky_dart_mk1", "Legacy fighter hydrates hull_id to sky_dart_mk1")
	t.expect_true((rs.fighters[0].get("upgrades", []) as Array).has("fighter_laser_pod"), "Legacy upgrade_id migrates into upgrades array")
	t.expect_eq(rs.ufos.size(), 1, "Legacy save loads UFO cleanly")
	t.expect_eq(str(rs.ufos[0].get("ufo_class_id", "")), "ufo_scout", "Legacy UFO hydrates ufo_class_id to ufo_scout")
	t.expect_eq(int(rs.ufos[0].get("grid_size", 0)), 5, "Legacy UFO hydrates grid_size to 5")


func _test_generated_art_and_craft_icons(t: TestContext, game_data: Node) -> void:
	var falcon_def: Dictionary = game_data.call("get_manufacturable", "craft_swift_falcon") as Dictionary
	var shuttle_def: Dictionary = game_data.call("get_manufacturable", "star_breacher_shuttle") as Dictionary
	t.expect_eq(
		AssetLibrary.get_manufacturable_icon("craft_swift_falcon", falcon_def),
		AssetLibrary.get_interceptor_icon("swift_falcon"),
		"craft_swift_falcon uses interceptor_swift_falcon icon"
	)
	var shuttle_tex: Texture2D = AssetLibrary.get_manufacturable_icon("star_breacher_shuttle", shuttle_def)
	t.expect_true(shuttle_tex != null, "star_breacher_shuttle icon loads")
	if ResourceLoader.exists("res://assets/icons/gear/star_breacher_shuttle.png"):
		t.expect_eq(
			shuttle_tex,
			ResourceLoader.load("res://assets/icons/gear/star_breacher_shuttle.png") as Texture2D,
			"star_breacher_shuttle loads custom gear PNG"
		)

	var sniper_tex: Texture2D = AssetLibrary.get_role_portrait("sniper")
	for pid: String in ["vega", "buzz", "kora"]:
		var p_path: String = "res://assets/portraits/pilot_%s.png" % pid
		t.expect_true(ResourceLoader.exists(p_path), "Pilot portrait exists: %s" % p_path)
		var p_tex: Texture2D = AssetLibrary.get_pilot_portrait(pid)
		t.expect_true(p_tex != null and p_tex != sniper_tex, "Pilot '%s' loads dedicated portrait distinct from sniper.png" % pid)

	var ko_path: String = "res://assets/comics/soldier_ko.png"
	t.expect_true(ResourceLoader.exists(ko_path), "soldier_ko.png comic strip exists")
	if ResourceLoader.exists(ko_path):
		var ko_tex: Texture2D = ResourceLoader.load(ko_path) as Texture2D
		t.expect_true(
			ko_tex != null and ko_tex.get_width() > 0 and ko_tex.get_height() > 0,
			"soldier_ko.png loads with valid dimensions"
		)


func _test_ui_smoke(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "default"

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	if state.has_method("add_fighter_from_hull"):
		state.call("add_fighter_from_hull", "star_phoenix", "base_hq", game_data)
	var ops := BaseOpsManager.new(game_data)
	var roster := RosterManager.new(game_data)
	var sim := GeoscapeSim.new(state, game_data)
	var ufo: Dictionary = sim.spawn_ufo("harvest", 1, Vector2(0.45, 0.30), Vector2(0.51, 0.27))
	sim.refresh_radar_detections()

	for loc_code: String in ["default", "en", "cs"]:
		if loc != null:
			loc.call("set_locale", loc_code)
		for path: String in [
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
				sc.call("select_category", "interceptors")
			t.expect_true(sc.visible, "%s instantiates cleanly in '%s'" % [path.get_file(), loc_code])
			tree.root.remove_child(sc)
			sc.free()

	var disp_packed: PackedScene = ResourceLoader.load("res://scenes/geoscape/ufo_dispatch_modal.tscn") as PackedScene
	if disp_packed != null:
		var dm: Control = disp_packed.instantiate() as Control
		tree.root.add_child(dm)
		dm.call("open_dispatch", sim, str(ufo["id"]))
		t.expect_true(dm.visible, "UfoDispatchModal opens with multi-hull roster")
		tree.root.remove_child(dm)
		dm.free()

	if loc != null:
		loc.call("set_locale", prev_loc)
