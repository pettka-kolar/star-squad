# res://tests/test_tutorial_vo.gd
# Test-first QA suite for English (en) and Czech (cs) Tutorial Voice-Over:
# AudioManager Voice bus/API, locale fallback (default -> en), SaveManager persistence,
# legacy profile hydration, and TutorialOverlay live language-switch VO playback.
extends RefCounted

const TEST_SAVE_DIR: String = "user://qa_test_saves_vo"
const OVERLAY_SCENE_PATH: String = "res://scenes/ui/tutorial_overlay.tscn"

const ALL_STEP_IDS: Array[String] = [
	"geo_radar_clock",
	"geo_interception",
	"geo_deploy_squad",
	"mission_hex_explore",
	"mission_skills_odds",
	"mission_retry_retreat",
	"base_roster_medbay",
	"interceptors_hangar",
	"base_research_lab",
	"base_workshop_storage",
	"base_buildings_opedia",
]


func run(t: TestContext, _game_data: Node) -> bool:
	_cleanup_dir()
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return true

	var am: Node = tree.root.get_node_or_null("AudioManager")
	t.expect_true(am != null, "AudioManager autoload exists")
	if am == null:
		return true

	var has_api: bool = (
		am.has_method("resolve_voice_path")
		and am.has_method("play_voice")
		and am.has_method("stop_voice")
		and am.has_method("is_voice_playing")
		and am.has_method("set_voice_volume")
		and am.has_method("set_voice_enabled")
	)
	t.expect_true(has_api, "AudioManager exposes full Voice-Over API")
	if not has_api:
		return true

	_test_path_resolution_and_coverage(t, am)
	_test_playback_history_and_interruption(t, am)
	_test_save_manager_persistence(t, am)
	_test_overlay_live_locale_switch(t, am, tree)

	_cleanup_dir()
	return true


func _test_path_resolution_and_coverage(t: TestContext, am: Node) -> void:
	t.expect_ne(AudioServer.get_bus_index("Voice"), -1, "Voice audio bus exists")
	for step_id: String in ALL_STEP_IDS:
		var p_en: String = str(am.call("resolve_voice_path", step_id, "en"))
		var p_cs: String = str(am.call("resolve_voice_path", step_id, "cs"))
		var p_def: String = str(am.call("resolve_voice_path", step_id, "default"))
		t.expect_true(not p_en.is_empty() and ResourceLoader.exists(p_en), "EN VO exists for '%s' (%s)" % [step_id, p_en])
		t.expect_true(not p_cs.is_empty() and ResourceLoader.exists(p_cs), "CS VO exists for '%s' (%s)" % [step_id, p_cs])
		t.expect_ne(p_en, p_cs, "EN and CS VO resolve to distinct files for '%s'" % step_id)
		t.expect_eq(p_def, p_en, "WIP 'default' locale falls back to EN VO for '%s'" % step_id)


func _test_playback_history_and_interruption(t: TestContext, am: Node) -> void:
	am.call("set_muted", false)
	am.call("set_voice_enabled", true)
	am.call("clear_play_history")

	t.expect_true(bool(am.call("play_voice", "geo_radar_clock", "en")), "play_voice('geo_radar_clock', 'en') returns true")
	t.expect_true(bool(am.call("is_voice_playing")), "is_voice_playing() is true after play_voice")
	t.expect_true((am.get("play_history") as Array).has("vo:en:geo_radar_clock"), "play_history records vo:en:geo_radar_clock")

	t.expect_true(bool(am.call("play_voice", "geo_radar_clock", "cs")), "play_voice('geo_radar_clock', 'cs') returns true")
	t.expect_true((am.get("play_history") as Array).has("vo:cs:geo_radar_clock"), "play_history records vo:cs:geo_radar_clock")

	am.call("stop_voice")
	t.expect_false(bool(am.call("is_voice_playing")), "stop_voice() clears is_voice_playing()")

	t.expect_false(bool(am.call("play_voice", "nonexistent_step_xyz", "en")), "Missing VO step returns false cleanly")

	am.call("set_voice_enabled", false)
	am.call("clear_play_history")
	t.expect_false(bool(am.call("play_voice", "geo_radar_clock", "en")), "Disabled voice_enabled suppresses play_voice()")
	t.expect_eq((am.get("play_history") as Array).size(), 0, "Disabled voice_enabled records nothing to play_history")

	am.call("set_voice_enabled", true)
	am.call("clear_play_history")


