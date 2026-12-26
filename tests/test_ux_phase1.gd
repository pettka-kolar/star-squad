# res://tests/test_ux_phase1.gd
# Test-first QA suite for UX Overhaul Phase 1:
#   A. Live Shift-Expandable Tooltip System (TooltipManager + TooltipOverlay)
#   B. Dedicated OptionsModal & SaveManager persistence
#   C. Separate UFO Interception Dispatch (GeoscapeSim multi-dispatch + UfoDispatchModal)
#   D. Redesigned FullHD MissionScreen (Challenge card above 3 inline soldier skill rows)
extends RefCounted

const TEST_SAVE_DIR: String = "user://qa_ux_phase1_saves"
const TOOLTIP_SCRIPT_PATH: String = "res://scripts/autoload/tooltip_manager.gd"
const TOOLTIP_SCENE_PATH: String = "res://scenes/ui/tooltip_overlay.tscn"
const OPTIONS_SCENE_PATH: String = "res://scenes/ui/options_modal.tscn"
const DISPATCH_SCENE_PATH: String = "res://scenes/geoscape/ufo_dispatch_modal.tscn"
const MISSION_SCENE_PATH: String = "res://scenes/mission/mission_screen.tscn"


func run(t: TestContext, game_data: Node) -> bool:
	_cleanup_test_dir()

	_test_tooltip_system(t)
	_test_options_modal_and_persistence(t)
	_test_ufo_dispatch_logic_and_modal(t, game_data)
	_test_redesigned_mission_screen(t, game_data)

	_cleanup_test_dir()
	return true


func _test_tooltip_system(t: TestContext) -> void:
	t.expect_true(ResourceLoader.exists(TOOLTIP_SCRIPT_PATH), "TooltipManager script exists")
	t.expect_true(ResourceLoader.exists(TOOLTIP_SCENE_PATH), "TooltipOverlay scene exists")
	if not ResourceLoader.exists(TOOLTIP_SCRIPT_PATH) or not ResourceLoader.exists(TOOLTIP_SCENE_PATH):
		return

	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return

	var owned: bool = false
	var tm: Node = tree.root.get_node_or_null("TooltipManager")
	if tm == null:
		var tm_script: GDScript = ResourceLoader.load(TOOLTIP_SCRIPT_PATH) as GDScript
		t.expect_true(tm_script != null, "TooltipManager script loads cleanly")
		if tm_script == null:
			return
		tm = tm_script.new() as Node
		tree.root.add_child(tm)
		owned = true

	t.expect_false(bool(tm.call("is_showing")), "Tooltip starts hidden")
	t.expect_false(bool(tm.call("is_expanded")), "Tooltip starts collapsed")

	tm.call("show_tooltip", {
		"title": "Power Breach",
		"summary": "Great Match!",
		"details": "Base 40% + Attr +30%",
		"accent_color": Color(0.0, 0.831, 1.0),
	}, Vector2(400.0, 300.0))

	t.expect_true(bool(tm.call("is_showing")), "show_tooltip makes tooltip visible")
	t.expect_false(bool(tm.call("is_expanded")), "show_tooltip starts unexpanded when Shift is not held")
	t.expect_false(bool(tm.call("is_details_visible")), "Details label hidden before Shift expansion")
	t.expect_eq(str(tm.call("get_displayed_title")), "Power Breach", "Displayed title matches")
	t.expect_eq(str(tm.call("get_displayed_summary")), "Great Match!", "Displayed summary matches")

	tm.call("set_shift_expanded", true)
	t.expect_true(bool(tm.call("is_expanded")), "set_shift_expanded(true) expands tooltip")
	t.expect_true(bool(tm.call("is_details_visible")), "Details label visible when expanded")
	t.expect_true(str(tm.call("get_displayed_details")).contains("Base 40%"), "Displayed details contains formula breakdown")

	tm.call("set_shift_expanded", false)
	t.expect_false(bool(tm.call("is_expanded")), "set_shift_expanded(false) collapses tooltip")
	t.expect_false(bool(tm.call("is_details_visible")), "Details label hidden after collapsing")

	# Binding with Callable provider and clean hide/unbind/free
	var btn := Button.new()
	btn.tooltip_text = "old_native_tooltip"
	tree.root.add_child(btn)
	var provider := func() -> Dictionary:
		return {"title": "Live Btn", "summary": "Dynamic", "details": "Extra math"}
	tm.call("bind_control", btn, provider)
	t.expect_eq(btn.tooltip_text, "", "bind_control clears native tooltip_text to prevent double tooltips")
	tm.call("hide_tooltip")
	t.expect_false(bool(tm.call("is_showing")), "hide_tooltip hides overlay cleanly")

	tree.root.remove_child(btn)
	btn.free()

	if owned:
		tree.root.remove_child(tm)
		tm.free()


