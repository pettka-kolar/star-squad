# res://tests/test_save_manager.gd
# Test-first QA suite for Persistent Save/Load (SaveManager), RunState serialization,
# all 6 Victory/Defeat terminal states, NewRunScreen, and FinaleScreen (GDD v1.1).
extends RefCounted

const TEST_SAVE_DIR: String = "user://qa_test_saves"
const SAVE_MANAGER_PATH: String = "res://scripts/persistence/save_manager.gd"
const NEW_RUN_SCENE_PATH: String = "res://scenes/ui/new_run_screen.tscn"
const FINALE_SCENE_PATH: String = "res://scenes/ui/finale_screen.tscn"


func run(t: TestContext, game_data: Node) -> bool:
	_cleanup_test_dir()

	t.expect_true(
		ResourceLoader.exists(SAVE_MANAGER_PATH),
		"SaveManager script exists at res://scripts/persistence/save_manager.gd"
	)
	if not ResourceLoader.exists(SAVE_MANAGER_PATH):
		_cleanup_test_dir()
		return true

	var save_mgr_script: GDScript = ResourceLoader.load(SAVE_MANAGER_PATH) as GDScript
	t.expect_true(save_mgr_script != null, "SaveManager script loads cleanly")
	if save_mgr_script == null:
		_cleanup_test_dir()
		return true

	_test_round_trip_serialization(t, save_mgr_script, game_data)
	_test_profile_run_separation_on_defeat(t, save_mgr_script, game_data)
	_test_all_six_terminal_states_and_trophies(t, save_mgr_script, game_data)
	_test_corrupt_json_and_version_recovery(t, save_mgr_script)
	_test_ui_smoke_new_run_and_finale(t, save_mgr_script, game_data)

	_cleanup_test_dir()
	return true


