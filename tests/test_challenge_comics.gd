# res://tests/test_challenge_comics.gd
# Test-first QA suite for Comic-Book Result Panels (ChallengeComicResolver, ChallengeComicModal)
# and multi-layer fast-skip settings persistence (GDD v1.2).
extends RefCounted

const RESOLVER_PATH: String = "res://scripts/mission/challenge_comic_resolver.gd"
const MODAL_SCENE_PATH: String = "res://scenes/mission/challenge_comic_modal.tscn"
const TEST_SAVE_DIR: String = "user://qa_test_saves_comics"


func run(t: TestContext, game_data: Node) -> bool:
	t.expect_true(ResourceLoader.exists(RESOLVER_PATH), "ChallengeComicResolver script exists")
	if not ResourceLoader.exists(RESOLVER_PATH):
		return true

	var resolver_script: GDScript = ResourceLoader.load(RESOLVER_PATH) as GDScript
	t.expect_true(resolver_script != null, "ChallengeComicResolver loads cleanly")
	if resolver_script == null:
		return true

	_test_archetype_routing_all_15(t, resolver_script)
	_test_generated_challenge_panels_320(t, resolver_script, game_data)
	_test_ufo_interception_panel_routing(t, resolver_script)
	_test_all_present_comic_panels_max_320(t)
	_test_skip_resolver(t, resolver_script)
	_test_save_manager_persistence(t)
	_test_comic_modal_ui_smoke(t, resolver_script)
	_test_interception_modal_comic_smoke(t, game_data)
	return true


