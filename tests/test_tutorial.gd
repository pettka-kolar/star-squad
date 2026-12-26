# res://tests/test_tutorial.gd
# Test-first QA suite for TutorialManager, SaveManager "tutorial" persistence,
# and headless TutorialOverlay lifecycle across default/en/cs locales.
extends RefCounted

const TEST_SAVE_DIR: String = "user://qa_tutorial_saves"
const TUTORIAL_MANAGER_PATH: String = "res://scripts/ui/tutorial_manager.gd"
const TUTORIAL_OVERLAY_SCENE_PATH: String = "res://scenes/ui/tutorial_overlay.tscn"


func run(t: TestContext, _game_data: Node) -> bool:
	_cleanup_test_dir()

	t.expect_true(ResourceLoader.exists(TUTORIAL_MANAGER_PATH), "TutorialManager script exists at res://scripts/ui/tutorial_manager.gd")
	t.expect_true(ResourceLoader.exists(TUTORIAL_OVERLAY_SCENE_PATH), "TutorialOverlay scene exists at res://scenes/ui/tutorial_overlay.tscn")

	if ResourceLoader.exists(TUTORIAL_MANAGER_PATH):
		var mgr_script: GDScript = ResourceLoader.load(TUTORIAL_MANAGER_PATH) as GDScript
		t.expect_true(mgr_script != null, "TutorialManager script loads cleanly")
		if mgr_script != null:
			_test_catalog_and_state_logic(t, mgr_script)
			_test_save_manager_persistence(t, mgr_script)
			if ResourceLoader.exists(TUTORIAL_OVERLAY_SCENE_PATH):
				_test_tutorial_overlay_smoke(t, mgr_script)

	_cleanup_test_dir()
	return true


func _test_catalog_and_state_logic(t: TestContext, mgr_script: GDScript) -> void:
	var mgr: RefCounted = mgr_script.new()
	var expected_groups: Dictionary = {
		"geoscape": ["geo_radar_clock", "geo_interception", "geo_deploy_squad"],
		"mission": ["mission_hex_explore", "mission_skills_odds", "mission_retry_retreat"],
		"soldiers": ["base_roster_medbay"],
		"interceptors": ["interceptors_hangar"],
		"research": ["base_research_lab"],
		"manufacturing": ["base_workshop_storage"],
		"base_building": ["base_buildings_opedia"],
	}
	var valid_speakers: Array[String] = ["pilot_vega", "sniper_nova", "assault_rex", "tech_pip"]

	var seen_ids: Dictionary = {}
	var total_steps: int = 0
	for group_id: String in expected_groups:
		var steps: Array = mgr.call("get_all_steps_for_group", group_id) as Array
		var want_ids: Array = expected_groups[group_id] as Array
		t.expect_eq(steps.size(), want_ids.size(), "Group '%s' contains %d steps" % [group_id, want_ids.size()])
		for raw_step: Variant in steps:
			var step: Dictionary = raw_step as Dictionary
			var sid: String = str(step.get("id", ""))
			t.expect_true(want_ids.has(sid), "Step '%s' belongs to group '%s'" % [sid, group_id])
			t.expect_false(seen_ids.has(sid), "Step id '%s' is unique" % sid)
			seen_ids[sid] = true
			t.expect_true(valid_speakers.has(str(step.get("speaker_id", ""))), "Step '%s' has valid speaker_id" % sid)
			t.expect_false(str(step.get("title_key", "")).is_empty(), "Step '%s' has title_key" % sid)
			t.expect_false(str(step.get("body_key", "")).is_empty(), "Step '%s' has body_key" % sid)
			t.expect_false(str(step.get("spotlight_target_id", "")).is_empty(), "Step '%s' has spotlight_target_id" % sid)
			total_steps += 1
	t.expect_eq(total_steps, 11, "Tutorial catalog contains exactly 11 steps")

	# Pending & deduplication across mission and all 5 dedicated management groups
	var pending_mis: Array = mgr.call("get_pending_steps_for_group", "mission") as Array
	t.expect_eq(pending_mis.size(), 3, "Fresh mission group has 3 pending steps")
	for mgmt_group: String in ["soldiers", "interceptors", "research", "manufacturing", "base_building"]:
		t.expect_eq((mgr.call("get_pending_steps_for_group", mgmt_group) as Array).size(), 1, "Fresh '%s' group has 1 pending step" % mgmt_group)

	mgr.call("mark_step_seen", "mission_hex_explore")
	t.expect_true(bool(mgr.call("is_step_seen", "mission_hex_explore")), "mark_step_seen marks step seen")
	var pending_after: Array = mgr.call("get_pending_steps_for_group", "mission") as Array
	t.expect_eq(pending_after.size(), 2, "Pending count drops to 2 after marking 1 step seen")

	var trig1: Dictionary = mgr.call("get_trigger_step", "mission_retry_retreat") as Dictionary
	t.expect_eq(str(trig1.get("id", "")), "mission_retry_retreat", "get_trigger_step returns unseen retry tip")
	mgr.call("mark_step_seen", "mission_retry_retreat")
	var trig2: Dictionary = mgr.call("get_trigger_step", "mission_retry_retreat") as Dictionary
	t.expect_true(trig2.is_empty(), "get_trigger_step does not repeat seen step")

	# Disable auto-tips suppresses pending & trigger while get_all_steps_for_group still works
	mgr.call("set_enabled", false)
	t.expect_false(bool(mgr.call("is_enabled")), "set_enabled(false) updates enabled flag")
	for mgmt_group: String in ["soldiers", "interceptors", "research", "manufacturing", "base_building"]:
		t.expect_eq((mgr.call("get_pending_steps_for_group", mgmt_group) as Array).size(), 0, "Disabled tutorial suppresses pending for '%s'" % mgmt_group)
		t.expect_eq((mgr.call("get_all_steps_for_group", mgmt_group) as Array).size(), 1, "On-demand Help still returns 1 step for '%s' when disabled" % mgmt_group)
	t.expect_true((mgr.call("get_trigger_step", "geo_interception") as Dictionary).is_empty(), "Disabled tutorial suppresses trigger step")

	# Reset re-enables and clears seen across all 11 steps
	mgr.call("reset_tutorials")
	t.expect_true(bool(mgr.call("is_enabled")), "reset_tutorials re-enables tutorial")
	t.expect_eq((mgr.call("get_pending_steps_for_group", "mission") as Array).size(), 3, "reset_tutorials clears all mission steps")
	t.expect_eq((mgr.call("get_pending_steps_for_group", "interceptors") as Array).size(), 1, "reset_tutorials clears interceptors_hangar")
	t.expect_eq((mgr.call("get_pending_steps_for_group", "base_building") as Array).size(), 1, "reset_tutorials clears base_buildings_opedia")

	# Skip all disables and marks all 11 seen
	mgr.call("skip_all_tutorials")
	t.expect_false(bool(mgr.call("is_enabled")), "skip_all_tutorials disables auto-tips")
	t.expect_true(bool(mgr.call("is_step_seen", "base_roster_medbay")), "skip_all_tutorials marks base_roster_medbay seen")
	t.expect_true(bool(mgr.call("is_step_seen", "interceptors_hangar")), "skip_all_tutorials marks interceptors_hangar seen")
	t.expect_true(bool(mgr.call("is_step_seen", "base_buildings_opedia")), "skip_all_tutorials marks base_buildings_opedia seen")
	t.expect_true(bool(mgr.call("is_step_seen", "geo_radar_clock")), "skip_all_tutorials marks geo_radar_clock seen")


