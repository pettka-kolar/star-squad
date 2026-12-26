# res://tests/test_audio_and_juice.gd
# Test-first QA suite for AudioManager autoload, SaveManager audio/juice settings persistence,
# ScreenShaker trauma decay, and FloatingPopupLayer headless cleanup (GDD v1.1).
extends RefCounted

const TEST_SAVE_DIR: String = "user://qa_audio_saves"
const AUDIO_MANAGER_PATH: String = "res://scripts/autoload/audio_manager.gd"
const SCREEN_SHAKER_PATH: String = "res://scripts/ui/screen_shaker.gd"
const POPUP_LAYER_SCENE_PATH: String = "res://scenes/ui/floating_popup_layer.tscn"


func run(t: TestContext, game_data: Node) -> bool:
	_cleanup_test_dir()

	t.expect_true(ResourceLoader.exists(AUDIO_MANAGER_PATH), "AudioManager script exists at res://scripts/autoload/audio_manager.gd")
	t.expect_true(ResourceLoader.exists(SCREEN_SHAKER_PATH), "ScreenShaker script exists at res://scripts/ui/screen_shaker.gd")
	t.expect_true(ResourceLoader.exists(POPUP_LAYER_SCENE_PATH), "FloatingPopupLayer scene exists at res://scenes/ui/floating_popup_layer.tscn")

	if ResourceLoader.exists(AUDIO_MANAGER_PATH):
		_test_audio_manager_and_settings(t, game_data)

	if ResourceLoader.exists(SCREEN_SHAKER_PATH):
		_test_screen_shaker(t)

	if ResourceLoader.exists(POPUP_LAYER_SCENE_PATH):
		_test_floating_popup_layer(t)

	_cleanup_test_dir()
	return true