func _test_archetype_routing_all_15(t: TestContext, rs: GDScript) -> void:
	var rex: Dictionary = {"id": "rex", "name": "Rex", "gender": "m", "role": "assault"}
	var nova: Dictionary = {"id": "nova", "name": "Nova", "gender": "f", "role": "sniper"}

	var cases: Array[Dictionary] = [
		{
			"name": "combat_success",
			"ch": {"id": "unknown_guard", "tile_type": "alien_guard"},
			"sk": {"id": "power_breach", "primary_attribute": "brawn", "action_tags": ["combat", "breach"]},
			"out": {"success": true},
			"expected_id": "combat_success",
			"expected_accent": "success",
		},
		{
			"name": "combat_fail",
			"ch": {"id": "unknown_guard", "tile_type": "alien_guard"},
			"sk": {"id": "power_breach", "primary_attribute": "brawn", "action_tags": ["combat", "breach"]},
			"out": {"success": false, "knocked_out_for_run": false},
			"expected_id": "combat_fail",
			"expected_accent": "fail",
		},
		{
			"name": "sniper_success",
			"ch": {"id": "unknown_turret", "tile_type": "alien_guard"},
			"sk": {"id": "pinpoint_shot", "primary_attribute": "aim", "action_tags": ["snipe", "precision"]},
			"out": {"success": true},
			"expected_id": "sniper_success",
			"expected_accent": "success",
		},
		{
			"name": "sniper_fail",
			"ch": {"id": "unknown_turret", "tile_type": "alien_guard"},
			"sk": {"id": "pinpoint_shot", "primary_attribute": "aim", "action_tags": ["snipe", "precision"]},
			"out": {"success": false, "knocked_out_for_run": false},
			"expected_id": "sniper_fail",
			"expected_accent": "fail",
		},
		{
			"name": "agile_success",
			"ch": {"id": "unknown_crater", "tile_type": "open_terrain"},
			"sk": {"id": "acrobatic_vault", "primary_attribute": "reflex", "action_tags": ["agile", "bypass"]},
			"out": {"success": true},
			"expected_id": "agile_success",
			"expected_accent": "success",
		},
		{
			"name": "agile_fail",
			"ch": {"id": "unknown_crater", "tile_type": "open_terrain"},
			"sk": {"id": "acrobatic_vault", "primary_attribute": "reflex", "action_tags": ["agile", "bypass"]},
			"out": {"success": false, "knocked_out_for_run": false},
			"expected_id": "agile_fail",
			"expected_accent": "fail",
		},
		{
			"name": "tech_success",
			"ch": {"id": "unknown_door", "tile_type": "alien_tech"},
			"sk": {"id": "quick_hack", "primary_attribute": "tech", "action_tags": ["hack", "tech"]},
			"out": {"success": true},
			"expected_id": "tech_success",
			"expected_accent": "success",
		},
		{
			"name": "tech_fail",
			"ch": {"id": "unknown_door", "tile_type": "alien_tech"},
			"sk": {"id": "quick_hack", "primary_attribute": "tech", "action_tags": ["hack", "tech"]},
			"out": {"success": false, "knocked_out_for_run": false},
			"expected_id": "tech_fail",
			"expected_accent": "fail",
		},
		{
			"name": "diplomacy_success",
			"ch": {"id": "unknown_botanist", "tile_type": "contact_zone"},
			"sk": {"id": "friendly_wave", "primary_attribute": "charm", "action_tags": ["parley", "diplomacy"]},
			"out": {"success": true},
			"expected_id": "diplomacy_success",
			"expected_accent": "success",
		},
		{
			"name": "diplomacy_fail",
			"ch": {"id": "unknown_envoy", "tile_type": "contact_zone"},
			"sk": {"id": "friendly_wave", "primary_attribute": "charm", "action_tags": ["parley", "diplomacy"]},
			"out": {"success": false, "knocked_out_for_run": false},
			"expected_id": "diplomacy_fail",
			"expected_accent": "fail",
		},
		{
			"name": "loot_success",
			"ch": {"id": "unknown_pod", "tile_type": "loot_cache"},
			"sk": {"id": "quick_hack", "primary_attribute": "tech", "action_tags": ["hack"]},
			"out": {"success": true},
			"expected_id": "loot_success",
			"expected_accent": "success",
		},
		{
			"name": "loot_fail",
			"ch": {"id": "unknown_pod", "tile_type": "loot_cache"},
			"sk": {"id": "quick_hack", "primary_attribute": "tech", "action_tags": ["hack"]},
			"out": {"success": false, "knocked_out_for_run": false},
			"expected_id": "loot_fail",
			"expected_accent": "fail",
		},
		{
			"name": "objective_success",
			"ch": {"id": "unknown_core", "tile_type": "objective"},
			"sk": {"id": "pinpoint_shot", "primary_attribute": "aim", "action_tags": ["snipe"]},
			"out": {"success": true},
			"expected_id": "objective_success",
			"expected_accent": "objective",
		},
		{
			"name": "objective_fail",
			"ch": {"id": "unknown_core", "tile_type": "objective"},
			"sk": {"id": "pinpoint_shot", "primary_attribute": "aim", "action_tags": ["snipe"]},
			"out": {"success": false, "knocked_out_for_run": false},
			"expected_id": "objective_fail",
			"expected_accent": "fail",
		},
		{
			"name": "soldier_ko_overrides_objective",
			"ch": {"id": "unknown_core", "tile_type": "objective"},
			"sk": {"id": "power_breach", "primary_attribute": "brawn", "action_tags": ["combat"]},
			"out": {"success": false, "knocked_out_for_run": true},
			"expected_id": "soldier_ko",
			"expected_accent": "ko",
		},
	]

	for c: Dictionary in cases:
		var desc: Dictionary = rs.call("resolve_panel", c["ch"], c["sk"], c["out"], nova if str(c["name"]).begins_with("sniper") else rex) as Dictionary
		var exp_id: String = str(c["expected_id"])
		t.expect_eq(str(desc.get("panel_id", "")), exp_id, "panel_id matches for %s" % str(c["name"]))
		t.expect_eq(str(desc.get("accent_color", "")), str(c["expected_accent"]), "accent_color matches for %s" % str(c["name"]))
		t.expect_eq(
			str(desc.get("texture_path", "")),
			"res://assets/comics/%s.png" % exp_id,
			"texture_path falls back cleanly to res://assets/comics/%s.png" % exp_id
		)
		t.expect_false(str(desc.get("burst_key", "")).is_empty(), "burst_key non-empty for %s" % str(c["name"]))
		t.expect_false(str(desc.get("caption_key", "")).is_empty(), "caption_key non-empty for %s" % str(c["name"]))