func _test_options_modal_and_persistence(t: TestContext) -> void:
	t.expect_true(ResourceLoader.exists(OPTIONS_SCENE_PATH), "OptionsModal scene exists")
	if not ResourceLoader.exists(OPTIONS_SCENE_PATH):
		return

	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var am: Node = tree.root.get_node_or_null("AudioManager")
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_settings: Dictionary = (am.call("get_settings") as Dictionary).duplicate(true) if am != null else {}
	var prev_locale: String = str(loc.call("get_locale")) if loc != null else "default"

	var packed: PackedScene = ResourceLoader.load(OPTIONS_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "options_modal.tscn loads cleanly")
	if packed == null:
		return

	var modal: Control = packed.instantiate() as Control
	tree.root.add_child(modal)

	var tut_mgr := TutorialManager.new()
	tut_mgr.mark_step_seen("geo_radar_clock")
	modal.call("open_options", tut_mgr, true)
	t.expect_true(modal.visible, "OptionsModal becomes visible on open_options()")

	var save_title_btn: Button = modal.call("get_save_and_title_button") as Button
	t.expect_true(save_title_btn != null and save_title_btn.visible, "Save & Return to Title visible when enabled")

	var mute_toggle: CheckButton = modal.call("get_mute_toggle") as CheckButton
	var sfx_slider: HSlider = modal.call("get_sfx_slider") as HSlider
	var music_slider: HSlider = modal.call("get_music_slider") as HSlider
	var voice_toggle: CheckButton = modal.call("get_voice_toggle") as CheckButton
	var voice_slider: HSlider = modal.call("get_voice_slider") as HSlider
	var shake_toggle: CheckButton = modal.call("get_shake_toggle") as CheckButton
	var comics_toggle: CheckButton = modal.call("get_comics_toggle") as CheckButton
	var tut_toggle: CheckButton = modal.call("get_tutorial_toggle") as CheckButton
	var reset_tut_btn: Button = modal.call("get_reset_tutorials_button") as Button
	var lang_opt: OptionButton = modal.call("get_language_option") as OptionButton

	mute_toggle.button_pressed = true
	sfx_slider.value = 0.6
	music_slider.value = 0.25
	voice_toggle.button_pressed = false
	voice_slider.value = 0.5
	shake_toggle.button_pressed = false
	comics_toggle.button_pressed = false
	tut_toggle.button_pressed = false

	# Select Czech ("cs" is index 2 in LOCALES = ["default", "en", "cs"])
	if loc != null:
		var locales: Array = loc.get("LOCALES") as Array
		var cs_idx: int = locales.find("cs")
		if cs_idx >= 0:
			lang_opt.select(cs_idx)
			lang_opt.item_selected.emit(cs_idx)
			t.expect_eq(str(loc.call("get_locale")), "cs", "OptionsModal language selector updates Loc to 'cs'")

	if am != null:
		var st: Dictionary = am.call("get_settings") as Dictionary
		t.expect_true(bool(st.get("muted", false)), "OptionsModal mute toggle updates AudioManager")
		t.expect_in_range(float(st.get("sfx_volume", -1.0)), 0.59, 0.61, "OptionsModal SFX slider updates AudioManager")
		t.expect_in_range(float(st.get("music_volume", -1.0)), 0.24, 0.26, "OptionsModal Music slider updates AudioManager")
		t.expect_false(bool(st.get("voice_enabled", true)), "OptionsModal voice toggle updates AudioManager")
		t.expect_in_range(float(st.get("voice_volume", -1.0)), 0.49, 0.51, "OptionsModal voice slider updates AudioManager")
		t.expect_false(bool(st.get("screen_shake_enabled", true)), "OptionsModal shake toggle updates AudioManager")
		t.expect_false(bool(st.get("show_challenge_comics", true)), "OptionsModal comics toggle updates AudioManager")

	t.expect_false(tut_mgr.is_enabled(), "OptionsModal tutorial toggle disables TutorialManager")

	reset_tut_btn.pressed.emit()
	t.expect_true(tut_mgr.is_enabled(), "Reset Tutorials re-enables TutorialManager")
	t.expect_false(tut_mgr.is_step_seen("geo_radar_clock"), "Reset Tutorials clears seen steps")

	# Persist via isolated SaveManager and verify round-trip
	var sm := SaveManager.new(TEST_SAVE_DIR)
	var profile: Dictionary = SaveManager.create_default_profile()
	if am != null:
		profile["settings"] = (am.call("get_settings") as Dictionary).duplicate(true)
	if loc != null:
		profile["preferred_locale"] = str(loc.call("get_locale"))
	profile["tutorial"] = tut_mgr.to_save_dict()
	t.expect_true(sm.save_profile(profile), "SaveManager saves OptionsModal profile state")

	var loaded: Dictionary = sm.load_profile()
	t.expect_true(bool(loaded.get("ok", false)), "SaveManager reloads OptionsModal profile state")
	var lp: Dictionary = loaded.get("profile", {}) as Dictionary
	t.expect_eq(str(lp.get("preferred_locale", "")), "cs", "Persisted preferred_locale is 'cs'")
	var ls: Dictionary = lp.get("settings", {}) as Dictionary
	t.expect_false(bool(ls.get("show_challenge_comics", true)), "Persisted show_challenge_comics is false")
	t.expect_false(bool(ls.get("voice_enabled", true)), "Persisted voice_enabled is false")

	modal.call("close_options")
	t.expect_false(modal.visible, "close_options hides OptionsModal")

	if am != null and not prev_settings.is_empty():
		am.call("apply_settings", prev_settings)
	if loc != null:
		loc.call("set_locale", prev_locale)

	tree.root.remove_child(modal)
	modal.free()


