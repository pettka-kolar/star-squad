# res://tests/test_export_readiness.gd
# Test-first QA suite for Dual Desktop & Web (HTML5 / WebGL 2.0) export readiness:
#   - SaveManager cross-platform Save Bundle export/import & validation
#   - Export-safe res:// asset probing (no unguarded FileAccess for imported assets)
#   - Power-of-two seamless hex textures & WebGL 2.0 shader compliance
#   - AudioManager Web autoplay gesture lock / pending music / unlock API
#   - OptionsModal Fullscreen toggle, Export/Import Save panel & Desktop Quit button
extends RefCounted

const SRC_SAVE_DIR: String = "user://qa_test_saves_export_src"
const DST_SAVE_DIR: String = "user://qa_test_saves_export_dst"
const OPTIONS_SCENE_PATH: String = "res://scenes/ui/options_modal.tscn"


func run(t: TestContext, game_data: Node) -> bool:
	_cleanup_dir(SRC_SAVE_DIR)
	_cleanup_dir(DST_SAVE_DIR)

	_test_save_bundle_roundtrip_and_validation(t, game_data)
	_test_export_safe_asset_probing(t)
	_test_webgl_shader_and_pot_textures(t)
	_test_audio_web_autoplay_api(t)
	_test_options_modal_export_ui(t, game_data)

	_cleanup_dir(SRC_SAVE_DIR)
	_cleanup_dir(DST_SAVE_DIR)
	return true


func _test_save_bundle_roundtrip_and_validation(t: TestContext, game_data: Node) -> void:
	var sm_src := SaveManager.new(SRC_SAVE_DIR)
	var sm_dst := SaveManager.new(DST_SAVE_DIR)

	t.expect_true(sm_src.has_method("export_save_bundle"), "SaveManager has export_save_bundle()")
	t.expect_true(sm_src.has_method("export_save_bundle_json"), "SaveManager has export_save_bundle_json()")
	t.expect_true(sm_src.has_method("import_save_bundle_json"), "SaveManager has import_save_bundle_json()")
	if not sm_src.has_method("export_save_bundle_json") or not sm_src.has_method("import_save_bundle_json"):
		return

	var prof: Dictionary = SaveManager.create_default_profile()
	prof["preferred_locale"] = "cs"
	prof["runs_won"] = 2
	prof["runs_started"] = 5
	sm_src.save_profile(prof)

	var rs: RunState = RunState.create_new_run(prof, "commander", game_data)
	rs.credits = 1234
	rs.game_hours = 72.0
	rs.alien_control = 27
	sm_src.save_active_run(rs)

	var bundle: Dictionary = sm_src.call("export_save_bundle") as Dictionary
	t.expect_eq(int(bundle.get("bundle_version", -1)), 1, "Save bundle has bundle_version == 1")
	t.expect_eq(str(bundle.get("game", "")), "project_star_squad", "Save bundle identifies game")
	t.expect_has_key(bundle, "profile", "Save bundle includes profile")
	t.expect_has_key(bundle, "active_run", "Save bundle includes active_run")

	var raw_json: String = str(sm_src.call("export_save_bundle_json"))
	t.expect_true(raw_json.length() > 50, "Exported bundle JSON is non-empty")

	var imp_ok: Dictionary = sm_dst.call("import_save_bundle_json", raw_json) as Dictionary
	t.expect_true(bool(imp_ok.get("ok", false)), "Valid save bundle imports cleanly")
	t.expect_true(sm_dst.has_profile(), "Imported profile written to disk")
	t.expect_true(sm_dst.has_active_run(), "Imported active_run written to disk")

	var loaded_prof: Dictionary = sm_dst.load_or_create_profile()
	t.expect_eq(str(loaded_prof.get("preferred_locale", "")), "cs", "Imported profile preserves locale")
	t.expect_eq(int(loaded_prof.get("runs_won", 0)), 2, "Imported profile preserves runs_won")

	var loaded_run_res: Dictionary = sm_dst.load_active_run()
	t.expect_true(bool(loaded_run_res.get("ok", false)), "Imported active_run loads safely")
	if bool(loaded_run_res.get("ok", false)):
		var loaded_run: Dictionary = loaded_run_res["data"] as Dictionary
		t.expect_eq(int(loaded_run.get("credits", 0)), 1234, "Imported active_run preserves credits")
		t.expect_eq(int(loaded_run.get("alien_control", -1)), 27, "Imported active_run preserves alien_control")

	# Reject corrupt/invalid payloads without clobbering existing destination save
	var bad_cases: Array[String] = [
		"{not valid json",
		"[]",
		JSON.stringify({"bundle_version": 99, "game": "project_star_squad", "profile": prof}),
		JSON.stringify({"bundle_version": 1, "game": "other_game", "profile": prof}),
		JSON.stringify({"bundle_version": 1, "game": "project_star_squad"}),
	]
	for i: int in range(bad_cases.size()):
		var res: Dictionary = sm_dst.call("import_save_bundle_json", bad_cases[i]) as Dictionary
		t.expect_false(bool(res.get("ok", true)), "Invalid save bundle case %d rejected" % i)

	var intact_prof: Dictionary = sm_dst.load_or_create_profile()
	t.expect_eq(int(intact_prof.get("runs_won", 0)), 2, "Rejected imports leave existing profile untouched")
	var intact_run: Dictionary = sm_dst.load_active_run()
	t.expect_eq(int((intact_run.get("data", {}) as Dictionary).get("credits", 0)), 1234, "Rejected imports leave existing active_run untouched")

	# active_run == null deletes existing active_run on destination
	sm_src.delete_active_run()
	var no_run_json: String = str(sm_src.call("export_save_bundle_json"))
	var imp_no_run: Dictionary = sm_dst.call("import_save_bundle_json", no_run_json) as Dictionary
	t.expect_true(bool(imp_no_run.get("ok", false)), "Bundle with null active_run imports cleanly")
	t.expect_false(sm_dst.has_active_run(), "Importing null active_run removes previous active_run")