func _test_generated_challenge_panels_320(t: TestContext, rs: GDScript, game_data: Node) -> void:
	var challenges_map: Dictionary = game_data.get("challenges_by_id") as Dictionary
	t.expect_eq(challenges_map.size(), 22, "GameData exposes all 22 challenges")
	var skill: Dictionary = {"id": "power_breach", "primary_attribute": "brawn", "action_tags": ["combat"]}
	var out_win: Dictionary = {"success": true}
	var soldier: Dictionary = {"id": "rex", "name": "Rex", "gender": "m", "role": "assault"}

	var all_ids: Array = challenges_map.keys()
	all_ids.sort()
	for cid_var: Variant in all_ids:
		var cid: String = str(cid_var)
		t.expect_has_key(challenges_map, cid, "Challenge '%s' exists in GameData" % cid)
		if not challenges_map.has(cid):
			continue
		var ch: Dictionary = challenges_map[cid] as Dictionary
		var portrait_path: String = "res://assets/comics/challenges/%s.png" % cid
		var desc: Dictionary = rs.call("resolve_panel", ch, skill, out_win, soldier) as Dictionary
		var resolved_path: String = str(desc.get("texture_path", ""))
		t.expect_true(ResourceLoader.exists(resolved_path), "Challenge '%s' resolves to existing comic PNG: %s" % [cid, resolved_path])
		t.expect_true(bool(desc.get("is_four_panel", false)), "Challenge '%s' resolves to 4-panel strip" % cid)
		t.expect_true(ResourceLoader.exists(portrait_path), "Challenge portrait PNG exists: %s" % portrait_path)
		if ResourceLoader.exists(portrait_path):
			var tex: Texture2D = ResourceLoader.load(portrait_path) as Texture2D
			t.expect_true(
				tex != null and tex.get_width() <= 320 and tex.get_height() <= 320 and tex.get_width() > 0 and tex.get_height() > 0,
				"Challenge portrait '%s' is <= 320x320 px" % cid
			)


func _test_all_present_comic_panels_max_320(t: TestContext) -> void:
	for dir_path: String in ["res://assets/comics/challenges", "res://assets/comics/ufos"]:
		if not DirAccess.dir_exists_absolute(dir_path):
			continue
		var d: DirAccess = DirAccess.open(dir_path)
		if d == null:
			continue
		d.list_dir_begin()
		var fname: String = d.get_next()
		while not fname.is_empty():
			if not d.current_is_dir() and fname.get_extension().to_lower() == "png":
				var full_path: String = dir_path.path_join(fname)
				var tex: Texture2D = ResourceLoader.load(full_path) as Texture2D
				t.expect_true(
					tex != null and tex.get_width() > 0 and tex.get_width() <= 320 and tex.get_height() > 0 and tex.get_height() <= 320,
					"Present comic PNG '%s' is <= 320x320 px" % full_path
				)
			fname = d.get_next()
		d.list_dir_end()