func _test_round_trip_serialization(t: TestContext, save_mgr_script: GDScript, game_data: Node) -> void:
	_cleanup_test_dir()
	var sm: RefCounted = save_mgr_script.new(TEST_SAVE_DIR)
	var profile: Dictionary = sm.call("create_default_profile") as Dictionary
	profile["preferred_locale"] = "cs"

	var state: RunState = RunState.create_new_run(profile, "hero", game_data)
	state.credits = 777
	state.game_hours = 34.5
	state.alien_control = 22
	state.alien_war_exhaustion = 35
	state.diplomatic_trust = 40
	state.revealed_meters["alien_exhaustion"] = true
	state.researched_tech_ids.append("terran_field_gadgets")
	state.obtained_alien_tech_ids.append("alien_comm_badge")
	state.storage["plasma_grenade_pack"] = 4
	state.resources["star_crystal"] = 3

	var hq: Dictionary = state.get_base("base_hq")
	var facs: Array = hq.get("facilities", []) as Array
	if not facs.has("medbay"):
		facs.append("medbay")

	var rex: Dictionary = state.get_soldier("rex")
	rex["xp"] = 120
	var rex_attrs: Dictionary = rex["attributes"] as Dictionary
	rex_attrs["brawn"] = 11
	var rex_unlocked: Array = rex["unlocked_skills"] as Array
	if not rex_unlocked.has("shield_slam"):
		rex_unlocked.append("shield_slam")

	var nova: Dictionary = state.get_soldier("nova")
	nova["hp"] = 5

	var buzz: Dictionary = state.get_pilot("buzz")
	buzz["knocked_out_for_run"] = true
	buzz["xp"] = 45

	state.ufos.append({
		"id": "ufo_9",
		"goal": "raid",
		"tier": 2,
		"pos": Vector2(0.37, 0.44),
		"target_pos": Vector2(0.71, 0.29),
		"continent_id": "asia",
		"speed": 0.032,
		"detected": true,
		"engaged": false,
	})

	state.run_stats["missions_won"] = 3
	state.run_stats["ufos_crashed"] = 2
	state.run_stats["peak_alien_control"] = 25

	profile = sm.call("sync_roster_to_profile", profile, state) as Dictionary
	t.expect_true(bool(sm.call("save_profile", profile)), "save_profile succeeds")
	t.expect_true(bool(sm.call("save_active_run", state)), "save_active_run succeeds")
	t.expect_true(bool(sm.call("has_profile")), "has_profile reports true after save")
	t.expect_true(bool(sm.call("has_active_run")), "has_active_run reports true after save")

	var preview: Dictionary = sm.call("get_active_run_preview") as Dictionary
	t.expect_true(bool(preview.get("exists", false)), "Active run preview reports exists == true")
	t.expect_eq(str(preview.get("difficulty_tier", "")), "hero", "Preview preserves difficulty_tier")
	t.expect_eq(int(preview.get("credits", 0)), 777, "Preview preserves credits")
	t.expect_eq(int(preview.get("alien_control", 0)), 22, "Preview preserves alien_control")
	t.expect_eq(int(preview.get("missions_won", 0)), 3, "Preview preserves missions_won")

	var loaded_prof_res: Dictionary = sm.call("load_profile") as Dictionary
	t.expect_true(bool(loaded_prof_res.get("ok", false)), "load_profile succeeds")
	var loaded_prof: Dictionary = loaded_prof_res.get("profile", {}) as Dictionary
	t.expect_eq(str(loaded_prof.get("preferred_locale", "")), "cs", "Profile preserves preferred_locale")

	# Ensure run-only fields are NOT persisted inside profile.json
	var prof_soldiers: Array = loaded_prof.get("persistent_soldiers", []) as Array
	var found_prof_rex: Dictionary = {}
	for ps: Variant in prof_soldiers:
		var psd: Dictionary = ps as Dictionary
		if str(psd.get("id", "")) == "rex":
			found_prof_rex = psd
	t.expect_false(found_prof_rex.has("hp"), "profile.json does not store soldier run-only hp")
	t.expect_false(found_prof_rex.has("knocked_out_for_run"), "profile.json does not store soldier KO flag")
	t.expect_false(found_prof_rex.has("weapon_id"), "profile.json does not store soldier run-only weapon_id")
	t.expect_false(found_prof_rex.has("armor_id"), "profile.json does not store soldier run-only armor_id")
	t.expect_false(found_prof_rex.has("mission_charges"), "profile.json does not store soldier mission_charges")

	var loaded_run_res: Dictionary = sm.call("load_active_run") as Dictionary
	t.expect_true(bool(loaded_run_res.get("ok", false)), "load_active_run succeeds")
	var reloaded: RunState = RunState.from_save_dict(loaded_run_res.get("data", {}) as Dictionary, loaded_prof, game_data)

	t.expect_eq(reloaded.difficulty_tier, "hero", "Reloaded difficulty_tier matches")
	t.expect_eq(reloaded.credits, 777, "Reloaded credits match as int")
	t.expect_in_range(reloaded.game_hours, 34.49, 34.51, "Reloaded game_hours match")
	t.expect_eq(reloaded.alien_control, 22, "Reloaded alien_control matches")
	t.expect_eq(reloaded.alien_war_exhaustion, 35, "Reloaded exhaustion matches")
	t.expect_eq(reloaded.diplomatic_trust, 40, "Reloaded diplomatic_trust matches")
	t.expect_true(bool(reloaded.revealed_meters.get("alien_exhaustion", false)), "Reloaded revealed_meters preserved")
	t.expect_true(reloaded.researched_tech_ids.has("terran_field_gadgets"), "Reloaded researched tech preserved")
	t.expect_true(reloaded.obtained_alien_tech_ids.has("alien_comm_badge"), "Reloaded alien tech preserved")
	t.expect_eq(int(reloaded.storage.get("plasma_grenade_pack", 0)), 4, "Reloaded storage count matches")
	t.expect_eq(int(reloaded.resources.get("star_crystal", 0)), 3, "Reloaded resource count matches")

	var r_hq: Dictionary = reloaded.get_base("base_hq")
	t.expect_true((r_hq.get("facilities", []) as Array).has("medbay"), "Reloaded HQ keeps added medbay facility")
	t.expect_true(r_hq.get("pos", null) is Vector2, "Reloaded base pos is a Vector2")

	var r_rex: Dictionary = reloaded.get_soldier("rex")
	t.expect_eq(int((r_rex["attributes"] as Dictionary).get("brawn", 0)), 11, "Reloaded Rex brawn == 11")
	t.expect_true((r_rex.get("unlocked_skills", []) as Array).has("shield_slam"), "Reloaded Rex keeps learned skill")
	t.expect_eq(int(r_rex.get("xp", 0)), 120, "Reloaded Rex XP == 120")

	var r_nova: Dictionary = reloaded.get_soldier("nova")
	t.expect_eq(int(r_nova.get("hp", 0)), 5, "Reloaded Nova preserves wounded HP == 5")

	var r_buzz: Dictionary = reloaded.get_pilot("buzz")
	t.expect_true(bool(r_buzz.get("knocked_out_for_run", false)), "Reloaded Buzz preserves KO flag")
	t.expect_eq(int(r_buzz.get("xp", 0)), 45, "Reloaded Buzz preserves XP == 45")

	var r_ufo: Dictionary = reloaded.get_ufo("ufo_9")
	t.expect_false(r_ufo.is_empty(), "Reloaded active UFO exists")
	if not r_ufo.is_empty():
		t.expect_true(r_ufo.get("pos", null) is Vector2, "Reloaded UFO pos is Vector2")
		t.expect_true(r_ufo.get("target_pos", null) is Vector2, "Reloaded UFO target_pos is Vector2")
		var u_pos: Vector2 = r_ufo["pos"] as Vector2
		var u_tgt: Vector2 = r_ufo["target_pos"] as Vector2
		t.expect_in_range(u_pos.x, 0.369, 0.371, "Reloaded UFO pos.x preserved")
		t.expect_in_range(u_pos.y, 0.439, 0.441, "Reloaded UFO pos.y preserved")
		t.expect_in_range(u_tgt.x, 0.709, 0.711, "Reloaded UFO target_pos.x preserved")
		t.expect_in_range(u_tgt.y, 0.289, 0.291, "Reloaded UFO target_pos.y preserved")

	t.expect_eq(int(reloaded.run_stats.get("missions_won", 0)), 3, "Reloaded run_stats.missions_won == 3")
	t.expect_eq(int(reloaded.run_stats.get("ufos_crashed", 0)), 2, "Reloaded run_stats.ufos_crashed == 2")
	t.expect_eq(int(reloaded.run_stats.get("peak_alien_control", 0)), 25, "Reloaded run_stats.peak_alien_control == 25")