func _test_ufo_dispatch_logic_and_modal(t: TestContext, game_data: Node) -> void:
	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var sim := GeoscapeSim.new(state, game_data, rng)
	sim.auto_spawning_enabled = false

	t.expect_true(sim.has_method("get_interceptor_dispatch_options"), "GeoscapeSim exposes get_interceptor_dispatch_options()")
	t.expect_true(sim.has_method("dispatch_interceptors"), "GeoscapeSim exposes dispatch_interceptors()")
	if not sim.has_method("get_interceptor_dispatch_options") or not sim.has_method("dispatch_interceptors"):
		return

	var hq_pos: Vector2 = (state.get_base("base_hq")["pos"]) as Vector2
	var ufo: Dictionary = sim.spawn_ufo("harvest", 1, hq_pos + Vector2(0.08, 0.02), hq_pos + Vector2(0.26, 0.02))
	sim.refresh_radar_detections()
	var ufo_id: String = str(ufo["id"])

	# Mark fighter 2 repairing, add fighter 3 in flight, and test a pilot_ko case on a second base
	var f0_id: String = str(state.fighters[0]["id"])
	var f1_id: String = str(state.fighters[1]["id"])
	var f2_id: String = str(state.fighters[2]["id"])
	state.fighters[2]["status"] = "repairing"
	state.fighters[2]["hp"] = 4

	var f3: Dictionary = {
		"id": "fighter_inflight_test",
		"name": "Interceptor 4",
		"base_id": "base_hq",
		"pilot_id": "",
		"hp": 10,
		"max_hp": 10,
		"speed": 0.065,
		"status": "intercepting",
		"pos": hq_pos,
		"target_pos": ufo["pos"] as Vector2,
		"target_ufo_id": "other_ufo",
		"upgrades": [],
	}
	state.fighters.append(f3)

	var opts: Array = sim.call("get_interceptor_dispatch_options", ufo_id) as Array
	t.expect_eq(opts.size(), 4, "Dispatch options list all 4 owned fighters")
	var status_by_id: Dictionary = {}
	for raw_opt: Variant in opts:
		var opt: Dictionary = raw_opt as Dictionary
		status_by_id[str(opt.get("fighter_id", ""))] = opt
		t.expect_true(float(opt.get("eta_hours", 0.0)) > 0.0, "Dispatch option ETA > 0 for " + str(opt.get("fighter_id", "")))

	t.expect_eq(str((status_by_id[f0_id] as Dictionary).get("status", "")), "ready", "Fighter 0 is ready")
	t.expect_eq(str((status_by_id[f1_id] as Dictionary).get("status", "")), "ready", "Fighter 1 is ready")
	t.expect_eq(str((status_by_id[f2_id] as Dictionary).get("status", "")), "repairing", "Fighter 2 is repairing")
	t.expect_eq(str((status_by_id["fighter_inflight_test"] as Dictionary).get("status", "")), "in_flight", "Fighter 3 is in_flight")
	t.expect_true(bool((status_by_id[f0_id] as Dictionary).get("can_dispatch", false)), "Ready fighter can_dispatch == true")
	t.expect_false(bool((status_by_id[f2_id] as Dictionary).get("can_dispatch", true)), "Repairing fighter can_dispatch == false")
	t.expect_false(bool((status_by_id["fighter_inflight_test"] as Dictionary).get("can_dispatch", true)), "In-flight fighter can_dispatch == false")

	# Also verify pilot_ko status when all pilots are KO'd
	var ko_state: RunState = RunState.create_new_run({}, "cadet", game_data)
	for p: Dictionary in ko_state.pilots:
		p["knocked_out_for_run"] = true
	var ko_sim := GeoscapeSim.new(ko_state, game_data, rng)
	var ko_ufo: Dictionary = ko_sim.spawn_ufo("scout", 1, hq_pos + Vector2(0.06, 0.0), hq_pos + Vector2(0.20, 0.0))
	ko_sim.refresh_radar_detections()
	var ko_opts: Array = ko_sim.call("get_interceptor_dispatch_options", str(ko_ufo["id"])) as Array
	t.expect_eq(str((ko_opts[0] as Dictionary).get("status", "")), "pilot_ko", "Fighter reports pilot_ko when all pilots are KO'd")
	t.expect_false(bool((ko_opts[0] as Dictionary).get("can_dispatch", true)), "pilot_ko fighter cannot dispatch")

	# Multi-dispatch launches valid ready fighters and rejects repairing fighter
	var req_ids: Array[String] = [f0_id, f1_id, f2_id]
	var res: Dictionary = sim.call("dispatch_interceptors", ufo_id, req_ids) as Dictionary
	t.expect_true(bool(res.get("ok", false)), "dispatch_interceptors succeeds when at least 1 fighter launches")
	t.expect_eq((res.get("launched", []) as Array).size(), 2, "dispatch_interceptors launches 2 ready fighters")
	t.expect_eq((res.get("rejected", []) as Array).size(), 1, "dispatch_interceptors rejects 1 repairing fighter")
	t.expect_eq(str(state.get_fighter(f0_id).get("status", "")), "intercepting", "Fighter 0 status becomes intercepting")
	t.expect_eq(str(state.get_fighter(f1_id).get("status", "")), "intercepting", "Fighter 1 status becomes intercepting")
	t.expect_eq(str(state.get_fighter(f0_id).get("target_ufo_id", "")), ufo_id, "Fighter 0 targets UFO")
	t.expect_eq(str(state.get_fighter(f1_id).get("target_ufo_id", "")), ufo_id, "Fighter 1 targets UFO")
	t.expect_eq(str(state.get_fighter(f2_id).get("status", "")), "repairing", "Repairing fighter stays repairing")

	# Modal headless smoke across all 3 locales
	t.expect_true(ResourceLoader.exists(DISPATCH_SCENE_PATH), "UfoDispatchModal scene exists")
	if not ResourceLoader.exists(DISPATCH_SCENE_PATH):
		return
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var loc: Node = tree.root.get_node_or_null("Loc") if tree != null else null
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "default"

	var d_packed: PackedScene = ResourceLoader.load(DISPATCH_SCENE_PATH) as PackedScene
	t.expect_true(d_packed != null, "ufo_dispatch_modal.tscn loads cleanly")
	if d_packed != null and tree != null:
		var d_modal: Control = d_packed.instantiate() as Control
		tree.root.add_child(d_modal)
		d_modal.call("open_dispatch", sim, ufo_id)
		t.expect_true(d_modal.visible, "UfoDispatchModal becomes visible on open_dispatch")
		for loc_code: String in ["default", "en", "cs"]:
			if loc != null:
				loc.call("set_locale", loc_code)
			t.expect_false(str(d_modal.call("get_header_title_text")).is_empty(), "UfoDispatchModal header non-empty in " + loc_code)
			t.expect_false(str(d_modal.call("get_selected_count_text")).is_empty(), "UfoDispatchModal count text non-empty in " + loc_code)
		d_modal.call("close_dispatch")
		t.expect_false(d_modal.visible, "close_dispatch hides UfoDispatchModal")
		if loc != null:
			loc.call("set_locale", prev_loc)
		tree.root.remove_child(d_modal)
		d_modal.free()