func _test_ufo_interception_panel_routing(t: TestContext, rs: GDScript) -> void:
	t.expect_true(rs.has_method("resolve_interception_panel"), "ChallengeComicResolver exposes resolve_interception_panel()")
	if not rs.has_method("resolve_interception_panel"):
		return
	var ufo_types: Array[String] = [
		"scout_saucer",
		"harvester_barge",
		"comms_cruiser",
		"raider_corvette",
		"dreadnought_carrier",
	]
	for ut: String in ufo_types:
		var expected_path: String = "res://assets/comics/ufos/%s.png" % ut
		var d_eng: Dictionary = rs.call("resolve_interception_panel", {"ufo_type": ut}, {}) as Dictionary
		t.expect_eq(str(d_eng.get("panel_id", "")), "intercept_engage", "Engage panel_id for %s" % ut)
		t.expect_eq(str(d_eng.get("texture_path", "")), expected_path, "UFO '%s' resolves to %s" % [ut, expected_path])
		t.expect_eq(str(d_eng.get("burst_key", "")), "comic.burst.intercept_engage", "Engage burst_key for %s" % ut)
		t.expect_eq(str(d_eng.get("accent_color", "")), "ko", "Engage accent_color for %s" % ut)
		t.expect_true(ResourceLoader.exists(expected_path), "UFO comic PNG exists: %s" % expected_path)
		if ResourceLoader.exists(expected_path):
			var tex: Texture2D = ResourceLoader.load(expected_path) as Texture2D
			t.expect_true(
				tex != null and tex.get_width() > 0 and tex.get_width() <= 320 and tex.get_height() > 0 and tex.get_height() <= 320,
				"UFO comic '%s' is <= 320x320 px" % ut
			)

	var d_crash: Dictionary = rs.call("resolve_interception_panel", {"ufo_type": "scout_saucer"}, {"outcome_type": "crash_landed"}) as Dictionary
	var d_dest: Dictionary = rs.call("resolve_interception_panel", {"ufo_type": "scout_saucer"}, {"outcome_type": "destroyed"}) as Dictionary
	var d_fail: Dictionary = rs.call("resolve_interception_panel", {"ufo_type": "scout_saucer"}, {"outcome_type": "failed"}) as Dictionary
	var d_ko: Dictionary = rs.call("resolve_interception_panel", {"ufo_type": "scout_saucer"}, {"outcome_type": "failed", "pilot_knocked_out_for_run": true}) as Dictionary
	t.expect_eq(str(d_crash.get("panel_id", "")), "intercept_crash", "crash_landed maps to intercept_crash")
	t.expect_eq(str(d_crash.get("burst_key", "")), "comic.burst.intercept_crash", "crash_landed burst_key")
	t.expect_eq(str(d_crash.get("accent_color", "")), "objective", "crash_landed accent_color")
	t.expect_eq(str(d_dest.get("panel_id", "")), "intercept_destroy", "destroyed maps to intercept_destroy")
	t.expect_eq(str(d_dest.get("burst_key", "")), "comic.burst.intercept_destroy", "destroyed burst_key")
	t.expect_eq(str(d_dest.get("accent_color", "")), "success", "destroyed accent_color")
	t.expect_eq(str(d_fail.get("panel_id", "")), "intercept_fail", "failed maps to intercept_fail")
	t.expect_eq(str(d_fail.get("burst_key", "")), "comic.burst.intercept_fail", "failed burst_key")
	t.expect_eq(str(d_fail.get("accent_color", "")), "fail", "failed accent_color")
	t.expect_eq(str(d_ko.get("panel_id", "")), "intercept_ko", "pilot KO maps to intercept_ko")
	t.expect_eq(str(d_ko.get("burst_key", "")), "comic.burst.intercept_ko", "pilot KO burst_key")
	t.expect_eq(str(d_ko.get("accent_color", "")), "fail", "pilot KO accent_color")