func _test_profile_run_separation_on_defeat(t: TestContext, save_mgr_script: GDScript, game_data: Node) -> void:
	_cleanup_test_dir()
	var sm: RefCounted = save_mgr_script.new(TEST_SAVE_DIR)
	var profile: Dictionary = sm.call("create_default_profile") as Dictionary
	var state: RunState = RunState.create_new_run(profile, "commander", game_data)
	state.researched_tech_ids.append("terran_field_gadgets")
	state.storage["plasma_grenade_pack"] = 5

	var rex: Dictionary = state.get_soldier("rex")
	rex["xp"] = 200
	(rex["attributes"] as Dictionary)["brawn"] = 12
	if not (rex["unlocked_skills"] as Array).has("plasma_grenade"):
		(rex["unlocked_skills"] as Array).append("plasma_grenade")
	if not (rex["equipped_skills"] as Array).has("plasma_grenade"):
		(rex["equipped_skills"] as Array).append("plasma_grenade")
	rex["weapon_id"] = "volt_carbine"
	rex["armor_id"] = "xeno_vest"

	var nova: Dictionary = state.get_soldier("nova")
	nova["hp"] = 0
	nova["knocked_out_for_run"] = true
	nova["xp"] = 90

	sm.call("save_active_run", state)
	t.expect_true(bool(sm.call("has_active_run")), "active_run.json exists before defeat")

	var res: Dictionary = sm.call(
		"record_run_outcome",
		profile,
		{"is_victory": false, "ending_id": "alien_control", "reason": "alien_control"},
		state
	) as Dictionary
	profile = res["profile"] as Dictionary

	t.expect_false(bool(sm.call("has_active_run")), "active_run.json deleted after defeat")
	t.expect_eq(int(profile.get("runs_lost", 0)), 1, "runs_lost incremented to 1")
	t.expect_eq(int(profile.get("runs_won", 0)), 0, "runs_won remains 0")
	t.expect_eq((profile.get("discovered_endings", []) as Array).size(), 0, "No ending trophy awarded on defeat")
	t.expect_eq((profile.get("completed_difficulties", []) as Array).size(), 0, "No difficulty star awarded on defeat")
	t.expect_false(bool(res.get("is_new_ending", true)), "is_new_ending is false on defeat")

	var new_run: RunState = RunState.create_new_run(profile, "commander", game_data)
	t.expect_true(new_run.researched_tech_ids.is_empty(), "New run resets researched technologies")
	t.expect_eq(new_run.bases.size(), 1, "New run resets to 1 starting HQ base")
	var new_nova: Dictionary = new_run.get_soldier("nova")
	t.expect_false(bool(new_nova.get("knocked_out_for_run", true)), "Nova returns healthy (not KO) in new run")
	t.expect_eq(int(new_nova.get("hp", 0)), int(new_nova.get("max_hp", 10)), "Nova starts at full HP in new run")
	t.expect_eq(int(new_nova.get("xp", 0)), 90, "Nova preserves XP across runs")

	var new_rex: Dictionary = new_run.get_soldier("rex")
	t.expect_eq(int((new_rex["attributes"] as Dictionary).get("brawn", 0)), 12, "Rex keeps upgraded brawn in new run")
	t.expect_eq(str(new_rex.get("weapon_id", "bad")), "", "New run clears run-only equipped weapon")
	t.expect_eq(str(new_rex.get("armor_id", "bad")), "", "New run clears run-only equipped armor")

	var roster_mgr := RosterManager.new(game_data)
	var gate: Dictionary = roster_mgr.get_equipped_skill_status(new_run, new_rex, "plasma_grenade")
	t.expect_eq(
		str(gate.get("status", "")),
		"locked_needs_research",
		"Veteran consumable skill plasma_grenade is gated as locked_needs_research in new run"
	)