func _test_audio_manager_and_settings(t: TestContext, game_data: Node) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		t.record_failure("scene tree", "MainLoop is not a SceneTree")
		return

	var owned: bool = false
	var am: Node = tree.root.get_node_or_null("AudioManager")
	if am == null:
		var am_script: GDScript = ResourceLoader.load(AUDIO_MANAGER_PATH) as GDScript
		t.expect_true(am_script != null, "AudioManager script loads cleanly")
		if am_script == null:
			return
		am = am_script.new() as Node
		tree.root.add_child(am)
		owned = true

	t.expect_true(bool(am.call("is_headless")), "AudioManager detects headless mode in QA runner")
	t.expect_ne(AudioServer.get_bus_index("Master"), -1, "Master audio bus exists")

	am.call("clear_play_history")
	var combat_skill: Dictionary = game_data.call("get_skill", "power_breach")
	var tech_skill: Dictionary = game_data.call("get_skill", "quick_hack")
	var dip_skill: Dictionary = game_data.call("get_skill", "friendly_wave")

	t.expect_true(bool(am.call("play_sfx", "ui_click")), "play_sfx('ui_click') returns true")
	t.expect_true(bool(am.call("play_sfx", "challenge_success")), "play_sfx('challenge_success') returns true")
	t.expect_true(bool(am.call("play_skill_sfx", combat_skill)), "play_skill_sfx(combat) returns true")
	t.expect_true(bool(am.call("play_skill_sfx", tech_skill)), "play_skill_sfx(tech) returns true")
	t.expect_true(bool(am.call("play_skill_sfx", dip_skill)), "play_skill_sfx(diplomacy) returns true")
	t.expect_true(bool(am.call("play_music", "mission_theme")), "play_music('mission_theme') returns true")

	var history: Array = am.get("play_history") as Array
	t.expect_true(history.has("ui_click"), "play_history records ui_click")
	t.expect_true(history.has("challenge_success"), "play_history records challenge_success")
	t.expect_true(history.has("skill_combat"), "play_history routes power_breach to skill_combat")
	t.expect_true(history.has("skill_tech"), "play_history routes quick_hack to skill_tech")
	t.expect_true(history.has("skill_diplomacy"), "play_history routes friendly_wave to skill_diplomacy")
	t.expect_true(history.has("music:mission_theme"), "play_history records music:mission_theme")

	t.expect_false(bool(am.call("play_sfx", "nonexistent_cue_xyz")), "Missing SFX cue returns false cleanly")

	# Settings clamping & signal
	var signal_box: Array = [0]
	var cb := func(_s: Dictionary) -> void:
		signal_box[0] = int(signal_box[0]) + 1
	am.connect("settings_changed", cb)

	am.call("set_sfx_volume", 1.5)
	am.call("set_music_volume", -0.2)
	am.call("set_muted", true)
	am.call("set_screen_shake_enabled", false)

	var st: Dictionary = am.call("get_settings") as Dictionary
	t.expect_in_range(float(st.get("sfx_volume", -1.0)), 0.999, 1.001, "set_sfx_volume clamps >1.0 to 1.0")
	t.expect_in_range(float(st.get("music_volume", -1.0)), -0.001, 0.001, "set_music_volume clamps <0.0 to 0.0")
	t.expect_true(bool(st.get("muted", false)), "set_muted(true) updates settings")
	t.expect_false(bool(st.get("screen_shake_enabled", true)), "set_screen_shake_enabled(false) updates settings")
	t.expect_true(int(signal_box[0]) >= 4, "settings_changed emitted on setting updates")

	am.disconnect("settings_changed", cb)

	# SaveManager persistence round-trip & legacy backwards compatibility
	var sm := SaveManager.new(TEST_SAVE_DIR)
	var profile: Dictionary = SaveManager.create_default_profile()
	profile["settings"] = st.duplicate(true)
	t.expect_true(sm.save_profile(profile), "save_profile persists audio settings")

	var loaded_res: Dictionary = sm.load_profile()
	t.expect_true(bool(loaded_res.get("ok", false)), "load_profile succeeds with settings")
	var loaded_settings: Dictionary = (loaded_res.get("profile", {}) as Dictionary).get("settings", {}) as Dictionary
	t.expect_true(bool(loaded_settings.get("muted", false)), "Reloaded settings preserve muted == true")
	t.expect_in_range(float(loaded_settings.get("sfx_volume", 0.0)), 0.999, 1.001, "Reloaded settings preserve sfx_volume == 1.0")
	t.expect_in_range(float(loaded_settings.get("music_volume", 1.0)), -0.001, 0.001, "Reloaded settings preserve music_volume == 0.0")
	t.expect_false(bool(loaded_settings.get("screen_shake_enabled", true)), "Reloaded settings preserve screen_shake_enabled == false")

	# Legacy profile without "settings" key hydrates clean defaults
	var legacy_profile: Dictionary = SaveManager.create_default_profile()
	legacy_profile.erase("settings")
	var abs_dir: String = ProjectSettings.globalize_path(TEST_SAVE_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var f := FileAccess.open(TEST_SAVE_DIR.path_join("profile.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(legacy_profile, "\t"))
	f.close()

	var legacy_res: Dictionary = sm.load_profile()
	t.expect_true(bool(legacy_res.get("ok", false)), "Legacy profile without settings loads cleanly")
	var def_st: Dictionary = (legacy_res.get("profile", {}) as Dictionary).get("settings", {}) as Dictionary
	t.expect_false(bool(def_st.get("muted", true)), "Legacy hydration sets muted == false")
	t.expect_in_range(float(def_st.get("sfx_volume", 0.0)), 0.84, 0.86, "Legacy hydration sets sfx_volume == 0.85")
	t.expect_in_range(float(def_st.get("music_volume", 0.0)), 0.44, 0.46, "Legacy hydration sets music_volume == 0.45")
	t.expect_true(bool(def_st.get("screen_shake_enabled", false)), "Legacy hydration sets screen_shake_enabled == true")

	# Restore clean defaults
	am.call("apply_settings", {"muted": false, "sfx_volume": 0.85, "music_volume": 0.45, "screen_shake_enabled": true})
	am.call("clear_play_history")

	if owned:
		tree.root.remove_child(am)
		am.free()


func _test_screen_shaker(t: TestContext) -> void:
	var shaker_script: GDScript = ResourceLoader.load(SCREEN_SHAKER_PATH) as GDScript
	t.expect_true(shaker_script != null, "ScreenShaker script loads cleanly")
	if shaker_script == null:
		return

	var target := Control.new()
	target.position = Vector2(100.0, 50.0)
	var shaker: Node = shaker_script.new() as Node
	target.add_child(shaker)

	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	shaker.call("set_target", target, rng)
	shaker.set("enabled_override", 1) # force enabled in unit test

	shaker.call("add_trauma", 0.6)
	shaker.call("step", 0.05)
	var offset: Vector2 = target.position - Vector2(100.0, 50.0)
	t.expect_true(offset.length() > 0.01, "ScreenShaker offsets target during active trauma")
	t.expect_true(offset.length() <= 15.0, "ScreenShaker stays within max_offset bounds")

	for _i: int in range(40):
		shaker.call("step", 0.05)
	t.expect_in_range(float(shaker.get("trauma")), -0.001, 0.001, "ScreenShaker trauma decays to 0.0")
	t.expect_eq(target.position, Vector2(100.0, 50.0), "ScreenShaker snaps target back to base_position")

	# Disabled shake is a clean no-op
	shaker.set("enabled_override", 0)
	shaker.call("add_trauma", 0.8)
	shaker.call("step", 0.05)
	t.expect_in_range(float(shaker.get("trauma")), -0.001, 0.001, "Disabled ScreenShaker ignores add_trauma")
	t.expect_eq(target.position, Vector2(100.0, 50.0), "Disabled ScreenShaker keeps target at base_position")

	target.free()


func _test_floating_popup_layer(t: TestContext) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return

	var packed: PackedScene = ResourceLoader.load(POPUP_LAYER_SCENE_PATH) as PackedScene
	t.expect_true(packed != null, "FloatingPopupLayer scene loads as PackedScene")
	if packed == null:
		return

	var layer: Control = packed.instantiate() as Control
	tree.root.add_child(layer)

	for loc_code: String in ["default", "en", "cs"]:
		Loc.set_locale(loc_code)
		for style: String in ["damage", "xp", "credits", "tech", "analyzed", "ko"]:
			var popup: Control = layer.call("spawn_popup", "TEST " + style, Vector2(200.0, 150.0), style, 0.0) as Control
			t.expect_true(popup != null, "spawn_popup returns Control for style '%s' in %s" % [style, loc_code])
			if popup != null:
				t.expect_eq(popup.get_parent(), layer, "spawn_popup parents popup to FloatingPopupLayer")
				if popup is Label:
					t.expect_false((popup as Label).text.is_empty(), "spawn_popup label is non-empty for " + style)

	t.expect_true(layer.get_child_count() >= 6, "FloatingPopupLayer holds spawned popups before clear_all")
	layer.call("clear_all")
	t.expect_eq(layer.get_child_count(), 0, "clear_all removes all popups immediately")

	Loc.set_locale("default")
	tree.root.remove_child(layer)
	layer.free()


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