func _test_interception_modal_comic_smoke(t: TestContext, game_data: Node) -> void:
	var modal_path: String = "res://scenes/geoscape/interception_modal.tscn"
	var packed: PackedScene = ResourceLoader.load(modal_path) as PackedScene
	t.expect_true(packed != null, "interception_modal.tscn loads")
	if packed == null:
		return

	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "en"

	var state: RunState = RunState.create_new_run({}, "cadet", game_data)
	var sim := GeoscapeSim.new(state, game_data)
	var ufo: Dictionary = sim.spawn_ufo("scout", 1, Vector2(0.5, 0.3), Vector2(0.6, 0.3), "scout_saucer")
	var modal: Control = packed.instantiate() as Control
	tree.root.add_child(modal)

	modal.call("open_interception", sim, state.fighters[0], state.pilots[0], ufo)
	t.expect_true(modal.has_method("get_ufo_comic_texture"), "InterceptionModal exposes get_ufo_comic_texture()")
	t.expect_true(modal.has_method("get_interception_burst_text"), "InterceptionModal exposes get_interception_burst_text()")
	if modal.has_method("get_ufo_comic_texture"):
		var tex: Texture2D = modal.call("get_ufo_comic_texture") as Texture2D
		t.expect_true(tex != null, "InterceptionModal loads UFO comic texture")
		if tex != null:
			t.expect_true(tex.get_width() <= 320 and tex.get_height() <= 320, "InterceptionModal UFO texture is <= 320x320")

	if modal.has_method("get_interception_burst_text"):
		for loc_code: String in ["default", "en", "cs"]:
			if loc != null:
				loc.call("set_locale", loc_code)
			t.expect_false(str(modal.call("get_interception_burst_text")).is_empty(), "Interception burst non-empty in '%s'" % loc_code)

	if loc != null:
		loc.call("set_locale", prev_loc)
	tree.root.remove_child(modal)
	modal.free()


func _test_skip_resolver(t: TestContext, rs: GDScript) -> void:
	t.expect_false(bool(rs.call("should_skip_comics", {"show_challenge_comics": true}, true)), "Comics enabled with ignore_headless=true returns false")
	t.expect_true(bool(rs.call("should_skip_comics", {"show_challenge_comics": false}, true)), "Comics disabled returns true")
	t.expect_true(bool(rs.call("should_skip_comics", {"show_challenge_comics": true}, false)), "Headless mode skips comics by default")