func _test_redesigned_mission_screen(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var am: Node = tree.root.get_node_or_null("AudioManager")
	var prev_comics: bool = true
	if am != null and am.has_method("get_settings"):
		prev_comics = bool((am.call("get_settings") as Dictionary).get("show_challenge_comics", true))
		am.call("set_show_challenge_comics", false)

	var packed: PackedScene = ResourceLoader.load(MISSION_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "mission_screen.tscn loads cleanly")
	if packed == null:
		if am != null:
			am.call("set_show_challenge_comics", prev_comics)
		return

	var mission: Control = packed.instantiate() as Control
	tree.root.add_child(mission)

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var site: Dictionary = {
		"id": "site_ux_test",
		"mission_type": "landed_ufo",
		"difficulty_tier": "cadet",
		"max_tier": 2,
	}
	var squad: Array[Dictionary] = state.prepare_mission_squad(["rex", "nova", "pip"], game_data)
	mission.call("start_mission", state, site, squad)

	t.expect_true(mission.has_method("get_hex_board"), "MissionScreen exposes get_hex_board()")
	t.expect_true(mission.has_method("get_soldier_skill_buttons"), "MissionScreen exposes get_soldier_skill_buttons(idx)")
	if not mission.has_method("get_hex_board") or not mission.has_method("get_soldier_skill_buttons"):
		if am != null:
			am.call("set_show_challenge_comics", prev_comics)
		tree.root.remove_child(mission)
		mission.free()
		return

	var hex_board: HexBoard = mission.call("get_hex_board") as HexBoard
	t.expect_true(hex_board != null, "MissionScreen provides HexBoard")
	var revealed: HexTile = hex_board.find_first_revealed_tile() if hex_board != null else null
	t.expect_true(revealed != null, "MissionScreen has at least 1 revealed hex tile")
	if revealed != null:
		revealed.tile_selected.emit(revealed.coords)

	# All 3 soldiers simultaneously display inline skill buttons matching ChallengeResolver odds
	var resolver := ChallengeResolver.new(game_data)
	var challenge: Dictionary = revealed.challenge if revealed != null else {}
	for i: int in range(3):
		var btns: Array = mission.call("get_soldier_skill_buttons", i) as Array
		var s_dict: Dictionary = (mission.get("_squad") as Array)[i] as Dictionary
		var previews: Array[Dictionary] = resolver.evaluate_soldier_skills(s_dict, challenge, 0, "cadet")
		t.expect_eq(btns.size(), previews.size(), "Soldier %d renders all %d inline skill buttons simultaneously" % [i, previews.size()])
		if not btns.is_empty() and not previews.is_empty():
			var first_btn: Button = btns[0] as Button
			var pct_str: String = "%d%%" % int(previews[0].get("chance", 0))
			var btn_text: String = first_btn.text + _collect_child_label_text(first_btn)
			t.expect_true(btn_text.contains(pct_str), "Soldier %d skill 0 button shows exact chance %s" % [i, pct_str])

	# Directly click an enabled skill button on Soldier 1 (Nova) without pre-selecting Nova
	var nova_btns: Array = mission.call("get_soldier_skill_buttons", 1) as Array
	var clicked_nova: bool = false
	for raw_b: Variant in nova_btns:
		var nb: Button = raw_b as Button
		if nb != null and not nb.disabled:
			nb.pressed.emit()
			clicked_nova = true
			break
	t.expect_true(clicked_nova, "Found enabled inline skill button for Nova (soldier 1)")

	var summary_obj: MissionSummary = mission.get("_mission_summary") as MissionSummary
	if summary_obj != null:
		var snap: Dictionary = summary_obj.finalize(MissionSummary.Outcome.RETREAT, mission.get("_squad") as Array[Dictionary])
		var nova_attempts: int = 0
		for raw_st: Variant in snap.get("soldier_stats", []):
			var st: Dictionary = raw_st as Dictionary
			if str(st.get("id", "")) == "nova":
				nova_attempts = int(st.get("attempts", 0))
		t.expect_true(nova_attempts >= 1, "Clicking Nova's inline skill directly executes attempt for Nova")

	if am != null:
		am.call("set_show_challenge_comics", prev_comics)
	tree.root.remove_child(mission)
	mission.free()


func _collect_child_label_text(node: Node) -> String:
	var parts: PackedStringArray = []
	for child: Node in node.get_children():
		if child is Label:
			parts.append((child as Label).text)
		parts.append(_collect_child_label_text(child))
	return " ".join(parts)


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