func _test_all_six_terminal_states_and_trophies(t: TestContext, save_mgr_script: GDScript, game_data: Node) -> void:
	_cleanup_test_dir()
	var sm: RefCounted = save_mgr_script.new(TEST_SAVE_DIR)
	var profile: Dictionary = sm.call("create_default_profile") as Dictionary
	profile["preferred_locale"] = "en"

	# 1. Victory: military (clearing mothership_finale)
	var s_mil: RunState = RunState.create_new_run(profile, "cadet", game_data)
	var sim_mil := GeoscapeSim.new(s_mil, game_data)
	s_mil.mission_sites.append({
		"id": "site_mothership",
		"mission_type": "mothership_finale",
		"difficulty_tier": "cadet",
		"max_tier": 4,
		"pos": Vector2(0.5, 0.5),
		"continent_id": "europe",
		"hours_remaining": 99.0,
		"expire_penalty": 0,
	})
	var ev_mil: Array[Dictionary] = sim_mil.apply_mission_summary(
		{"outcome": MissionSummary.Outcome.VICTORY, "total_credits_earned": 100},
		"site_mothership"
	)
	var end_mil: Dictionary = _find_event(ev_mil, "run_ended")
	t.expect_false(end_mil.is_empty(), "Clearing mothership_finale emits run_ended")
	t.expect_true(bool(end_mil.get("is_victory", false)), "mothership_finale is victory")
	t.expect_eq(str(end_mil.get("ending_id", "")), "military", "mothership_finale ending_id == 'military'")
	t.expect_true(bool(end_mil.get("auto_pause", false)), "run_ended auto-pauses")
	t.expect_eq(int(s_mil.run_stats.get("missions_won", 0)), 1, "run_stats increments missions_won")

	var out_mil: Dictionary = sm.call("record_run_outcome", profile, end_mil, s_mil) as Dictionary
	profile = out_mil["profile"] as Dictionary
	t.expect_true(bool(out_mil.get("is_new_ending", false)), "First military win marks is_new_ending")
	t.expect_true(bool(out_mil.get("is_new_difficulty", false)), "First cadet win marks is_new_difficulty")

	# Repeat military win on cadet to confirm no duplicates
	var out_mil2: Dictionary = sm.call("record_run_outcome", profile, end_mil, s_mil) as Dictionary
	profile = out_mil2["profile"] as Dictionary
	t.expect_false(bool(out_mil2.get("is_new_ending", true)), "Duplicate military win does not flag is_new_ending")
	t.expect_false(bool(out_mil2.get("is_new_difficulty", true)), "Duplicate cadet win does not flag is_new_difficulty")
	t.expect_eq((profile["discovered_endings"] as Array).size(), 1, "discovered_endings deduplicates military")
	t.expect_eq((profile["completed_difficulties"] as Array).size(), 1, "completed_difficulties deduplicates cadet")

	# 2. Victory: diplomacy (clearing peace_summit)
	var s_dip: RunState = RunState.create_new_run(profile, "commander", game_data)
	var sim_dip := GeoscapeSim.new(s_dip, game_data)
	s_dip.mission_sites.append({
		"id": "site_peace",
		"mission_type": "peace_summit",
		"difficulty_tier": "commander",
		"max_tier": 3,
		"pos": Vector2(0.5, 0.5),
		"continent_id": "europe",
		"hours_remaining": 99.0,
		"expire_penalty": 0,
	})
	var ev_dip: Array[Dictionary] = sim_dip.apply_mission_summary(
		{"outcome": MissionSummary.Outcome.VICTORY, "total_credits_earned": 0},
		"site_peace"
	)
	var end_dip: Dictionary = _find_event(ev_dip, "run_ended")
	t.expect_eq(str(end_dip.get("ending_id", "")), "diplomacy", "peace_summit ending_id == 'diplomacy'")
	t.expect_true(bool(end_dip.get("is_victory", false)), "peace_summit is victory")
	profile = (sm.call("record_run_outcome", profile, end_dip, s_dip) as Dictionary)["profile"] as Dictionary

	# 3. Victory: harassment (alien_war_exhaustion >= 680 target / 100%)
	var s_har: RunState = RunState.create_new_run(profile, "hero", game_data)
	var sim_har := GeoscapeSim.new(s_har, game_data)
	sim_har.auto_spawning_enabled = false
	s_har.alien_war_exhaustion = 680
	var ev_har: Array[Dictionary] = sim_har.advance_hours(0.5)
	var end_har: Dictionary = _find_event(ev_har, "run_ended")
	t.expect_eq(str(end_har.get("ending_id", "")), "harassment", "Exhaustion >= 100 ending_id == 'harassment'")
	t.expect_true(bool(end_har.get("is_victory", false)), "harassment is victory")
	profile = (sm.call("record_run_outcome", profile, end_har, s_har) as Dictionary)["profile"] as Dictionary

	t.expect_eq((profile["discovered_endings"] as Array).size(), 3, "All 3 victory endings discovered")
	t.expect_eq(int(profile.get("runs_won", 0)), 4, "runs_won == 4")
	t.expect_eq(str(profile.get("preferred_locale", "")), "en", "preferred_locale preserved across outcomes")

	# 4. Defeat: alien_control >= 100
	var s_ac: RunState = RunState.create_new_run(profile, "cadet", game_data)
	var sim_ac := GeoscapeSim.new(s_ac, game_data)
	sim_ac.auto_spawning_enabled = false
	s_ac.alien_control = 100
	var end_ac: Dictionary = _find_event(sim_ac.advance_hours(0.5), "run_ended")
	t.expect_false(bool(end_ac.get("is_victory", true)), "alien_control defeat is_victory == false")
	t.expect_eq(str(end_ac.get("ending_id", "")), "alien_control", "alien_control defeat ending_id matches")

	# 5. Defeat: bankruptcy (credits <= 0 and negative projected net)
	var s_bk: RunState = RunState.create_new_run(profile, "cadet", game_data)
	var sim_bk := GeoscapeSim.new(s_bk, game_data)
	sim_bk.auto_spawning_enabled = false
	s_bk.credits = 0
	s_bk.extra_upkeep = 9999
	var end_bk: Dictionary = _find_event(sim_bk.advance_hours(0.5), "run_ended")
	t.expect_false(bool(end_bk.get("is_victory", true)), "bankruptcy defeat is_victory == false")
	t.expect_eq(str(end_bk.get("ending_id", "")), "bankruptcy", "bankruptcy defeat ending_id matches")

	# 6. Defeat: zero_soldiers (0 active soldiers & credits < RECRUIT_SOLDIER_COST)
	var s_zs: RunState = RunState.create_new_run(profile, "cadet", game_data)
	var sim_zs := GeoscapeSim.new(s_zs, game_data)
	sim_zs.auto_spawning_enabled = false
	for sd: Dictionary in s_zs.soldiers:
		sd["hp"] = 0
		sd["knocked_out_for_run"] = true
	s_zs.credits = RunState.RECRUIT_SOLDIER_COST - 1
	var end_zs: Dictionary = _find_event(sim_zs.advance_hours(0.5), "run_ended")
	t.expect_false(bool(end_zs.get("is_victory", true)), "zero_soldiers defeat is_victory == false")
	t.expect_eq(str(end_zs.get("ending_id", "")), "zero_soldiers", "zero_soldiers defeat ending_id matches")