func _test_save_manager_persistence(t: TestContext, am: Node) -> void:
	_cleanup_dir()
	var sm := SaveManager.new(TEST_SAVE_DIR)
	var def_prof: Dictionary = SaveManager.create_default_profile()
	var def_st: Dictionary = def_prof.get("settings", {}) as Dictionary
	t.expect_in_range(float(def_st.get("voice_volume", -1.0)), 0.94, 0.96, "Default voice_volume == 0.95")
	t.expect_true(bool(def_st.get("voice_enabled", false)), "Default voice_enabled == true")

	var prev_st: Dictionary = (am.call("get_settings") as Dictionary).duplicate(true)
	am.call("set_voice_volume", 0.35)
	am.call("set_voice_enabled", false)
	var updated_st: Dictionary = am.call("get_settings") as Dictionary
	t.expect_in_range(float(updated_st.get("voice_volume", -1.0)), 0.34, 0.36, "set_voice_volume(0.35) updates settings")
	t.expect_false(bool(updated_st.get("voice_enabled", true)), "set_voice_enabled(false) updates settings")

	def_prof["settings"] = updated_st.duplicate(true)
	t.expect_true(sm.save_profile(def_prof), "save_profile persists voice settings")
	var loaded_res: Dictionary = sm.load_profile()
	t.expect_true(bool(loaded_res.get("ok", false)), "load_profile succeeds")
	var l_st: Dictionary = (loaded_res.get("profile", {}) as Dictionary).get("settings", {}) as Dictionary
	t.expect_in_range(float(l_st.get("voice_volume", -1.0)), 0.34, 0.36, "Reloaded voice_volume == 0.35")
	t.expect_false(bool(l_st.get("voice_enabled", true)), "Reloaded voice_enabled == false")

	# Legacy profile missing voice_volume & voice_enabled hydrates cleanly
	var legacy: Dictionary = {
		"save_version": SaveManager.SAVE_VERSION,
		"preferred_locale": "en",
		"settings": {
			"muted": false,
			"sfx_volume": 0.85,
			"music_volume": 0.45,
			"screen_shake_enabled": true,
		},
	}
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEST_SAVE_DIR))
	var f: FileAccess = FileAccess.open(TEST_SAVE_DIR.path_join("profile.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(legacy))
		f.close()
	var leg_res: Dictionary = sm.load_profile()
	var leg_st: Dictionary = (leg_res.get("profile", {}) as Dictionary).get("settings", {}) as Dictionary
	t.expect_in_range(float(leg_st.get("voice_volume", -1.0)), 0.94, 0.96, "Legacy profile hydrates voice_volume to 0.95")
	t.expect_true(bool(leg_st.get("voice_enabled", false)), "Legacy profile hydrates voice_enabled to true")

	am.call("apply_settings", prev_st)
	_cleanup_dir()


func _test_overlay_live_locale_switch(t: TestContext, am: Node, tree: SceneTree) -> void:
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "en"
	var prev_st: Dictionary = (am.call("get_settings") as Dictionary).duplicate(true)

	am.call("set_muted", false)
	am.call("set_voice_enabled", true)
	am.call("clear_play_history")
	if loc != null:
		loc.call("set_locale", "en")

	var packed: PackedScene = ResourceLoader.load(OVERLAY_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "TutorialOverlay scene loads")
	if packed == null:
		return

	var overlay: Control = packed.instantiate() as Control
	tree.root.add_child(overlay)

	var mgr := TutorialManager.new()
	var steps: Array[Dictionary] = mgr.get_all_steps_for_group("mission")
	overlay.call("show_steps", steps, mgr)
	t.expect_true((am.get("play_history") as Array).has("vo:en:mission_hex_explore"), "Opening Mission tutorial plays EN VO for mission_hex_explore")
	t.expect_true(bool(am.call("is_voice_playing")), "Voice is playing after opening TutorialOverlay")

	if loc != null:
		loc.call("set_locale", "cs")
	t.expect_true((am.get("play_history") as Array).has("vo:cs:mission_hex_explore"), "Switching locale to CS while open replays CS VO")

	t.expect_true(overlay.has_method("get_replay_voice_button"), "TutorialOverlay exposes get_replay_voice_button()")
	if overlay.has_method("get_replay_voice_button"):
		var replay_btn: Button = overlay.call("get_replay_voice_button") as Button
		t.expect_true(replay_btn != null, "Replay Voice button exists")
		if replay_btn != null:
			am.call("clear_play_history")
			replay_btn.pressed.emit()
			t.expect_true((am.get("play_history") as Array).has("vo:cs:mission_hex_explore"), "Replay Voice button replays active CS VO")

	overlay.call("dismiss")
	t.expect_false(bool(am.call("is_voice_playing")), "dismiss() stops active voice-over")

	if loc != null:
		loc.call("set_locale", prev_loc)
	am.call("apply_settings", prev_st)
	am.call("clear_play_history")

	tree.root.remove_child(overlay)
	overlay.free()


func _cleanup_dir() -> void:
	if not DirAccess.dir_exists_absolute(TEST_SAVE_DIR):
		return
	var d: DirAccess = DirAccess.open(TEST_SAVE_DIR)
	if d != null:
		d.list_dir_begin()
		var fname: String = d.get_next()
		while not fname.is_empty():
			if not d.current_is_dir():
				d.remove(fname)
			fname = d.get_next()
		d.list_dir_end()
	DirAccess.remove_absolute(TEST_SAVE_DIR)