func _test_export_safe_asset_probing(t: TestContext) -> void:
	var am_src: String = _read_text("res://scripts/autoload/audio_manager.gd")
	t.expect_false(
		am_src.contains("ResourceLoader.exists(cand) or FileAccess.file_exists(cand)"),
		"AudioManager uses ResourceLoader.exists() only (export-safe for .pck)"
	)

	var cr_src: String = _read_text("res://scripts/mission/challenge_comic_resolver.gd")
	t.expect_true(
		cr_src.contains('OS.has_feature("standalone")') or not cr_src.contains("FileAccess.file_exists(res_path)"),
		"ChallengeComicResolver guards or removes FileAccess.file_exists on res:// imported assets"
	)

	var am: Node = _get_autoload("AudioManager")
	if am != null:
		var vo_path: String = str(am.call("resolve_voice_path", "geo_radar_clock", "en"))
		t.expect_false(vo_path.is_empty(), "AudioManager resolves EN tutorial VO via ResourceLoader")


func _test_webgl_shader_and_pot_textures(t: TestContext) -> void:
	for tex_path: String in [
		"res://assets/tiles/hex/ground_seamless.png",
		"res://assets/tiles/hex/fog_seamless.png",
	]:
		t.expect_true(ResourceLoader.exists(tex_path), "Seamless hex texture exists: %s" % tex_path)
		var tex: Texture2D = ResourceLoader.load(tex_path) as Texture2D
		t.expect_true(tex != null, "Seamless hex texture loads: %s" % tex_path)
		if tex != null:
			var w: int = tex.get_width()
			var h: int = tex.get_height()
			var w_pot: bool = w > 0 and (w & (w - 1)) == 0
			var h_pot: bool = h > 0 and (h & (h - 1)) == 0
			t.expect_true(w_pot and h_pot, "%s is power-of-two (%dx%d)" % [tex_path, w, h])

	var shader_src: String = _read_text("res://shaders/hex_tile.gdshader")
	t.expect_false(shader_src.is_empty(), "hex_tile.gdshader is readable")
	t.expect_false(shader_src.contains("#extension"), "hex_tile.gdshader contains no desktop-only #extension directives")


func _test_audio_web_autoplay_api(t: TestContext) -> void:
	var am: Node = _get_autoload("AudioManager")
	t.expect_true(am != null, "AudioManager autoload present")
	if am == null:
		return

	t.expect_true(am.has_method("simulate_web_audio_lock"), "AudioManager has simulate_web_audio_lock()")
	t.expect_true(am.has_method("trigger_web_audio_unlock"), "AudioManager has trigger_web_audio_unlock()")
	t.expect_true(am.has_method("is_web_audio_unlocked"), "AudioManager has is_web_audio_unlocked()")
	t.expect_true(am.has_method("get_pending_music_track"), "AudioManager has get_pending_music_track()")
	if not am.has_method("simulate_web_audio_lock"):
		return

	am.call("stop_music")
	am.call("simulate_web_audio_lock")
	t.expect_false(bool(am.call("is_web_audio_unlocked")), "Simulated Web audio lock reports locked")
	am.call("play_music", "menu_theme")
	t.expect_eq(str(am.call("get_pending_music_track")), "menu_theme", "Music queued while Web audio locked")
	am.call("trigger_web_audio_unlock")
	t.expect_true(bool(am.call("is_web_audio_unlocked")), "Triggering unlock unlocks Web audio")
	t.expect_eq(str(am.call("get_pending_music_track")), "", "Pending music cleared after Web unlock")
	am.call("stop_music")