func _test_corrupt_json_and_version_recovery(t: TestContext, save_mgr_script: GDScript) -> void:
	_cleanup_test_dir()
	var sm: RefCounted = save_mgr_script.new(TEST_SAVE_DIR)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_SAVE_DIR))

	var p_file := FileAccess.open(TEST_SAVE_DIR.path_join("profile.json"), FileAccess.WRITE)
	p_file.store_string("{broken json")
	p_file.close()

	var r_file := FileAccess.open(TEST_SAVE_DIR.path_join("active_run.json"), FileAccess.WRITE)
	r_file.store_string("{broken json")
	r_file.close()

	var bad_prof: Dictionary = sm.call("load_profile") as Dictionary
	var bad_run: Dictionary = sm.call("load_active_run") as Dictionary
	t.expect_false(bool(bad_prof.get("ok", true)), "Corrupt profile.json returns ok == false cleanly")
	t.expect_false(bool(bad_run.get("ok", true)), "Corrupt active_run.json returns ok == false cleanly")

	# Unsupported save_version
	var v_file := FileAccess.open(TEST_SAVE_DIR.path_join("profile.json"), FileAccess.WRITE)
	v_file.store_string(JSON.stringify({"save_version": 999}))
	v_file.close()
	var bad_ver: Dictionary = sm.call("load_profile") as Dictionary
	t.expect_false(bool(bad_ver.get("ok", true)), "Unsupported save_version returns ok == false cleanly")

	# load_or_create_profile gracefully returns valid default
	var fallback: Dictionary = sm.call("load_or_create_profile") as Dictionary
	t.expect_eq(int(fallback.get("save_version", 0)), 1, "load_or_create_profile falls back to valid v1 profile")