func _test_save_manager_persistence(t: TestContext) -> void:
	_cleanup_dir()
	var sm := SaveManager.new(TEST_SAVE_DIR)
	var profile: Dictionary = SaveManager.create_default_profile()
	var def_settings: Dictionary = profile.get("settings", {}) as Dictionary
	t.expect_true(bool(def_settings.get("show_challenge_comics", false)), "Default profile has show_challenge_comics == true")

	(profile["settings"] as Dictionary)["show_challenge_comics"] = false
	t.expect_true(sm.save_profile(profile), "save_profile persists show_challenge_comics == false")
	var loaded: Dictionary = sm.load_profile()
	t.expect_true(bool(loaded.get("ok", false)), "load_profile succeeds")
	var l_settings: Dictionary = (loaded.get("profile", {}) as Dictionary).get("settings", {}) as Dictionary
	t.expect_false(bool(l_settings.get("show_challenge_comics", true)), "Reloaded profile preserves show_challenge_comics == false")

	# Legacy profile without show_challenge_comics key hydrates cleanly to true
	var legacy: Dictionary = {
		"save_version": SaveManager.SAVE_VERSION,
		"preferred_locale": "en",
		"settings": {
			"muted": false,
			"sfx_volume": 0.7,
			"music_volume": 0.4,
			"screen_shake_enabled": true,
		},
	}
	DirAccess.make_dir_recursive_absolute(TEST_SAVE_DIR)
	var f: FileAccess = FileAccess.open(TEST_SAVE_DIR.path_join("profile.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(legacy))
		f.close()
	var leg_res: Dictionary = sm.load_profile()
	var leg_settings: Dictionary = (leg_res.get("profile", {}) as Dictionary).get("settings", {}) as Dictionary
	t.expect_true(bool(leg_settings.get("show_challenge_comics", false)), "Legacy profile hydrates show_challenge_comics to true")
	_cleanup_dir()


func _test_comic_modal_ui_smoke(t: TestContext, rs: GDScript) -> void:
	t.expect_true(ResourceLoader.exists(MODAL_SCENE_PATH), "challenge_comic_modal.tscn exists")
	if not ResourceLoader.exists(MODAL_SCENE_PATH):
		return

	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var loc: Node = tree.root.get_node_or_null("Loc")
	var prev_loc: String = str(loc.call("get_locale")) if loc != null else "en"

	var packed: PackedScene = ResourceLoader.load(MODAL_SCENE_PATH) as PackedScene
	var modal: Control = packed.instantiate() as Control
	tree.root.add_child(modal)

	var dismissed_count: Array[int] = [0]
	var skip_events: Array[bool] = []
	modal.connect("comic_dismissed", func() -> void: dismissed_count[0] += 1)
	modal.connect("skip_comics_toggled", func(skip: bool) -> void: skip_events.append(skip))

	var nova: Dictionary = {"id": "nova", "name": "Nova", "gender": "f", "role": "sniper"}
	var rex: Dictionary = {"id": "rex", "name": "Rex", "gender": "m", "role": "assault"}
	var skill_sniper: Dictionary = {"id": "pinpoint_shot", "primary_attribute": "aim", "action_tags": ["snipe"]}
	var skill_combat: Dictionary = {"id": "power_breach", "primary_attribute": "brawn", "action_tags": ["combat"]}
	var ch_guard: Dictionary = {"id": "bug_eyed_patrol", "tile_type": "alien_guard"}
	var out_win: Dictionary = {"success": true, "roll": 28, "chance": 85, "xp_gained": 35, "credits_gained": 60}
	var out_ko: Dictionary = {"success": false, "knocked_out_for_run": true, "roll": 92, "chance": 65, "damage_taken": 4, "remaining_hp": 0}

	var desc_win: Dictionary = rs.call("resolve_panel", ch_guard, skill_sniper, out_win, nova) as Dictionary
	var desc_ko: Dictionary = rs.call("resolve_panel", ch_guard, skill_combat, out_ko, rex) as Dictionary

	for locale_code: String in ["default", "en", "cs"]:
		if loc != null:
			loc.call("set_locale", locale_code)
		modal.call("present", desc_win, nova, ch_guard, out_win)
		t.expect_true(modal.visible, "Modal visible after present() in '%s'" % locale_code)
		t.expect_false(str(modal.call("get_burst_text")).is_empty(), "Burst text non-empty in '%s'" % locale_code)
		t.expect_false(str(modal.call("get_caption_text")).is_empty(), "Caption text non-empty in '%s'" % locale_code)

	# Verify Czech grammatical gender agreement (Nova f vs Rex m on same combat_success panel)
	if loc != null:
		loc.call("set_locale", "cs")
	var desc_win_m: Dictionary = rs.call("resolve_panel", ch_guard, skill_combat, out_win, rex) as Dictionary
	var desc_win_f: Dictionary = rs.call("resolve_panel", ch_guard, skill_combat, out_win, nova) as Dictionary
	modal.call("present", desc_win_m, rex, ch_guard, out_win)
	var cap_m: String = str(modal.call("get_caption_text"))
	modal.call("present", desc_win_f, nova, ch_guard, out_win)
	var cap_f: String = str(modal.call("get_caption_text"))
	t.expect_ne(cap_m, cap_f, "Czech comic caption inflects by soldier gender (m vs f)")

	modal.call("present", desc_ko, rex, ch_guard, out_ko)
	t.expect_false(str(modal.call("get_caption_text")).is_empty(), "KO caption non-empty in cs")

	var skip_cb: CheckBox = modal.call("get_skip_checkbox") as CheckBox
	t.expect_true(skip_cb != null, "Modal provides skip_future checkbox")
	if skip_cb != null:
		skip_cb.button_pressed = true
		t.expect_true(skip_events.size() == 1 and skip_events[0] == true, "Toggling skip checkbox emits skip_comics_toggled(true)")

	modal.call("dismiss")
	t.expect_false(modal.visible, "dismiss() hides modal")
	t.expect_eq(dismissed_count[0], 1, "dismiss() emits comic_dismissed once")

	if loc != null:
		loc.call("set_locale", prev_loc)

	tree.root.remove_child(modal)
	modal.free()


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