func _test_options_modal_export_ui(t: TestContext, game_data: Node) -> void:
	var scene: PackedScene = ResourceLoader.load(OPTIONS_SCENE_PATH) as PackedScene
	t.expect_true(scene != null, "OptionsModal scene loads cleanly")
	if scene == null:
		return

	var modal: Control = scene.instantiate() as Control
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	tree.root.add_child(modal)

	var sm := SaveManager.new(SRC_SAVE_DIR)
	var prof: Dictionary = SaveManager.create_default_profile()
	prof["runs_won"] = 1
	sm.save_profile(prof)
	var rs: RunState = RunState.create_new_run(prof, "cadet", game_data)
	rs.credits = 777
	sm.save_active_run(rs)

	var has_save_mgr_api: bool = modal.has_method("set_save_manager")
	t.expect_true(has_save_mgr_api, "OptionsModal exposes set_save_manager()")
	t.expect_true(modal.has_method("get_fullscreen_toggle"), "OptionsModal exposes get_fullscreen_toggle()")
	t.expect_true(modal.has_method("get_save_transfer_toggle_button"), "OptionsModal exposes get_save_transfer_toggle_button()")
	t.expect_true(modal.has_method("get_save_transfer_text_edit"), "OptionsModal exposes get_save_transfer_text_edit()")
	t.expect_true(modal.has_method("get_save_transfer_status_label"), "OptionsModal exposes get_save_transfer_status_label()")
	t.expect_true(modal.has_method("get_export_save_button"), "OptionsModal exposes get_export_save_button()")
	t.expect_true(modal.has_method("get_import_save_button"), "OptionsModal exposes get_import_save_button()")
	t.expect_true(modal.has_method("get_quit_game_button"), "OptionsModal exposes get_quit_game_button()")

	if has_save_mgr_api:
		modal.call("set_save_manager", sm)
		modal.call("open_options", null, true)

		var fs_toggle: CheckButton = modal.call("get_fullscreen_toggle") as CheckButton
		t.expect_true(fs_toggle != null, "Fullscreen toggle instantiated")

		var toggle_btn: Button = modal.call("get_save_transfer_toggle_button") as Button
		var text_edit: TextEdit = modal.call("get_save_transfer_text_edit") as TextEdit
		var exp_btn: Button = modal.call("get_export_save_button") as Button
		var imp_btn: Button = modal.call("get_import_save_button") as Button
		var status_lbl: Label = modal.call("get_save_transfer_status_label") as Label
		var quit_btn: Button = modal.call("get_quit_game_button") as Button

		t.expect_true(quit_btn != null, "Quit button instantiated")
		if quit_btn != null:
			t.expect_eq(quit_btn.visible, not OS.has_feature("web"), "Quit button visibility matches platform (Desktop only)")

		if toggle_btn != null and text_edit != null and exp_btn != null and imp_btn != null:
			toggle_btn.emit_signal("pressed")
			exp_btn.emit_signal("pressed")
			t.expect_true(text_edit.text.contains("project_star_squad"), "Export Save populates TextEdit with valid bundle JSON")

			# Invalid JSON shows error
			var imported_flag: Array = [false]
			if modal.has_signal("save_imported"):
				modal.connect("save_imported", func() -> void: imported_flag[0] = true)
			text_edit.text = "{bad"
			imp_btn.emit_signal("pressed")
			t.expect_false(bool(imported_flag[0]), "Invalid JSON does not emit save_imported")
			t.expect_false(status_lbl.text.is_empty(), "Invalid JSON displays error status")

			# Valid JSON emits save_imported
			var exported: String = str(sm.call("export_save_bundle_json"))
			text_edit.text = exported
			imp_btn.emit_signal("pressed")
			t.expect_true(bool(imported_flag[0]), "Valid JSON emits save_imported signal")

		# Verify localization across default, en, cs
		var loc: Node = _get_autoload("Loc")
		if loc != null:
			var prev_loc: String = str(loc.call("get_locale"))
			for lc: String in ["default", "en", "cs"]:
				loc.call("set_locale", lc)
				if fs_toggle != null:
					t.expect_false(fs_toggle.text.is_empty(), "Fullscreen label non-empty in '%s'" % lc)
					t.expect_false(fs_toggle.text.begins_with("options."), "Fullscreen label localized in '%s'" % lc)
				if exp_btn != null:
					t.expect_false(exp_btn.text.begins_with("options."), "Export button localized in '%s'" % lc)
				if imp_btn != null:
					t.expect_false(imp_btn.text.begins_with("options."), "Import button localized in '%s'" % lc)
				if quit_btn != null:
					t.expect_false(quit_btn.text.begins_with("options."), "Quit button localized in '%s'" % lc)
			loc.call("set_locale", prev_loc)

	tree.root.remove_child(modal)
	modal.free()


func _read_text(res_path: String) -> String:
	if not FileAccess.file_exists(res_path):
		return ""
	var f: FileAccess = FileAccess.open(res_path, FileAccess.READ)
	if f == null:
		return ""
	var txt: String = f.get_as_text()
	f.close()
	return txt


func _get_autoload(node_name: String) -> Node:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null(node_name)
	return null


func _cleanup_dir(dir_path: String) -> void:
	var abs_dir: String = ProjectSettings.globalize_path(dir_path)
	if not DirAccess.dir_exists_absolute(abs_dir):
		return
	var d: DirAccess = DirAccess.open(abs_dir)
	if d == null:
		return
	d.list_dir_begin()
	var fn: String = d.get_next()
	while fn != "":
		if not d.current_is_dir():
			DirAccess.remove_absolute(abs_dir.path_join(fn))
		fn = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(abs_dir)