func _test_ui_smoke_new_run_and_finale(t: TestContext, save_mgr_script: GDScript, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	t.expect_true(ResourceLoader.exists(NEW_RUN_SCENE_PATH), "new_run_screen.tscn exists")
	t.expect_true(ResourceLoader.exists(FINALE_SCENE_PATH), "finale_screen.tscn exists")
	if tree == null or not ResourceLoader.exists(NEW_RUN_SCENE_PATH) or not ResourceLoader.exists(FINALE_SCENE_PATH):
		return

	var sm: RefCounted = save_mgr_script.new(TEST_SAVE_DIR)
	var profile: Dictionary = sm.call("create_default_profile") as Dictionary
	var preview: Dictionary = {
		"exists": true,
		"difficulty_tier": "cadet",
		"game_hours": 48.0,
		"credits": 500,
		"alien_control": 15,
		"missions_won": 2,
	}

	var nr_scene: PackedScene = ResourceLoader.load(NEW_RUN_SCENE_PATH) as PackedScene
	var nr_node: Control = nr_scene.instantiate() as Control
	tree.root.add_child(nr_node)
	nr_node.call("setup_screen", profile, preview)

	for loc_code: String in ["default", "en", "cs"]:
		Loc.set_locale(loc_code)
		t.expect_false(str(nr_node.call("get_title_text")).is_empty(), "NewRunScreen title non-empty in " + loc_code)
		var badges: Array = nr_node.call("get_ending_badge_texts") as Array
		t.expect_eq(badges.size(), 3, "NewRunScreen displays 3 ending badges in " + loc_code)
		if badges.size() == 3:
			t.expect_true(str(badges[1]).contains("???"), "Hidden harassment badge shows '???' when undiscovered in " + loc_code)
			t.expect_true(str(badges[2]).contains("???"), "Hidden diplomacy badge shows '???' when undiscovered in " + loc_code)

	tree.root.remove_child(nr_node)
	nr_node.free()

	var fin_scene: PackedScene = ResourceLoader.load(FINALE_SCENE_PATH) as PackedScene
	var fin_node: Control = fin_scene.instantiate() as Control
	tree.root.add_child(fin_node)
	var state: RunState = RunState.create_new_run(profile, "cadet", game_data)
	state.soldiers[1]["knocked_out_for_run"] = true
	state.soldiers[1]["hp"] = 0

	for outcome_info: Dictionary in [
		{"is_victory": true, "ending_id": "military", "reason": "mothership_finale", "run_stats": state.run_stats},
		{"is_victory": false, "ending_id": "alien_control", "reason": "alien_control", "run_stats": state.run_stats},
	]:
		fin_node.call("setup_finale", outcome_info, state, profile, {"is_new_ending": true, "is_new_difficulty": true})
		for loc_code: String in ["default", "en", "cs"]:
			Loc.set_locale(loc_code)
			t.expect_false(
				str(fin_node.call("get_header_title_text")).is_empty(),
				"FinaleScreen header non-empty for " + str(outcome_info["ending_id"]) + " in " + loc_code
			)

	Loc.set_locale("default")
	tree.root.remove_child(fin_node)
	fin_node.free()


func _find_event(events: Array[Dictionary], event_type: String) -> Dictionary:
	for ev: Dictionary in events:
		if str(ev.get("type", "")) == event_type:
			return ev
	return {}


func _cleanup_test_dir() -> void:
	var abs_dir: String = ProjectSettings.globalize_path(TEST_SAVE_DIR)
	if not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d := DirAccess.open(abs_dir)
	if d != null:
		d.list_dir_begin()
		var fname: String = d.get_next()
		while fname != "":
			if not d.current_is_dir():
				DirAccess.remove_absolute(abs_dir.path_join(fname))
			fname = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)