func _test_save_manager_persistence(t: TestContext, mgr_script: GDScript) -> void:
	_cleanup_test_dir()
	var sm := SaveManager.new(TEST_SAVE_DIR)
	var profile: Dictionary = SaveManager.create_default_profile()

	var mgr: RefCounted = mgr_script.new()
	mgr.call("mark_step_seen", "geo_radar_clock")
	mgr.call("mark_step_seen", "mission_hex_explore")
	mgr.call("set_enabled", false)
	profile["tutorial"] = mgr.call("to_save_dict") as Dictionary
	t.expect_true(sm.save_profile(profile), "save_profile persists tutorial state")

	var loaded_res: Dictionary = sm.load_profile()
	t.expect_true(bool(loaded_res.get("ok", false)), "load_profile succeeds with tutorial state")
	var loaded_tut: Dictionary = (loaded_res.get("profile", {}) as Dictionary).get("tutorial", {}) as Dictionary
	t.expect_false(bool(loaded_tut.get("enabled", true)), "Reloaded tutorial preserves enabled == false")
	var seen: Array = loaded_tut.get("seen_steps", []) as Array
	t.expect_eq(seen.size(), 2, "Reloaded tutorial preserves 2 seen_steps")
	t.expect_true(seen.has("geo_radar_clock") and seen.has("mission_hex_explore"), "Reloaded tutorial preserves exact step IDs")

	# Legacy profile without "tutorial" hydrates defaults cleanly
	var legacy: Dictionary = SaveManager.create_default_profile()
	legacy.erase("tutorial")
	var abs_dir: String = ProjectSettings.globalize_path(TEST_SAVE_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var f := FileAccess.open(TEST_SAVE_DIR.path_join("profile.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(legacy, "\t"))
	f.close()

	var leg_res: Dictionary = sm.load_profile()
	t.expect_true(bool(leg_res.get("ok", false)), "Legacy profile without tutorial loads cleanly")
	var leg_tut: Dictionary = (leg_res.get("profile", {}) as Dictionary).get("tutorial", {}) as Dictionary
	t.expect_true(bool(leg_tut.get("enabled", false)), "Legacy hydration sets tutorial enabled == true")
	t.expect_eq((leg_tut.get("seen_steps", ["bad"]) as Array).size(), 0, "Legacy hydration sets seen_steps == []")

	# Legacy 9-step profile preserves old IDs and leaves the 2 new steps unseen
	var legacy9: Dictionary = SaveManager.create_default_profile()
	legacy9["tutorial"] = {
		"enabled": true,
		"seen_steps": [
			"geo_radar_clock",
			"geo_interception",
			"geo_deploy_squad",
			"mission_hex_explore",
			"mission_skills_odds",
			"mission_retry_retreat",
			"base_research_lab",
			"base_workshop_storage",
			"base_roster_medbay",
		],
	}
	var f9 := FileAccess.open(TEST_SAVE_DIR.path_join("profile.json"), FileAccess.WRITE)
	f9.store_string(JSON.stringify(legacy9, "\t"))
	f9.close()

	var leg9_res: Dictionary = sm.load_profile()
	t.expect_true(bool(leg9_res.get("ok", false)), "Legacy 9-step profile loads cleanly")
	var mgr9: RefCounted = mgr_script.new()
	mgr9.call("load_from_dict", (leg9_res.get("profile", {}) as Dictionary).get("tutorial", {}) as Dictionary)
	t.expect_true(bool(mgr9.call("is_step_seen", "base_roster_medbay")), "Legacy 9-step profile keeps base_roster_medbay seen")
	t.expect_false(bool(mgr9.call("is_step_seen", "interceptors_hangar")), "Legacy 9-step profile leaves interceptors_hangar unseen")
	t.expect_false(bool(mgr9.call("is_step_seen", "base_buildings_opedia")), "Legacy 9-step profile leaves base_buildings_opedia unseen")


func _test_tutorial_overlay_smoke(t: TestContext, mgr_script: GDScript) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return

	var packed: PackedScene = ResourceLoader.load(TUTORIAL_OVERLAY_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "TutorialOverlay scene loads as PackedScene")
	if packed == null:
		return

	var mock_target := Control.new()
	mock_target.position = Vector2(120.0, 140.0)
	mock_target.size = Vector2(500.0, 400.0)
	tree.root.add_child(mock_target)

	var overlay: Control = packed.instantiate() as Control
	tree.root.add_child(overlay)

	# Verify TooltipManager.hide_tooltip() hygiene when TutorialOverlay opens
	var tm: Node = tree.root.get_node_or_null("TooltipManager")
	if tm != null and tm.has_method("show_tooltip") and tm.has_method("is_showing"):
		tm.call("show_tooltip", {"title": "Test", "summary": "Hi", "details": ""}, Vector2(200.0, 200.0))
		t.expect_true(bool(tm.call("is_showing")), "TooltipManager shows before tutorial opens")

	var mgr: RefCounted = mgr_script.new()
	var steps: Array = mgr.call("get_all_steps_for_group", "mission") as Array
	var resolver := func(target_id: String) -> Control:
		return mock_target if target_id == "hex_board" else null

	overlay.call("show_steps", steps, mgr, resolver)
	t.expect_true(overlay.visible, "TutorialOverlay becomes visible on show_steps")
	if tm != null and tm.has_method("is_showing"):
		t.expect_false(bool(tm.call("is_showing")), "Opening TutorialOverlay hides active TooltipManager tooltip")

	for loc_code: String in ["default", "en", "cs"]:
		Loc.set_locale(loc_code)
		t.expect_false(str(overlay.call("get_title_text")).is_empty(), "TutorialOverlay title non-empty in " + loc_code)
		t.expect_false(str(overlay.call("get_body_text")).is_empty(), "TutorialOverlay body non-empty in " + loc_code)

	# Advance Next -> Back -> Next -> Next -> Got It!
	var next_btn: Button = overlay.call("get_next_button") as Button
	var back_btn: Button = overlay.call("get_back_button") as Button
	t.expect_true(back_btn.disabled, "Back button disabled on step 1")
	next_btn.pressed.emit()
	t.expect_false(back_btn.disabled, "Back button enabled on step 2")
	back_btn.pressed.emit()
	t.expect_true(back_btn.disabled, "Back button returns to step 1")
	next_btn.pressed.emit()
	next_btn.pressed.emit()
	next_btn.pressed.emit()
	t.expect_false(overlay.visible, "Final Got It! click closes TutorialOverlay")
	t.expect_true(bool(mgr.call("is_step_seen", "mission_hex_explore")), "Completing overlay marks steps seen")

	# Test Skip All Tips
	mgr.call("reset_tutorials")
	overlay.call("show_steps", steps, mgr, resolver)
	var skip_btn: Button = overlay.call("get_skip_button") as Button
	skip_btn.pressed.emit()
	t.expect_false(overlay.visible, "Skip All Tips closes TutorialOverlay")
	t.expect_false(bool(mgr.call("is_enabled")), "Skip All Tips disables TutorialManager")

	# Headless 8-screen spotlight & locale smoke check
	_test_eight_screen_spotlights(t, tree, mgr, overlay)

	Loc.set_locale("default")
	tree.root.remove_child(overlay)
	overlay.free()
	tree.root.remove_child(mock_target)
	mock_target.free()


func _test_eight_screen_spotlights(t: TestContext, tree: SceneTree, mgr: RefCounted, overlay: Control) -> void:
	if not GameData.is_loaded:
		GameData.load_all_data()
	if not Loc.is_loaded:
		Loc.load_all_catalogs()

	var profile: Dictionary = SaveManager.create_default_profile()
	var run_state: RunState = RunState.create_new_run(profile, "cadet", GameData)
	var sim := GeoscapeSim.new(run_state, GameData)
	var site: Dictionary = {
		"id": "qa_tut_site",
		"type": "landed_ufo",
		"difficulty_tier": "cadet",
		"continent_id": "europe",
		"pos": Vector2(0.5, 0.3),
	}
	var squad_ids: Array[String] = []
	for s: Dictionary in run_state.soldiers:
		if squad_ids.size() < 3:
			squad_ids.append(str(s["id"]))
	var squad: Array[Dictionary] = run_state.prepare_mission_squad(squad_ids, GameData)

	var screen_specs: Array[Dictionary] = [
		{"name": "GeoscapeScreen", "path": "res://scenes/geoscape/geoscape_screen.tscn", "group": "geoscape", "targets": ["command_dock", "earth_map", "inspector"]},
		{"name": "MissionScreen", "path": "res://scenes/mission/mission_screen.tscn", "group": "mission", "targets": ["hex_board", "skills_panel", "top_bar"]},
		{"name": "SoldiersScreen", "path": "res://scenes/base/soldiers_screen.tscn", "group": "soldiers", "targets": ["dossier_panel"]},
		{"name": "InterceptorsScreen", "path": "res://scenes/base/interceptors_screen.tscn", "group": "interceptors", "targets": ["hangar_panel"]},
		{"name": "ResearchScreen", "path": "res://scenes/base/research_screen.tscn", "group": "research", "targets": ["research_panel"]},
		{"name": "ManufacturingScreen", "path": "res://scenes/base/manufacturing_screen.tscn", "group": "manufacturing", "targets": ["manufacturing_panel"]},
		{"name": "BaseBuildingScreen", "path": "res://scenes/base/base_building_screen.tscn", "group": "base_building", "targets": ["buildings_panel"]},
		{"name": "EncyclopediaScreen", "path": "res://scenes/base/encyclopedia_screen.tscn", "group": "base_building", "targets": ["buildings_panel"]},
	]

	for spec: Dictionary in screen_specs:
		var sname: String = str(spec["name"])
		var spath: String = str(spec["path"])
		var sgroup: String = str(spec["group"])
		var packed: PackedScene = ResourceLoader.load(spath) as PackedScene
		t.expect_true(packed != null, sname + " loads cleanly")
		if packed == null:
			continue
		var screen: Control = packed.instantiate() as Control
		screen.visible = true
		tree.root.add_child(screen)

		if sname == "GeoscapeScreen":
			screen.call("setup_geoscape", run_state, sim)
		elif sname == "MissionScreen":
			screen.call("start_mission", run_state, site, squad)
		else:
			screen.call("setup_screen", run_state, sim.base_ops, sim.roster_manager, "base_hq")

		for target_id: String in spec["targets"]:
			var spot: Variant = screen.call("get_tutorial_spotlight", target_id)
			t.expect_true(spot is Control and (spot as Control).is_visible_in_tree(), "%s spotlight '%s' resolves to visible Control" % [sname, target_id])

		var grp_steps: Array = mgr.call("get_all_steps_for_group", sgroup) as Array
		t.expect_true(not grp_steps.is_empty(), "%s has tutorial steps for group '%s'" % [sname, sgroup])
		var resolver := func(tid: String) -> Control:
			return screen.call("get_tutorial_spotlight", tid) as Control
		overlay.call("show_steps", grp_steps, mgr, resolver)
		for loc_code: String in ["default", "en", "cs"]:
			Loc.set_locale(loc_code)
			t.expect_false(str(overlay.call("get_title_text")).is_empty(), "%s overlay title non-empty (%s)" % [sname, loc_code])
			t.expect_false(str(overlay.call("get_body_text")).is_empty(), "%s overlay body non-empty (%s)" % [sname, loc_code])
		overlay.call("dismiss")

		tree.root.remove_child(screen)
		screen.free()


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
